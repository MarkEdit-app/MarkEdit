import AppKit
import AppKitExtensions
import XCTest
@testable import ExtensionCore
@testable import MarkEdit

@MainActor
final class ExtensionsNavigationTests: XCTestCase {
  func testScriptMenuIcons() throws {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    let index = try decoder.decode(ExtensionIndex.self, from: registry())
    let icons = AppCustomization.ScriptMenuIcons(index: index)
    let installed = ["outline", "legacy", "future", "custom"].map { id in
      ExtensionConfig.Installed(
        id: id,
        version: id == "custom" ? nil : "1",
        url: nil,
        sha256: nil,
        file: "\(id).js",
        enabled: true,
        installDate: nil
      )
    }

    func menuIcon(_ id: String) -> String {
      icons.icon(for: id, installed: installed)
    }

    XCTAssertEqual(menuIcon("outline"), Icons.eye)
    XCTAssertEqual(menuIcon("legacy"), Icons.puzzlepieceExtension)
    XCTAssertEqual(menuIcon("future"), "nonexistent.test.symbol")
    XCTAssertEqual(menuIcon("custom"), Icons.wrenchAndScrewdriver)
    XCTAssertEqual(menuIcon("local:editor.js"), Icons.wrenchAndScrewdriver)
  }

  func testCatalogAndGlobalSearch() throws {
    let model = ExtensionsModel()
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    let index = try decoder.decode(ExtensionIndex.self, from: registry())
    let installed = ["outline", "local"].map { id in
      ExtensionConfig.Installed(
        id: id,
        version: "0",
        url: nil,
        sha256: nil,
        file: "\(id).js",
        enabled: true,
        installDate: nil
      )
    }

    model.rebuildItems(
      index: index,
      installed: installed
    )

    XCTAssertEqual(model.liveItem(id: "outline")?.icon, Icons.eye)
    XCTAssertEqual(model.liveItem(id: "legacy")?.icon, Icons.puzzlepieceExtension)
    XCTAssertEqual(model.liveItem(id: "future")?.icon, Icons.puzzlepieceExtension)
    XCTAssertEqual(model.liveItem(id: "paper")?.icon, Icons.paintpalette)

    for (mode, ids): (ExtensionsModel.Mode, [String]) in [
      (.discover, ["paper", "outline"]),
      (.featured, ["outline", "legacy", "paper"]),
      (.extensions, ["future", "legacy", "outline"]),
      (.themes, ["paper"]),
      (.group(.utility), ["future", "legacy"]),
      (.updates, ["outline"]),
    ] {
      model.sidebarSelection = mode
      XCTAssertEqual(model.items.map(\.id), ids)
    }

    model.sidebarSelection = .installed
    model.searchQuery = "paper"
    XCTAssertEqual(model.items.map(\.id), ["paper"])
    XCTAssertFalse(model.canReorderItems)

    model.searchQuery = "local"
    XCTAssertEqual(model.items.map(\.id), ["local"])

    model.searchQuery = "Chapter Nav"
    XCTAssertEqual(model.items.map(\.id), ["outline"])

    model.searchQuery = "soft colors"
    XCTAssertEqual(model.items.map(\.id), ["paper"])

    model.searchQuery = " "
    XCTAssertEqual(model.sidebarSelection, .installed)
    XCTAssertEqual(model.items.map(\.id), ["outline", "local"])
    XCTAssertTrue(model.canReorderItems)
  }

  func testClickingSelectedRowRestoresSidebarNavigation() async throws {
    let model = ExtensionsModel()
    let controller = try makeWindow(model)
    defer {
      controller.close()
    }

    controller.present(mode: .updates)
    try await waitUntil { model.phase == .ready }

    let window = try XCTUnwrap(controller.window)
    let split = try XCTUnwrap(window.contentViewController as? NSSplitViewController)
    let sidebar = try XCTUnwrap(split.splitViewItems.first?.viewController.view)
    let list: NSTableView = try XCTUnwrap(sidebar.firstDescendant())
    let detail = try XCTUnwrap(split.splitViewItems.last?.viewController as? ExtensionsViewController)
    XCTAssertIdentical(window.firstResponder, list)
    XCTAssertTrue(window.makeFirstResponder(detail.tableView))
    XCTAssertGreaterThanOrEqual(list.selectedRow, 0)

    try clickSelectedRow(in: list, window: window)
    try await waitUntil { window.firstResponder === list }
    let up = "\u{F700}"
    window.sendEvent(try XCTUnwrap(NSEvent.keyEvent(
      with: .keyDown,
      location: .zero,
      modifierFlags: [.function, .numericPad],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      characters: up,
      charactersIgnoringModifiers: up,
      isARepeat: false,
      keyCode: 126
    )))

    XCTAssertEqual(model.sidebarSelection, .installed)
    controller.startFind(nil)

    let field: NSSearchField = try XCTUnwrap(sidebar.firstDescendant())
    let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
    editor.insertText("paper", replacementRange: editor.selectedRange())

    try await waitUntil { detail.displayedItems.map(\.id) == ["paper"] }
    editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    XCTAssertEqual(model.sidebarSelection, .installed)
  }

  func testRevealsDuringLoadAndRefresh() async throws {
    let model = ExtensionsModel()
    let controller = try makeWindow(model)
    defer {
      controller.close()
    }

    controller.present(revealing: "paper")
    try await waitUntil { model.highlightedItemID == "paper" }
    XCTAssertEqual(model.sidebarSelection, .themes)

    let split = try XCTUnwrap(controller.window?.contentViewController as? NSSplitViewController)
    let detail = try XCTUnwrap(split.splitViewItems.last?.viewController as? ExtensionsViewController)
    try registry(outlineGroup: .editing).write(to: ExtensionEnvironment.debugDirectory.appending(path: "mock-index.json"))
    model.searchQuery = "no match"
    controller.present(revealing: "outline")
    XCTAssertEqual(model.sidebarSelection, .group(.navigation))
    XCTAssertEqual(model.highlightedItemID, "outline")
    try await waitUntil { model.sidebarSelection == .group(.editing) && detail.displayedItems.map(\.id) == ["outline"] }

    detail.refreshAnimated()
    controller.present(revealing: "paper")
    controller.present(revealing: "future")
    XCTAssertEqual(detail.tableView.numberOfRows, 0)
    try await waitUntil { model.highlightedItemID == "future" }
    XCTAssertEqual(detail.displayedItems.map(\.id), ["future", "legacy"])

    detail.refreshAnimated()
    controller.present(revealing: "paper")
    model.searchQuery = "paper"
    try await waitUntil { model.loadingMessage == nil && detail.tableView.numberOfRows == 1 }
    XCTAssertNotEqual(model.highlightedItemID, "paper")
  }
}

private extension ExtensionsNavigationTests {
  func registry(outlineGroup: ExtensionEntry.Group = .navigation) -> Data {
    let release = #""latest":{"version":"1","url":"https://example.com/item.js","sha256":""}"#
    return Data("""
      {"schemaVersion":1,"extensions":[
        {"id":"paper","name":"A Paper Theme","category":"theme","featured":true,"addedDate":"\(Date.now.ISO8601Format())",
         "description":"","keywords":"pastel, soft colors","author":"","homepage":"",\(release)},
        {"id":"outline","name":"Outline","category":"extension","group":"\(outlineGroup.rawValue)","featured":true,"addedDate":"2021-01-01T00:00:00Z",
         "description":"","keywords":"headings, chapter navigation","icon":"eye","author":"","homepage":"",\(release)},
        {"id":"legacy","name":"Legacy","category":"extension","featured":true,"description":"","author":"","homepage":"",\(release)},
        {"id":"future","name":"Future","category":"extension","group":"new-group","icon":"nonexistent.test.symbol","description":"","author":"","homepage":"",\(release)}
      ]}
      """.utf8)
  }

  func makeWindow(_ model: ExtensionsModel) throws -> ExtensionsWindowController {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let debug = directory.appending(path: "debug")
    try FileManager.default.createDirectory(at: debug, withIntermediateDirectories: true)
    try registry().write(to: debug.appending(path: "mock-index.json"))

    let documents = ExtensionEnvironment.documentsDirectory
    let caches = ExtensionEnvironment.cachesDirectory
    ExtensionEnvironment.documentsDirectory = directory
    ExtensionEnvironment.cachesDirectory = directory

    addTeardownBlock { @MainActor in
      ExtensionEnvironment.documentsDirectory = documents
      ExtensionEnvironment.cachesDirectory = caches
      try FileManager.default.removeItem(at: directory)
    }

    return ExtensionsWindowController(model: model)
  }

  func waitUntil(
    _ condition: () -> Bool,
    file: StaticString = #filePath,
    line: UInt = #line
  ) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition() {
      guard ContinuousClock.now < deadline else {
        XCTFail("Timed out", file: file, line: line)
        return
      }

      try await Task.sleep(for: .milliseconds(10))
    }
  }

  func clickSelectedRow(in table: NSTableView, window: NSWindow) throws {
    let rect = table.rect(ofRow: table.selectedRow)
    let point = table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
    func event(_ type: NSEvent.EventType) throws -> NSEvent {
      try XCTUnwrap(NSEvent.mouseEvent(
        with: type,
        location: point,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 0,
        clickCount: 1,
        pressure: 1
      ))
    }

    NSApp.postEvent(try event(.leftMouseUp), atStart: true)
    window.sendEvent(try event(.leftMouseDown))
  }
}
