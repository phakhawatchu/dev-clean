import Darwin
import Foundation

enum Kind: String, CaseIterable, Identifiable {
  case derived = "DerivedData"
  case simulator = "Unavailable simulators"
  case brew = "Homebrew"
  case npm = "npm"
  case pnpm = "pnpm"
  case node = "node_modules"
  case cargo = "Cargo target"
  var id: Self { self }
  var symbol: String {
    switch self {
    case .derived: "hammer"
    case .simulator: "iphone"
    case .brew: "mug"
    case .npm, .pnpm: "shippingbox"
    case .node: "hexagon"
    case .cargo: "gearshape"
    }
  }
}
struct Entry: Identifiable, Equatable {
  let kind: Kind, path: String, name: String, bytes: Int64, latest: Date, fingerprint: Int
  var id: String { path }
  var projectDate: Date?
  var activity: Date { max(projectDate ?? latest, latest) }
  var stale: Bool { activity.timeIntervalSinceNow < -90 * 86400 }
  var selectable: Bool { kind != .simulator }
}
struct Report {
  var rows = [Entry](), issues = [String](), docker = "Unavailable"
  var total: Int64 { rows.reduce(0) { $0 + $1.bytes } }
}
enum Failure: Error, LocalizedError {
  case unsafe(String)
  var errorDescription: String? {
    switch self {
    case .unsafe(let s): s
    }
  }
}
struct Inode: Hashable { let dev: dev_t, ino: ino_t }
struct Scan {
  var home = FileManager.default.homeDirectoryForCurrentUser.path
  var report = Report()
  var seen = Set<Inode>()
  static let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC
  static func directory(_ path: String) throws -> Int32 {
    let fd = open(path, flags)
    guard fd >= 0 else { throw Failure.unsafe("\(path) — \(String(cString:strerror(errno)))") }
    return fd
  }
  static func children(_ fd: Int32) throws -> [String] {
    let copy = dup(fd)
    guard copy >= 0, let dir = fdopendir(copy) else {
      if copy >= 0 { close(copy) }
      throw Failure.unsafe("Cannot enumerate folder")
    }
    defer { closedir(dir) }
    var result = [String]()
    while true {
      errno = 0
      guard let e = readdir(dir) else {
        if errno != 0 { throw Failure.unsafe("Incomplete directory read") }
        return result
      }
      guard
        let name = withUnsafePointer(
          to: &e.pointee.d_name,
          { String(validatingCString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self)) })
      else { throw Failure.unsafe("Invalid filename") }
      if name != "." && name != ".." { result.append(name) }
    }
  }
  static func info(_ fd: Int32, _ name: String) throws -> stat {
    var s = stat()
    guard fstatat(fd, name, &s, AT_SYMLINK_NOFOLLOW) == 0 else {
      throw Failure.unsafe("\(name) — \(String(cString:strerror(errno)))")
    }
    return s
  }
  static func regular(_ fd: Int32, _ name: String) -> Bool {
    guard let s = try? info(fd, name) else { return false }
    return s.st_mode & S_IFMT == S_IFREG
  }
  static func measure(_ fd: Int32, seen: inout Set<Inode>) throws -> (Int64, Date, Int) {
    var bytes: Int64 = 0
    var latest = Date.distantPast
    var digest = 0
    let device = try info(fd, ".").st_dev
    func visit(_ parent: Int32, _ name: String, _ s: stat, _ root: Bool) throws {
      guard s.st_dev == device else { throw Failure.unsafe("Nested mount") }
      let key = Inode(dev: s.st_dev, ino: s.st_ino)
      let folder = s.st_mode & S_IFMT == S_IFDIR
      if folder && !seen.insert(key).inserted { throw Failure.unsafe("Duplicate directory") }
      if folder || s.st_nlink == 1 || seen.insert(key).inserted { bytes += s.st_blocks * 512 }
      latest = max(latest, Date(timeIntervalSince1970: Double(s.st_mtimespec.tv_sec)))
      var h = Hasher()
      h.combine(key)
      h.combine(name)
      h.combine(s.st_size)
      h.combine(s.st_ctimespec.tv_sec)
      h.combine(s.st_ctimespec.tv_nsec)
      h.combine(s.st_mtimespec.tv_sec)
      h.combine(s.st_mtimespec.tv_nsec)
      digest ^= h.finalize()
      guard folder else { return }
      let child = root ? parent : openat(parent, name, flags)
      guard child >= 0 else { throw Failure.unsafe("Cannot read \(name)") }
      defer { if !root { close(child) } }
      for n in try children(child) { try visit(child, n, info(child, n), false) }
    }
    try visit(fd, ".", info(fd, "."), true)
    return (bytes, latest, digest)
  }
  mutating func add(_ path: String, _ kind: Kind, _ name: String) {
    guard
      !report.rows.contains(where: {
        $0.path == path || path.hasPrefix($0.path + "/") || $0.path.hasPrefix(path + "/")
      })
    else { return }
    do {
      let fd = try Self.directory(path)
      defer { close(fd) }
      if kind == .cargo && !Self.regular(fd, ".rustc_info.json")
        && !Self.regular(fd, "CACHEDIR.TAG")
      {
        report.issues.append("Unrecognized target skipped • " + path)
        return
      }
      var updated = seen
      let (bytes, date, digest) = try Self.measure(fd, seen: &updated)
      seen = updated
      report.rows.append(
        Entry(kind: kind, path: path, name: name, bytes: bytes, latest: date, fingerprint: digest))
    } catch { report.issues.append(path + " • " + error.localizedDescription) }
  }
  @discardableResult mutating func projects(_ path: String) -> Date {
    var newest = Date.distantPast
    if report.rows.contains(where: { $0.path == path || path.hasPrefix($0.path + "/") }) {
      return newest
    }
    do {
      let fd = try Self.directory(path)
      defer { close(fd) }
      newest = Date(timeIntervalSince1970: Double(try Self.info(fd, ".").st_mtimespec.tv_sec))
      var local = [Int]()
      for n in try Self.children(fd) where !n.hasPrefix(".") {
        let p = path + "/" + n
        let s = try Self.info(fd, n)
        newest = max(newest, Date(timeIntervalSince1970: Double(s.st_mtimespec.tv_sec)))
        guard s.st_mode & S_IFMT == S_IFDIR else { continue }
        let name = (path as NSString).lastPathComponent
        let index = report.rows.count
        if n == "node_modules" {
          if Self.regular(fd, "package.json") { add(p, .node, name) }
        } else if n == "target" && Self.regular(fd, "Cargo.toml") {
          add(p, .cargo, name)
        } else if !n.hasSuffix(".app") {
          newest = max(newest, projects(p))
          continue
        }
        if report.rows.count > index {
          local.append(index)
          newest = max(newest, report.rows[index].latest)
        }
      }
      for i in local { report.rows[i].projectDate = newest }
    } catch {
      report.issues.append(path + " • " + error.localizedDescription)
      return Date()
    }
    return newest
  }
  static func trash(_ row: Entry, to trash: String) throws {
    guard row.selectable else { throw Failure.unsafe("Inventory only") }
    let path = row.path as NSString
    let name = path.lastPathComponent
    let parent = try directory(path.deletingLastPathComponent)
    defer { close(parent) }
    let dest = try directory(trash)
    defer { close(dest) }
    let fd = openat(parent, name, flags)
    guard fd >= 0 else { throw Failure.unsafe("Missing or replaced folder") }
    defer { close(fd) }
    var seen = Set<Inode>()
    guard (try measure(fd, seen: &seen)).2 == row.fingerprint,
      try info(parent, name).st_ino == info(fd, ".").st_ino,
      row.kind != .node || regular(parent, "package.json"),
      row.kind != .cargo || regular(parent, "Cargo.toml")
    else { throw Failure.unsafe("Folder changed since scan") }
    guard
      renameatx_np(
        parent, name, dest, String(name.prefix(40)) + "-" + UUID().uuidString, UInt32(RENAME_EXCL))
        == 0
    else { throw Failure.unsafe(String(cString: strerror(errno))) }
  }
}

extension Scan {
  static func run(_ executable: String, _ args: [String]) throws -> Data {
    let p = Process()
    let pipe = Pipe()
    p.currentDirectoryURL = URL(fileURLWithPath: "/")
    p.executableURL = URL(fileURLWithPath: executable)
    p.arguments = args
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    try p.run()
    DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if p.isRunning { p.terminate() } }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw Failure.unsafe("Tool unavailable") }
    return data
  }
  struct Devices: Decodable {
    struct Device: Decodable { let isAvailable: Bool, udid: String, name: String }
    let devices: [String: [Device]]
  }
  mutating func inventory(_ root: String?) -> Report {
    let base = home + "/Library/Developer"
    let derived = base + "/Xcode/DerivedData"
    do {
      let fd = try Self.directory(derived)
      defer { close(fd) }
      for n in try Self.children(fd) where !n.hasPrefix(".") {
        if try Self.info(fd, n).st_mode & S_IFMT == S_IFDIR { add(derived + "/" + n, .derived, n) }
      }
    } catch { report.issues.append(error.localizedDescription) }
    do {
      let devices = try JSONDecoder().decode(
        Devices.self, from: Self.run("/usr/bin/xcrun", ["simctl", "list", "devices", "--json"]))
      for d in devices.devices.values.joined()
      where !d.isAvailable && UUID(uuidString: d.udid) != nil {
        add(base + "/CoreSimulator/Devices/" + d.udid, .simulator, d.name)
      }
    } catch {
      report.issues.append("Simulator inventory unavailable. Check Xcode and CoreSimulator access.")
    }
    let bins = [
      "/opt/homebrew/bin/", "/usr/local/bin/", home + "/Library/pnpm/bin/", home + "/.local/bin/",
    ]
    func tool(_ name: String) -> String? {
      bins.map { $0 + name }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    for (kind, sub) in [
      (Kind.brew, "Library/Caches/Homebrew"), (.npm, ".npm/_cacache"),
      (.pnpm, "Library/pnpm/store"), (.pnpm, ".local/share/pnpm/store"),
    ] {
      if tool(kind == .brew ? "brew" : kind.rawValue) == nil
        && !report.issues.contains(kind.rawValue + " CLI not found in common locations")
      {
        report.issues.append(kind.rawValue + " CLI not found in common locations")
      }
      let path = home + "/" + sub
      if kind != .pnpm || FileManager.default.fileExists(atPath: path) {
        add(path, kind, kind.rawValue + " cache")
      }
    }
    if !report.rows.contains(where: { $0.kind == .pnpm }) {
      report.issues.append("No readable pnpm store in default locations")
    }
    if let root { projects(root) }
    if let docker = [
      "/usr/local/bin/docker", "/opt/homebrew/bin/docker",
      "/Applications/Docker.app/Contents/Resources/bin/docker",
    ].first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
      if let data = try? Self.run(
        docker, ["system", "df", "--format", "{{.Type}}|{{.Size}}|{{.Reclaimable}}"]),
        let line = String(decoding: data, as: UTF8.self).split(separator: "\n").first(where: {
          $0.hasPrefix("Build Cache|")
        })
      {
        report.docker = line.split(separator: "|").dropFirst().joined(separator: " • reclaimable ")
      } else {
        report.issues.append("Docker unavailable. Check daemon, context and permissions.")
      }
    } else {
      report.issues.append("Docker CLI not found")
    }
    report.rows.sort { $0.bytes > $1.bytes }
    return report
  }
}
