import XCTest
@testable import NookwellCore

final class SidebarModelTests: XCTestCase {
    func testOpensOnHome() {
        XCTAssertEqual(SidebarModel().selection, .home)
    }

    func testOrderFollowsSpec() {
        let model = SidebarModel()
        XCTAssertEqual(model.allItems, [.home, .workspaces, .downloads])
        XCTAssertEqual(model.sections.map(\.title), [nil, "Workspaces", "Favourites"])
    }

    func testEveryItemAppearsOnceWithTitleAndSymbol() {
        let items = SidebarModel().allItems
        XCTAssertEqual(Set(items).count, items.count)
        XCTAssertEqual(Set(items), Set(SidebarItem.allCases))
        for item in items {
            XCTAssertFalse(item.title.isEmpty)
            XCTAssertFalse(item.symbol.isEmpty)
            XCTAssertFalse(item.placeholderMessage.isEmpty)
        }
    }

    func testSelect() {
        var model = SidebarModel()
        XCTAssertTrue(model.select(.downloads))
        XCTAssertEqual(model.selection, .downloads)
        XCTAssertTrue(model.select(.workspaces))
        XCTAssertEqual(model.selection, .workspaces)
    }
}
