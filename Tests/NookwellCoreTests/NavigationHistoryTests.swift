import XCTest
@testable import NookwellCore

final class NavigationHistoryTests: XCTestCase {
    func testOpenBackForwardAndUp() {
        let root = URL(fileURLWithPath: "/Users/ada", isDirectory: true)
        let docs = root.appendingPathComponent("Docs", isDirectory: true)
        let photos = docs.appendingPathComponent("Photos", isDirectory: true)
        var history = NavigationHistory(current: root)
        XCTAssertFalse(history.canGoBack)
        XCTAssertFalse(history.canGoForward)
        XCTAssertTrue(history.canGoUp)

        XCTAssertTrue(history.open(docs))
        XCTAssertTrue(history.open(photos))
        XCTAssertEqual(history.current.path, "/Users/ada/Docs/Photos")
        XCTAssertTrue(history.goBack())
        XCTAssertEqual(history.current.path, "/Users/ada/Docs")
        XCTAssertTrue(history.canGoForward)
        XCTAssertTrue(history.goForward())
        XCTAssertEqual(history.current.path, "/Users/ada/Docs/Photos")

        XCTAssertTrue(history.goUp())
        XCTAssertEqual(history.current.path, "/Users/ada/Docs")
        XCTAssertFalse(history.canGoForward, "Up is a new visit, so the old forward list is dropped")
        XCTAssertTrue(history.goBack())
        XCTAssertEqual(history.current.path, "/Users/ada/Docs/Photos")
    }

    func testOpeningTheCurrentFolderDoesNothing() {
        var history = NavigationHistory(current: URL(fileURLWithPath: "/Users/ada/Docs", isDirectory: true))
        XCTAssertFalse(history.open(URL(fileURLWithPath: "/Users/ada/Docs/", isDirectory: true)))
        XCTAssertFalse(history.canGoBack)
    }

    func testNewVisitDropsTheForwardList() {
        let root = URL(fileURLWithPath: "/tmp/a", isDirectory: true)
        var history = NavigationHistory(current: root)
        history.open(URL(fileURLWithPath: "/tmp/a/b", isDirectory: true))
        history.open(URL(fileURLWithPath: "/tmp/a/b/c", isDirectory: true))
        XCTAssertTrue(history.goBack())
        history.open(URL(fileURLWithPath: "/tmp/a/b/d", isDirectory: true))
        XCTAssertFalse(history.canGoForward)
        XCTAssertEqual(history.current.path, "/tmp/a/b/d")
        XCTAssertTrue(history.goBack())
        XCTAssertEqual(history.current.path, "/tmp/a/b")
    }

    func testCannotGoPastTheVolumeRoot() {
        var history = NavigationHistory(current: URL(fileURLWithPath: "/", isDirectory: true))
        XCTAssertFalse(history.canGoUp)
        XCTAssertFalse(history.goUp())
        XCTAssertFalse(history.goBack())
        XCTAssertFalse(history.goForward())
        XCTAssertEqual(history.current.path, "/")
    }

    func testUpFromHomeReachesTheParent() {
        var history = NavigationHistory(current: URL(fileURLWithPath: "/Users/ada", isDirectory: true))
        XCTAssertTrue(history.goUp())
        XCTAssertEqual(history.current.path, "/Users")
        XCTAssertTrue(history.goUp())
        XCTAssertEqual(history.current.path, "/")
        XCTAssertFalse(history.goUp())
    }

    func testPathCrumbsAndGoToPath() {
        let url = URL(fileURLWithPath: "/Users/ada/Downloads", isDirectory: true)
        let crumbs = pathCrumbs(for: url, rootTitle: "This Mac")
        XCTAssertEqual(crumbs.map(\.title), ["This Mac", "Users", "ada", "Downloads"])
        XCTAssertEqual(crumbs.map(\.url.path), ["/", "/Users", "/Users/ada", "/Users/ada/Downloads"])
        XCTAssertEqual(pathCrumbs(for: URL(fileURLWithPath: "/", isDirectory: true), rootTitle: "This Mac").map(\.title), ["This Mac"])

        let home = URL(fileURLWithPath: "/Users/ada", isDirectory: true)
        let current = URL(fileURLWithPath: "/Users/ada/Docs", isDirectory: true)
        XCTAssertEqual(FolderPath.resolve("~/Downloads", current: current, home: home)?.path, "/Users/ada/Downloads")
        XCTAssertEqual(FolderPath.resolve("~", current: current, home: home)?.path, "/Users/ada")
        XCTAssertEqual(FolderPath.resolve("/tmp/box", current: current, home: home)?.path, "/tmp/box")
        XCTAssertEqual(FolderPath.resolve("Photos", current: current, home: home)?.path, "/Users/ada/Docs/Photos")
        XCTAssertEqual(FolderPath.resolve("  ", current: current, home: home), nil)
        XCTAssertEqual(FolderPath.resolve("", current: current, home: home), nil)
    }

    func testNormalizeDropsDotSegmentsAndTrailingSlash() {
        let url = FolderURL.normalize(URL(fileURLWithPath: "/Users/ada/Docs/../Downloads/", isDirectory: true))
        XCTAssertEqual(url.path, "/Users/ada/Downloads")
    }
}
