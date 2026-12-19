import Charts
import SwiftUI

func size(_ bytes: Int64) -> String {
  ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
struct Sample: Codable, Identifiable {
  var id: Date { date }
  let date: Date, bytes: Int64, root: String
}
@main struct DevClean: App {
  var body: some Scene {
    Window("DevClean", id: "main") { Dashboard().frame(minWidth: 930, minHeight: 600) }
      .defaultSize(width: 1080, height: 710)
  }
}
struct Dashboard: View {
  @AppStorage("root") var root = ""
  @AppStorage("alerts") var alerts = false
  @AppStorage("history") var data = Data()
  @State var report = Report()
  @State var selection = Set<String>()
  @State var category: Kind?
  @State var groupProjects = false
  @State var stale = false
  @State var query = ""
  @State var busy = false
  @State var loaded = false
  @State var sheet = ""
  @State var confirm = false
  @State var message = ""
  @State var free: Int64?
  @State var warned = false
  var history: [Sample] {
    ((try? JSONDecoder().decode([Sample].self, from: data)) ?? []).filter { $0.root == root }
  }
  var picked: [Entry] { report.rows.filter { selection.contains($0.id) } }
  var visible: [Entry] {
    report.rows.filter {
      (category == nil || $0.kind == category) && (!stale || $0.stale)
        && (query.isEmpty || $0.path.localizedCaseInsensitiveContains(query))
    }
  }
  func capacity() {
    free =
      (try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: [
        .volumeAvailableCapacityKey
      ]).volumeAvailableCapacity).map(Int64.init)
    if alerts, let free, free < 10_000_000_000 {
      if !warned && message.isEmpty {
        message = "Only " + size(free) + " available on your home volume."
        warned = true
      }
    } else {
      warned = false
    }
  }
  func scan(_ approved: [Entry] = []) {
    busy = true
    selection = []
    let path = root
    Task {
      let result = await Task.detached(priority: .utility) {
        var scan = Scan()
        var errors = [String]()
        for row in approved {
          do { try Scan.trash(row, to: scan.home + "/.Trash") } catch {
            errors.append(row.path + " — " + error.localizedDescription)
          }
        }
        return (scan.inventory(path.isEmpty ? nil : path), errors)
      }.value
      report = result.0
      busy = false
      loaded = true
      if !approved.isEmpty {
        message =
          "Moved \(approved.count-result.1.count) of \(approved.count) to Trash.\n"
          + result.1.joined(separator: "\n")
      }
      var samples = (try? JSONDecoder().decode([Sample].self, from: data)) ?? []
      samples.append(Sample(date: Date(), bytes: report.total, root: path))
      data = (try? JSONEncoder().encode(samples.suffix(100))) ?? data
      capacity()
    }
  }
  func choose() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    if panel.runModal() == .OK, let url = panel.url {
      root = url.path
      category = nil
      scan()
    }
  }
  var sidebar: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label("DevClean", systemImage: "square.stack.3d.up.fill").font(.title2.bold())
        .foregroundStyle(.teal).padding(.horizontal)
      List(selection: $category) {
        Label("All storage", systemImage: "internaldrive").tag(nil as Kind?)
        Section("Categories") {
          ForEach(Kind.allCases) { k in
            HStack {
              Label(k.rawValue, systemImage: k.symbol)
              Spacer()
              Text(size(report.rows.filter { $0.kind == k }.reduce(0) { $0 + $1.bytes })).font(
                .caption
              ).foregroundStyle(.secondary)
            }.tag(Optional(k))
          }
        }
      }.listStyle(.sidebar)
      VStack(alignment: .leading, spacing: 10) {
        Text("Docker build cache").bold()
        Text(report.docker).font(.callout)
        Text("Inventory only • excluded from total").font(.caption).foregroundStyle(.secondary)
        Divider()
        Text(free.map { size($0) + " available" } ?? "Home volume").bold()
        Toggle("Alert below 10 GB", isOn: $alerts).toggleStyle(.switch).controlSize(.small)
          .onChange(of: alerts) { capacity() }
      }.padding()
    }.padding(.top)
  }
  var overview: some View {
    HStack {
      VStack(alignment: .leading, spacing: 6) {
        Text("LOCAL ARTIFACTS").font(.caption.bold()).foregroundStyle(.secondary)
        Text(loaded ? size(report.total) : "—").font(
          .system(size: 34, weight: .semibold, design: .rounded))
        Text(
          "\(report.rows.count) folders  •  \(report.rows.filter{$0.stale}.count) inactive 90+ days"
        ).foregroundStyle(.secondary)
      }
      Spacer()
      Button {
        sheet = "Growth history"
      } label: {
        VStack(alignment: .leading) {
          Text("Scan history  ›").bold()
          if history.count > 1 {
            Chart(history.suffix(20)) { sample in
              LineMark(x: .value("Scan", sample.date), y: .value("Bytes", sample.bytes))
                .foregroundStyle(.teal).symbol(.circle)
            }.chartXAxis(.hidden).chartYAxis(.hidden).frame(width: 180, height: 45)
          } else {
            Text("Compare scans over time").foregroundStyle(.secondary)
          }
        }
      }.buttonStyle(.plain)
    }.padding(20).background(.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
  }
  func line(_ row: Entry) -> some View {
    HStack(spacing: 12) {
      Toggle(
        "",
        isOn: Binding(
          get: { selection.contains(row.id) },
          set: { if $0 { selection.insert(row.id) } else { selection.remove(row.id) } })
      ).labelsHidden().disabled(!row.selectable || busy).accessibilityLabel(row.name)
      Image(systemName: row.kind.symbol).foregroundStyle(.teal).font(.title2).frame(width: 30)
      VStack(alignment: .leading, spacing: 4) {
        Text(row.name).bold().lineLimit(1).truncationMode(.middle)
        Text(row.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(
          .middle
        ).help(row.path).textSelection(.enabled)
        Text(
          row.kind.rawValue + (row.selectable ? "" : " • inventory only") + "  ·  "
            + row.activity.formatted(date: .abbreviated, time: .omitted)
        ).font(.caption).foregroundStyle(row.stale ? Color.orange : Color.secondary)
      }
      Spacer()
      Text(size(row.bytes)).monospacedDigit().bold()
      Button {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: row.path)])
      } label: {
        Image(systemName: "folder")
      }.buttonStyle(.borderless).help("Reveal in Finder")
    }.padding(.vertical, 6)
  }
  var details: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(sheet).font(.title2.bold())
      if sheet == "Review cleanup" {
        Text(
          "Quit builds and package managers first. Entire folders, including any custom files, will move to Trash with unique suffixes. Offline dependencies may need downloading again. Space returns only after you empty Trash."
        )
        List(picked) { row in
          VStack(alignment: .leading) {
            Text(row.name + " • " + size(row.bytes)).bold()
            Text(row.path).textSelection(.enabled)
          }
        }
      } else if sheet == "Growth history" {
        Text(
          "Allocated storage for this project root and global caches. Missing access can affect totals."
        )
        List(history.reversed()) { s in
          HStack {
            Text(s.date.formatted())
            Spacer()
            Text(size(s.bytes))
          }
        }
      } else {
        List(Array(report.issues.enumerated()), id: \.offset) { item in
          Text(item.element).textSelection(.enabled)
        }
      }
      HStack {
        Button("Close") { sheet = "" }.keyboardShortcut(.cancelAction)
        Spacer()
        if sheet == "Review cleanup" {
          Button("Continue…") { confirm = true }.buttonStyle(.borderedProminent)
            .confirmationDialog(
              "Move \(picked.count) folders to Trash?", isPresented: $confirm,
              titleVisibility: .visible
            ) {
              Button("Move to Trash", role: .destructive) {
                let rows = picked
                sheet = ""
                scan(rows)
              }
            }
        }
      }
    }.padding(24).frame(width: 580, height: 430)
  }
  var body: some View {
    NavigationSplitView {
      sidebar.navigationSplitViewColumnWidth(255)
    } detail: {
      VStack(spacing: 14) {
        HStack {
          Button(action: choose) {
            Label(root.isEmpty ? "Add projects folder" : root, systemImage: "folder.badge.plus")
              .lineLimit(1).truncationMode(.middle)
          }.disabled(busy)
          if !root.isEmpty {
            Button {
              root = ""
              scan()
            } label: {
              Image(systemName: "xmark.circle")
            }.disabled(busy)
          }
          Spacer()
          if busy { ProgressView().controlSize(.small) }
          Button {
            scan()
          } label: {
            Label(busy ? "Scanning…" : "Scan", systemImage: "arrow.clockwise")
          }.disabled(busy).keyboardShortcut("r")
        }
        overview
        HStack {
          Text(category?.rawValue ?? "All storage").font(.headline)
          Spacer()
          Toggle("Projects", isOn: $groupProjects).toggleStyle(.button)
          Toggle("90+ days", isOn: $stale).toggleStyle(.button)
          TextField("Filter paths", text: $query).textFieldStyle(.roundedBorder).frame(width: 165)
        }
        if groupProjects {
          let groups = Dictionary(
            grouping: visible.filter { $0.kind == .cargo || $0.kind == .node }
          ) { ($0.path as NSString).deletingLastPathComponent }
          if groups.isEmpty {
            ContentUnavailableView(
              "No matching projects", systemImage: "folder",
              description: Text("Add a folder containing Node or Cargo projects."))
          } else {
            List {
              ForEach(groups.keys.sorted(), id: \.self) { key in
                let rows = groups[key] ?? []
                Section {
                  ForEach(rows) { row in line(row) }
                } header: {
                  HStack {
                    Text(key).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(size(rows.reduce(0) { $0 + $1.bytes }))
                  }
                }
              }
            }
          }
        } else if visible.isEmpty {
          ContentUnavailableView(
            busy ? "Measuring storage…" : "No matching folders", systemImage: "tray",
            description: Text("Add a projects folder to discover node_modules and Cargo builds."))
        } else {
          List(visible) { row in line(row) }.listStyle(.inset)
        }
        Divider()
        HStack {
          if !report.issues.isEmpty {
            Button("Scan notes (\(report.issues.count))") { sheet = "Scan notes" }
          }
          Spacer()
          Text("\(picked.count) selected • " + size(picked.reduce(0) { $0 + $1.bytes }))
            .foregroundStyle(.secondary)
          Button("Review cleanup…") { sheet = "Review cleanup" }.buttonStyle(.borderedProminent)
            .disabled(picked.isEmpty || busy)
        }
      }.padding(20)
    }.sheet(isPresented: Binding(get: { !sheet.isEmpty }, set: { if !$0 { sheet = "" } })) {
      details
    }
    .alert(
      "DevClean", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })
    ) {
      Button("OK") { message = "" }
    } message: {
      Text(message)
    }
    .task {
      if CommandLine.arguments.contains("--smoke") {
        try? await Task.sleep(for: .seconds(2))
        NSApp.terminate(nil)
        return
      }
      if !loaded && !busy { scan() }
      while !Task.isCancelled {
        capacity()
        try? await Task.sleep(for: .seconds(300))
      }
    }
  }
}
