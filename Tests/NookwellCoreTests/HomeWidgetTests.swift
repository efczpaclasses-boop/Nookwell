import XCTest
@testable import NookwellCore

final class HomeWidgetTests: XCTestCase {
    func testFreshOrderAndPinnedStartsUnset() {
        let board = HomeBoard.fresh()
        XCTAssertEqual(board.widgets.map(\.kind), [.storage, .downloads, .pinned])
        XCTAssertNil(board.widgets[2].pinnedPath)
        XCTAssertEqual(board.pinnedLook(id: board.widgets[2].id, exists: { _ in true }), .choose)
    }

    func testAddRemoveReorderUndoAndLimits() {
        var editor = HomeEditor()
        XCTAssertFalse(editor.add(.storage), "Storage is already on Home")
        XCTAssertFalse(editor.add(.pinned), "A pinned folder needs a chosen path")
        XCTAssertEqual(editor.board.widgets.count, 3)
        XCTAssertTrue(editor.add(.pinned, pinnedPath: "/Users/ada/Receipts", pinnedName: "Receipts"))
        let receipts = editor.board.widgets.first { $0.pinnedName == "Receipts" }!
        XCTAssertTrue(editor.retarget(receipts.id, path: "/Users/ada/Archive", name: "Archive"))
        XCTAssertEqual(editor.board.widgets.first { $0.id == receipts.id }?.pinnedName, "Archive")
        XCTAssertTrue(editor.undo())
        XCTAssertEqual(editor.board.widgets.first { $0.id == receipts.id }?.pinnedPath, "/Users/ada/Receipts")
        XCTAssertTrue(editor.add(.recent))
        XCTAssertTrue(editor.add(.clock))
        XCTAssertTrue(editor.add(.workspaces))
        XCTAssertTrue(editor.add(.pinned, pinnedPath: "/Users/ada/Photos", pinnedName: "Photos"))
        XCTAssertFalse(editor.add(.pinned, pinnedPath: "/Users/ada/Tax", pinnedName: "Tax"))
        XCTAssertFalse(editor.add(.clock))
        let full = HomeBoard(widgets: (0..<9).map { HomeWidget(kind: .pinned, pinnedPath: "/p/\($0)", pinnedName: "P") })
        XCTAssertTrue(full.isFull)
        var fullEditor = HomeEditor(board: full)
        XCTAssertFalse(fullEditor.add(.recent))
        let recent = editor.board.widgets.first { $0.kind == .recent }!
        XCTAssertTrue(editor.move(id: recent.id, direction: -1))
        XCTAssertEqual(editor.board.widgets.map(\.kind)[3], .recent)
        XCTAssertTrue(editor.remove(id: recent.id))
        XCTAssertFalse(editor.board.widgets.contains { $0.kind == .recent })
        XCTAssertTrue(editor.undo())
        XCTAssertTrue(editor.board.widgets.contains { $0.id == recent.id })
        editor.reset()
        XCTAssertEqual(editor.board.widgets.map(\.kind), [.storage, .downloads, .pinned])
        XCTAssertTrue(editor.undo())
        XCTAssertTrue(editor.board.widgets.contains { $0.kind == .recent })
    }

    func testWideWidgetWrapsToTheNextRow() {
        let board = HomeBoard(widgets: [
            HomeWidget(kind: .downloads),
            HomeWidget(kind: .pinned),
            HomeWidget(kind: .storage),
            HomeWidget(kind: .clock)
        ])
        let rows = board.rows()
        XCTAssertEqual(rows.map { $0.map(\.kind) }, [
            [.downloads, .pinned],
            [.storage, .clock]
        ])
        let fresh = HomeBoard.fresh().rows()
        XCTAssertEqual(fresh.map { $0.map(\.kind) }, [[.storage, .downloads], [.pinned]])
    }

    func testMissingPinnedFolderComesBackWhenThePathExists() {
        var board = HomeBoard.fresh()
        let id = board.widgets[2].id
        board.widgets[2].pinnedPath = "/Volumes/Backup/Receipts"
        board.widgets[2].pinnedName = "Receipts"
        XCTAssertEqual(board.pinnedLook(id: id, exists: { _ in false }),
                       .missing(name: "Receipts", path: "/Volumes/Backup/Receipts"))
        XCTAssertEqual(board.pinnedLook(id: id, exists: { $0 == "/Volumes/Backup/Receipts" }),
                       .ready(name: "Receipts", path: "/Volumes/Backup/Receipts"))
    }

    func testRemovingAPinnedWidgetDoesNotNeedTheFolder() throws {
        let root = try WidgetFixture.make()
        defer { try? WidgetFixture.discard(root) }
        let folder = root.appendingPathComponent("Receipts", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: folder.appendingPathComponent("note.txt"))
        let before = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        var editor = HomeEditor()
        XCTAssertTrue(editor.add(.pinned, pinnedPath: folder.path, pinnedName: "Receipts"))
        let id = editor.board.widgets.last!.id
        XCTAssertTrue(editor.remove(id: id))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), before)
    }

    func testDownloadsCountIsLooseFilesFromTheLastSevenDays() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let recent = now.addingTimeInterval(-2 * 24 * 60 * 60)
        let old = now.addingTimeInterval(-8 * 24 * 60 * 60)
        let count = DownloadsTally.looseNewCount([
            DownloadEntry(isDirectory: false, isHidden: false, added: recent),
            DownloadEntry(isDirectory: false, isHidden: false, added: old),
            DownloadEntry(isDirectory: true, isHidden: false, added: recent),
            DownloadEntry(isDirectory: false, isHidden: true, added: recent),
            DownloadEntry(isDirectory: false, isHidden: false, added: nil)
        ], now: now)
        XCTAssertEqual(count, 1)
    }

    func testRecentFilesAreNewestFirstAndBounded() throws {
        let older = Date(timeIntervalSince1970: 100)
        let newer = Date(timeIntervalSince1970: 500)
        let files = RecentFiles.newest([
            OpenedFile(path: "/a", name: "a", lastUsed: older),
            OpenedFile(path: "/b", name: "b", lastUsed: newer),
            OpenedFile(path: "/c", name: "c", lastUsed: older)
        ], limit: 2)
        XCTAssertEqual(files.map(\.path), ["/b", "/a"])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 15, minute: 0))!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 9, minute: 5))!
        XCTAssertEqual(RecentFiles.relative(morning, now: now, calendar: calendar), "Today 09:05")
    }

    func testClockFollowsTheHourCycle() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let morning = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 9, minute: 5)))
        let evening = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 21, minute: 5)))
        let day = ClockFace.describe(date: morning, calendar: calendar, twentyFourHour: true)
        XCTAssertEqual(day.time, "09:05")
        XCTAssertTrue(day.week.hasPrefix("Week "))
        XCTAssertEqual(ClockFace.describe(date: evening, calendar: calendar, twentyFourHour: false).time, "9:05 pm")
        XCTAssertEqual(VolumeMath.usedFraction(free: 40, total: 100), 0.6, accuracy: 0.001)
        XCTAssertEqual(VolumeMath.usedFraction(free: 0, total: 0), 0)
    }

    func testCardDragOffersCopyAndNeverMove() {
        let offer = DragOffer.cardDrag()
        XCTAssertEqual(offer, .copy)
        XCTAssertFalse(offer.contains(.move))
        XCTAssertFalse(offer.contains(.link))
        XCTAssertFalse(offer.contains(.generic))
    }

    func testWidgetLayoutRoundTripSkipsUnknownKinds() throws {
        let root = try WidgetFixture.make()
        defer { try? WidgetFixture.discard(root) }
        var editor = HomeEditor()
        XCTAssertTrue(editor.add(.pinned, pinnedPath: "/Users/ada/Receipts", pinnedName: "Receipts"))
        XCTAssertTrue(editor.move(id: editor.board.widgets[0].id, direction: 1))
        let store = HomeStore(directory: root)
        try store.save(editor.board)
        guard case .loaded(let loaded) = store.load() else { return XCTFail("Expected a saved board") }
        XCTAssertEqual(loaded.widgets.map(\.kind), editor.board.widgets.map(\.kind))
        XCTAssertEqual(loaded.widgets.first { $0.pinnedName == "Receipts" }?.pinnedPath, "/Users/ada/Receipts")

        let unknown = """
        {"version":1,"widgets":[
          {"id":"11111111-1111-1111-1111-111111111111","kind":"storage"},
          {"id":"22222222-2222-2222-2222-222222222222","kind":"nope"},
          {"id":"33333333-3333-3333-3333-333333333333","kind":"downloads","pinnedPath":null}
        ]}
        """
        try unknown.data(using: .utf8)!.write(to: store.fileURL)
        guard case .loaded(let partial) = store.load() else { return XCTFail("Unknown entries are skipped") }
        XCTAssertEqual(partial.widgets.map(\.kind), [.storage, .downloads])

        try Data("not json".utf8).write(to: store.fileURL)
        guard case .replacedWithDefault(let fresh) = store.load() else { return XCTFail("A broken file uses the default") }
        XCTAssertEqual(fresh.widgets.map(\.kind), [.storage, .downloads, .pinned])
        let backups = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix("widgets-unreadable-") }
        XCTAssertEqual(backups.count, 1)
    }

    func testRemovedTemplateRowsAreStruckThrough() {
        let places = PlaceSet.resolve(home: "/Users/ada") { _ in true }
        let current = SidebarLayout.standard(homePath: "/Users/ada", places: places)
        let proposed = current.applying(.minimal, places: places, keepOwn: true).layout
        let struck = proposed.afterRows(comparedWith: current).filter(\.struck).map(\.title)
        XCTAssertTrue(struck.contains("Desktop"))
        XCTAssertTrue(struck.contains("Applications"))
        XCTAssertTrue(struck.contains("Layouts"))
        XCTAssertTrue(struck.contains("Tags"))
        XCTAssertFalse(struck.contains("Downloads"))
        XCTAssertFalse(struck.contains("Documents"))
    }
}

private enum WidgetFixture {
    static func make() throws -> URL {
        let base = FileManager.default.temporaryDirectory.standardizedFileURL
        let root = base.appendingPathComponent("nookwell-widgets-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        guard root.path.hasPrefix(base.path), root.path.contains("nookwell-widgets-") else { throw FixtureError() }
        return root
    }

    static func discard(_ url: URL) throws {
        let base = FileManager.default.temporaryDirectory.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(base), path.contains("nookwell-widgets-") else { return }
        try FileManager.default.removeItem(at: url)
    }

    private struct FixtureError: Error {}
}
