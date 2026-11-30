import XCTest
@testable import NookwellCore

final class SidebarModelTests: XCTestCase {
    private let home = "/Users/ada"
    private var places: PlaceSet {
        PlaceSet.resolve(home: home) { _ in true }
    }

    func testDefaultOrderKeepsHomeAndPageLockedAtTheTop() {
        let layout = SidebarLayout.standard(homePath: home, places: places)
        XCTAssertEqual(layout.home.originalName, "Home")
        XCTAssertEqual(layout.page.originalName, "Everyday")
        XCTAssertEqual(layout.sections.map(\.name), ["Favourites", "Locations", "Layouts", "Tags"])
        XCTAssertEqual(layout.sections[0].items.map(\.originalName),
                       ["Desktop", "Documents", "Downloads", "Applications"])
        XCTAssertEqual(layout.sections[0].items.map(\.path), [
            "/Users/ada/Desktop", "/Users/ada/Documents", "/Users/ada/Downloads", "/Applications"
        ])
        var editor = SidebarEditor(snapshot: SidebarSnapshot(layout: layout))
        XCTAssertFalse(editor.removeShortcut(id: layout.home.id))
        XCTAssertFalse(editor.removeShortcut(id: layout.page.id))
        XCTAssertEqual(editor.layout.home.path, home)
    }

    func testAddRemoveAndUndoRestorePosition() {
        var editor = SidebarEditor(homePath: home, places: places)
        XCTAssertTrue(editor.addSection())
        let added = editor.layout.sections.last
        XCTAssertEqual(added?.name, "New Section")
        XCTAssertEqual(added?.userOwned, true)
        let favourites = editor.layout.sections[0].id
        XCTAssertTrue(editor.addShortcut(path: "/Users/ada/Notes", originalName: "Notes",
                                          symbolName: "folder", to: favourites))
        let notes = editor.layout.sections[0].items.last!
        XCTAssertEqual(editor.layout.sections[0].items.map(\.originalName).suffix(1), ["Notes"])
        XCTAssertTrue(editor.removeShortcut(id: notes.id))
        XCTAssertFalse(editor.layout.sections[0].items.contains { $0.id == notes.id })
        XCTAssertTrue(editor.undo())
        XCTAssertEqual(editor.layout.sections[0].items.last?.path, "/Users/ada/Notes")
        XCTAssertTrue(editor.removeSection(id: added!.id))
        XCTAssertTrue(editor.undo())
        XCTAssertEqual(editor.layout.sections.last?.id, added?.id)
    }

    func testReorderSectionsAndShortcuts() {
        var editor = SidebarEditor(homePath: home, places: places)
        let favourites = editor.layout.sections[0].id
        let locations = editor.layout.sections[1].id
        XCTAssertTrue(editor.moveSection(id: locations, direction: -1))
        XCTAssertEqual(editor.layout.sections.map(\.name).prefix(2), ["Locations", "Favourites"])
        XCTAssertTrue(editor.undo())
        XCTAssertEqual(editor.layout.sections.map(\.name).prefix(2), ["Favourites", "Locations"])

        let first = editor.layout.sections[0].items[0].id
        XCTAssertTrue(editor.moveShortcut(id: first, direction: 1))
        XCTAssertEqual(editor.layout.sections[0].items.map(\.originalName).prefix(2), ["Documents", "Desktop"])
        let last = editor.layout.sections[0].items.last!.id
        XCTAssertFalse(editor.moveShortcut(id: last, direction: 1), "A shortcut must not move into Locations")
    }

    func testRenameChangesTheLabelOnly() {
        var editor = SidebarEditor(homePath: home, places: places)
        let downloads = editor.layout.sections[0].items.first { $0.originalName == "Downloads" }!
        XCTAssertEqual(editor.renameShortcut(id: downloads.id, to: "  Incoming  "), .updated)
        let renamed = editor.layout.sections[0].items.first { $0.id == downloads.id }!
        XCTAssertEqual(renamed.label, "Incoming")
        XCTAssertEqual(renamed.path, downloads.path)
        XCTAssertEqual(renamed.originalName, "Downloads")
        XCTAssertEqual(renamed.tooltip, downloads.path)
        XCTAssertEqual(editor.renameShortcut(id: downloads.id, to: "   "), .reverted)
        XCTAssertEqual(editor.layout.sections[0].items.first { $0.id == downloads.id }?.label, "Incoming")
        XCTAssertEqual(editor.layout.sections[0].items.first { $0.id == downloads.id }?.customLabel, "Incoming")
        XCTAssertEqual(editor.renameShortcut(id: downloads.id, to: String(repeating: "a", count: 41)), .rejected)
        XCTAssertEqual(editor.layout.sections[0].items.first { $0.id == downloads.id }?.label, "Incoming")
        XCTAssertTrue(editor.useOriginalName(id: downloads.id))
        XCTAssertEqual(editor.layout.sections[0].items.first { $0.id == downloads.id }?.label, "Downloads")
        XCTAssertEqual(editor.renameShortcut(id: editor.layout.home.id, to: "Start"), .updated)
        XCTAssertEqual(editor.layout.home.label, "Start")
        XCTAssertEqual(editor.layout.home.path, home)
        XCTAssertTrue(editor.useOriginalName(id: editor.layout.home.id))
        XCTAssertEqual(editor.layout.home.label, "Home")
    }

    func testSectionLimitAndItemLimit() {
        var editor = SidebarEditor(homePath: home, places: places)
        let room = SidebarLayout.maxSections - editor.layout.sections.count
        for _ in 0..<room {
            XCTAssertTrue(editor.addSection())
        }
        XCTAssertFalse(editor.layout.canAddSection)
        XCTAssertFalse(editor.addSection())
        XCTAssertEqual(editor.layout.sections.count, SidebarLayout.maxSections)
        let section = editor.layout.sections.last { $0.userOwned }!
        for index in 0..<SidebarLayout.maxItems {
            XCTAssertTrue(editor.addShortcut(path: "/tmp/item-\(index)", originalName: "Item \(index)",
                                              symbolName: "folder", to: section.id))
        }
        XCTAssertFalse(editor.layout.canAddItem(to: section.id))
        XCTAssertFalse(editor.addShortcut(path: "/tmp/overflow", originalName: "Overflow",
                                           symbolName: "folder", to: section.id))
    }

    func testUnavailablePathAndHiddenVolume() {
        let shortcut = SidebarShortcut(role: .shortcut, path: "/Volumes/Gone", originalName: "Gone", symbolName: "folder")
        XCTAssertTrue(shortcut.isUnavailable { _ in false })
        XCTAssertFalse(shortcut.isUnavailable { $0 == "/Volumes/Gone" })
        XCTAssertFalse(SidebarShortcut(role: .home, path: home, originalName: "Home", symbolName: "house")
            .isUnavailable { _ in false })

        var editor = SidebarEditor(homePath: home, places: places)
        let locations = editor.layout.sections.first { $0.kind == .locations }!
        let volumes = [
            SidebarVolume(name: "Macintosh HD", path: "/", isInternal: true),
            SidebarVolume(name: "Backup", path: "/Volumes/Backup", isInternal: false)
        ]
        XCTAssertEqual(locations.visibleVolumes(volumes).map(\.name), ["Macintosh HD", "Backup"])
        XCTAssertTrue(editor.hideVolume(path: "/Volumes/Backup", in: locations.id))
        XCTAssertEqual(editor.layout.section(id: locations.id)?.visibleVolumes(volumes).map(\.name), ["Macintosh HD"])
        XCTAssertTrue(editor.undo())
        XCTAssertEqual(editor.layout.section(id: locations.id)?.visibleVolumes(volumes).count, 2)
    }

    func testTemplateKeepsOwnSectionsAndSkipsMissingFolders() {
        var editor = SidebarEditor(homePath: home, places: places)
        XCTAssertTrue(editor.addSection())
        editor.commit { snap in
            snap.layout.sections[snap.layout.sections.count - 1].name = "Receipts"
            return true
        }
        let partial = PlaceSet.resolve(home: home) { path in
            !path.hasSuffix("com~apple~CloudDocs") && !path.hasSuffix("/Developer")
                && !path.hasSuffix("/Projects") && !path.hasSuffix("/Code")
        }
        let kept = editor.apply(template: .student, places: partial, keepOwn: true)
        XCTAssertTrue(kept.added.contains { $0.hasPrefix("Today") })
        XCTAssertTrue(kept.removed.contains("Favourites"))
        XCTAssertEqual(kept.kept, ["Receipts"])
        XCTAssertTrue(kept.skipped.contains("iCloud Drive isn't on this Mac"))
        XCTAssertEqual(editor.layout.sections.last?.name, "Receipts")
        XCTAssertEqual(editor.layout.home.path, home)
        XCTAssertTrue(editor.canRestorePrevious)
        XCTAssertTrue(editor.undo())
        XCTAssertEqual(editor.layout.sections.first?.name, "Favourites")

        var withoutOwn = SidebarEditor(homePath: home, places: places)
        _ = withoutOwn.addSection()
        let change = withoutOwn.apply(template: .minimal, places: places, keepOwn: false)
        XCTAssertTrue(change.removed.contains("New Section"))
        XCTAssertTrue(change.kept.isEmpty)
    }

    func testTemplateApplyDoesNotCreateFolders() throws {
        let root = try Fixture.make(prefix: "nookwell-sidebar-")
        defer { try? Fixture.discard(root) }
        let before = try FileManager.default.contentsOfDirectory(atPath: root.path)
        let places = PlaceSet.resolve(home: root.path) { FileManager.default.fileExists(atPath: $0) }
        var editor = SidebarEditor(homePath: root.path, places: places)
        let change = editor.apply(template: .developer, places: places, keepOwn: true)
        let after = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertEqual(before, after)
        XCTAssertTrue(change.skipped.contains("Developer isn't on this Mac"))
        XCTAssertTrue(change.skipped.contains("Projects isn't on this Mac"))
        XCTAssertTrue(change.skipped.contains("Code isn't on this Mac"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Developer").path))
    }

    func testResetRestoresTheDefaultAndUndoBringsTheEditBack() {
        var editor = SidebarEditor(homePath: home, places: places)
        XCTAssertTrue(editor.addSection())
        editor.reset(homePath: home, places: places)
        XCTAssertFalse(editor.layout.sections.contains { $0.userOwned })
        XCTAssertNil(editor.snapshot.previousLayout)
        XCTAssertTrue(editor.undo())
        XCTAssertTrue(editor.layout.sections.contains { $0.name == "New Section" })
    }
}

final class SidebarStoreTests: XCTestCase {
    private let home = "/Users/ada"

    func testRoundTripKeepsOrderNamesAndHiddenRows() throws {
        let root = try Fixture.make(prefix: "nookwell-sidebar-")
        defer { try? Fixture.discard(root) }
        let places = PlaceSet.resolve(home: home) { _ in true }
        var editor = SidebarEditor(homePath: home, places: places)
        let favourites = editor.layout.sections[0].id
        XCTAssertTrue(editor.addShortcut(path: "/Users/ada/Notes", originalName: "Notes",
                                          symbolName: "folder", to: favourites))
        let notes = editor.layout.sections[0].items.last!.id
        XCTAssertEqual(editor.renameShortcut(id: notes, to: "Lecture notes"), .updated)
        let locations = editor.layout.sections.first { $0.kind == .locations }!
        XCTAssertTrue(editor.hideVolume(path: "/Volumes/Backup", in: locations.id))
        let store = SidebarStore(directory: root)
        try store.save(editor.snapshot)

        guard case .loaded(let loaded) = store.load(homePath: home, places: places) else {
            return XCTFail("Expected the saved sidebar")
        }
        XCTAssertEqual(loaded.layout.sections[0].items.last?.label, "Lecture notes")
        XCTAssertEqual(loaded.layout.sections[0].items.last?.path, "/Users/ada/Notes")
        XCTAssertEqual(loaded.layout.sections.first { $0.kind == .locations }?.hiddenPaths, ["/Volumes/Backup"])
        XCTAssertEqual(loaded.layout.sections.map(\.name), editor.layout.sections.map(\.name))
    }

    func testUnreadableFileIsKeptAndTheDefaultReturns() throws {
        let root = try Fixture.make(prefix: "nookwell-sidebar-")
        defer { try? Fixture.discard(root) }
        let outside = root.appendingPathComponent("leave-me.txt")
        try Data("do not touch".utf8).write(to: outside)
        let garbage = Data("{ this is not a sidebar".utf8)
        try garbage.write(to: root.appendingPathComponent("sidebar.json"))
        let store = SidebarStore(directory: root)
        let places = PlaceSet.resolve(home: home) { _ in true }
        guard case .replacedWithDefault(let fresh, let message) = store.load(homePath: home, places: places) else {
            return XCTFail("A broken sidebar file should fall back to the default")
        }
        XCTAssertEqual(message, SidebarLoad.unreadableMessage)
        XCTAssertEqual(fresh.layout.sections.first?.name, "Favourites")
        let backups = try FileManager.default.contentsOfDirectory(atPath: root.path)
            .filter { $0.hasPrefix("sidebar-unreadable-") }
        XCTAssertEqual(backups.count, 1)
        let saved = try Data(contentsOf: root.appendingPathComponent(backups[0]))
        XCTAssertEqual(saved, garbage)
        XCTAssertEqual(try Data(contentsOf: outside), Data("do not touch".utf8))
        try store.save(fresh)
        guard case .loaded = store.load(homePath: home, places: places) else {
            return XCTFail("The replacement sidebar should load")
        }
    }

    func testMissingFileDoesNotInventOne() throws {
        let root = try Fixture.make(prefix: "nookwell-sidebar-")
        defer { try? Fixture.discard(root) }
        let store = SidebarStore(directory: root)
        let places = PlaceSet(paths: [:])
        guard case .missing = store.load(homePath: home, places: places) else {
            return XCTFail("No file yet")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
    }
}

private enum Fixture {
    static func make(prefix: String) throws -> URL {
        let base = FileManager.default.temporaryDirectory.standardizedFileURL
        let root = base.appendingPathComponent("\(prefix)\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let path = root.standardizedFileURL.path
        guard path.hasPrefix(base.path), path.contains(prefix) else {
            throw FixtureError()
        }
        return root
    }

    static func discard(_ url: URL) throws {
        let base = FileManager.default.temporaryDirectory.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(base), path.contains("nookwell-sidebar-") else { return }
        try FileManager.default.removeItem(at: url)
    }

    private struct FixtureError: Error {}
}
