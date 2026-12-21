import XCTest
@testable import DuoBrowse

/// Quy tắc chọn và đóng tab của một khung (thuần, không có web view).
final class TabCollectionTests: XCTestCase {
    private func makeCollection(normal count: Int) -> (TabCollection, [TabID]) {
        let first = TabID()
        var collection = TabCollection(firstTab: first)
        var ids = [first]
        for _ in 1..<count {
            let id = TabID()
            collection.add(id, to: .normal)
            ids.append(id)
        }
        return (collection, ids)
    }

    func testStartsWithOneNormalTabAndNoPrivateSession() {
        let first = TabID()
        let collection = TabCollection(firstTab: first)
        XCTAssertEqual(collection.selected, first)
        XCTAssertEqual(collection.group, .normal)
        XCTAssertEqual(collection.tabs(in: .normal), [first])
        XCTAssertFalse(collection.hasPrivateSession)
        XCTAssertNil(collection.selection(in: .private))
    }

    func testClosingABackgroundTabKeepsTheSelection() {
        var (collection, ids) = makeCollection(normal: 3)
        collection.select(ids[1])
        XCTAssertEqual(collection.close(ids[2]) { XCTFail("Không cần tab thay thế"); return TabID() }, .closed)
        XCTAssertEqual(collection.selected, ids[1])
        XCTAssertEqual(collection.close(ids[0]) { TabID() }, .closed)
        XCTAssertEqual(collection.selected, ids[1])
    }

    func testClosingTheCurrentTabSelectsTheNextNeighbourThenThePreviousOne() {
        var (collection, ids) = makeCollection(normal: 4)
        collection.select(ids[1])
        _ = collection.close(ids[1]) { TabID() }
        XCTAssertEqual(collection.selected, ids[2], "Ưu tiên tab kế bên phía sau")
        collection.select(ids[3])
        _ = collection.close(ids[3]) { TabID() }
        XCTAssertEqual(collection.selected, ids[2], "Tab cuối danh sách: chọn tab phía trước")
    }

    func testClosingTheLastNormalTabGivesAFreshBlankTab() {
        var (collection, ids) = makeCollection(normal: 1)
        let replacement = TabID()
        XCTAssertEqual(collection.close(ids[0]) { replacement }, .replacedLastNormal(replacement: replacement))
        XCTAssertEqual(collection.tabs(in: .normal), [replacement])
        XCTAssertEqual(collection.selected, replacement)
    }

    func testClosingTheLastPrivateTabEndsThePrivateSessionAndReturnsToThePreviousNormalTab() {
        var (collection, ids) = makeCollection(normal: 2)
        collection.select(ids[0])
        let private1 = TabID()
        let private2 = TabID()
        collection.add(private1, to: .private)
        collection.add(private2, to: .private)
        XCTAssertEqual(collection.group, .private)
        XCTAssertEqual(collection.selected, private2)

        XCTAssertEqual(collection.close(private2) { TabID() }, .closed)
        XCTAssertEqual(collection.selected, private1)
        XCTAssertEqual(collection.close(private1) { XCTFail("Không tạo tab thường mới"); return TabID() },
                       .endedPrivateSession)
        XCTAssertFalse(collection.hasPrivateSession)
        XCTAssertEqual(collection.group, .normal)
        XCTAssertEqual(collection.selected, ids[0], "Trở về đúng tab thường đang chọn trước đó")
    }

    func testEachGroupRemembersItsSelectionAndAnEmptyPrivateGroupCannotBeShown() {
        var (collection, ids) = makeCollection(normal: 2)
        XCTAssertFalse(collection.show(.private), "Nhóm riêng tư trống: giao diện mời tạo tab đầu tiên")
        XCTAssertEqual(collection.group, .normal)

        collection.select(ids[0])
        let privateTab = TabID()
        collection.add(privateTab, to: .private)
        XCTAssertTrue(collection.show(.normal))
        XCTAssertEqual(collection.selected, ids[0])
        XCTAssertTrue(collection.show(.private))
        XCTAssertEqual(collection.selected, privateTab)
        XCTAssertEqual(collection.group(of: privateTab), .private)
        XCTAssertEqual(collection.group(of: ids[1]), .normal)
    }

    func testCloseAllOnlyAffectsTheConfirmedGroup() {
        var (collection, ids) = makeCollection(normal: 3)
        let privateTab = TabID()
        collection.add(privateTab, to: .private)

        let replacement = TabID()
        XCTAssertEqual(collection.closeAll(in: .normal) { replacement }, ids)
        XCTAssertEqual(collection.tabs(in: .normal), [replacement])
        XCTAssertEqual(collection.tabs(in: .private), [privateTab], "Đóng tất cả tab thường không chạm tab riêng tư")
        XCTAssertEqual(collection.selected, privateTab)

        XCTAssertEqual(collection.closeAll(in: .private) { XCTFail("Không tạo tab mới"); return TabID() }, [privateTab])
        XCTAssertEqual(collection.tabs(in: .normal), [replacement])
        XCTAssertEqual(collection.group, .normal)
    }

    func testClosingAnUnknownTabChangesNothing() {
        var (collection, _) = makeCollection(normal: 2)
        let before = collection
        XCTAssertEqual(collection.close(TabID()) { TabID() }, .notFound)
        XCTAssertEqual(collection, before)
    }
}
