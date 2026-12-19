import XCTest

@testable import DevClean

final class StorageTests: XCTestCase {
  let fm = FileManager.default
  let root = URL(fileURLWithPath: "/private/tmp")
    .appendingPathComponent(UUID().uuidString).path
  var modules: String { root + "/app/node_modules" }
  var trash: String { root + "/trash" }
  override func setUpWithError() throws {
    for p in [modules, trash, root + "/outside"] {
      try fm.createDirectory(atPath: p, withIntermediateDirectories: true)
    }
    for p in ["/app/package.json", "/app/node_modules/a", "/outside/secret"] {
      try Data(repeating: 42, count: 65536).write(to: URL(fileURLWithPath: root + p))
    }
  }
  override func tearDownWithError() throws { try fm.removeItem(atPath: root) }
  func row() throws -> Entry {
    var s = Scan()
    s.projects(root)
    return try XCTUnwrap(s.report.rows.first, s.report.issues.description)
  }
  func testLinksAndOverlap() throws {
    let before = try row()
    try fm.linkItem(atPath: modules + "/a", toPath: modules + "/b")
    try fm.createSymbolicLink(atPath: modules + "/link", withDestinationPath: root + "/outside")
    var s = Scan()
    s.projects(root)
    s.projects(root + "/app")
    XCTAssertEqual(s.report.rows.count, 1)
    XCTAssertEqual(s.report.total, before.bytes)
    XCTAssertGreaterThan(before.bytes, 0)
    XCTAssertTrue(fm.fileExists(atPath: modules + "/a"))
  }
  func testMove() throws {
    try Scan.trash(row(), to: trash)
    XCTAssertFalse(fm.fileExists(atPath: modules))
    XCTAssertTrue(fm.fileExists(atPath: root + "/app/package.json"))
    XCTAssertEqual(try fm.contentsOfDirectory(atPath: trash).count, 1)
  }
  func testChange() throws {
    let r = try row()
    try "updated".write(toFile: modules + "/a", atomically: true, encoding: .utf8)
    XCTAssertThrowsError(try Scan.trash(r, to: trash))
  }
  func testParentSwap() throws {
    let r = try row()
    try fm.moveItem(atPath: root + "/app", toPath: root + "/old")
    try fm.createSymbolicLink(atPath: root + "/app", withDestinationPath: root + "/old")
    XCTAssertThrowsError(try Scan.trash(r, to: trash))
    XCTAssertTrue(fm.fileExists(atPath: modules + "/a"))
  }
  func testLeafSwap() throws {
    let r = try row()
    try fm.moveItem(atPath: modules, toPath: root + "/old")
    try fm.createSymbolicLink(atPath: modules, withDestinationPath: root + "/outside")
    XCTAssertThrowsError(try Scan.trash(r, to: trash))
    XCTAssertTrue(fm.fileExists(atPath: modules + "/secret"))
  }
  func testCargo() throws {
    try fm.createDirectory(atPath: root + "/target", withIntermediateDirectories: true)
    try Data().write(to: URL(fileURLWithPath: root + "/Cargo.toml"))
    var s = Scan()
    s.projects(root)
    XCTAssertEqual(s.report.rows.count, 1)
    try Data().write(to: URL(fileURLWithPath: root + "/target/.rustc_info.json"))
    s.projects(root)
    XCTAssertEqual(s.report.rows.count, 2)
  }
  func testProjectActivity() throws {
    for path in [modules + "/a", modules, root + "/app/package.json", root + "/app"] {
      try fm.setAttributes(
        [.modificationDate: Date(timeIntervalSinceNow: -120 * 86400)], ofItemAtPath: path)
    }
    XCTAssertTrue(try row().stale)
    try Data().write(to: URL(fileURLWithPath: root + "/app/source.js"))
    XCTAssertFalse(try row().stale)
  }
  func testTrashSymlink() throws {
    try fm.createSymbolicLink(atPath: root + "/alias", withDestinationPath: trash)
    let item = try row()
    XCTAssertThrowsError(try Scan.trash(item, to: root + "/alias"))
    XCTAssertTrue(fm.fileExists(atPath: modules))
  }
}
