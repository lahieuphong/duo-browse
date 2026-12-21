import XCTest

/// Kịch bản QA03 của bản 03: nhiều tab, dấu trang, lịch sử, chế độ riêng tư và xóa dữ liệu khung.
/// Chỉ dùng trang thử nghiệm cục bộ và địa chỉ giả `duobrowse.test` (tên miền dành riêng, không có
/// máy chủ thật). Mọi bước chờ theo điều kiện.
///
/// Phần không kiểm tra được bằng UI test (ảnh trong trình chuyển app, cookie, tệp trên máy, hộp thoại
/// của tab nền) nằm ở unit test `PaneTabsTests`, `ProfileLibraryTests` và `SplitBrowserControllerTests`.
final class QA03UITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func visibleMarker(in screen: BrowserScreen, pane: String) -> XCUIElement? {
        let web = screen.webView(pane).frame
        let markers = screen.webView(pane).staticTexts.matching(NSPredicate(format: "label MATCHES %@", "Mục [0-9]+"))
        return markers.allElementsBoundByIndex.first { marker in
            marker.isHittable && marker.frame.minY >= web.minY && marker.frame.maxY <= web.minY + web.height / 2
        }
    }

    // MARK: QA03-01

    /// A1, A2, B1: bản nháp ở B1, cuộn A1, đổi qua A2 rồi về A1; đổi chỗ 35/65, xoay, phóng to, chia lại.
    @MainActor
    func testQA03_01_TabsKeepPagesDraftsReadingPositionAndLayout() throws {
        let screen = BrowserScreen.launch()
        XCTAssertEqual(screen.tabCountValue("A"), "1 tab thường")
        screen.open(testPage: 1, in: "A")
        screen.follow("Sang trang tiếp theo", in: "A", toPage: 2)
        let codeA1 = screen.documentCode(in: "A", page: 2)
        let topA1 = screen.heading("Trang thử nghiệm 2", in: "A")
        for _ in 0..<3 { screen.webView("A").swipeUp(velocity: .slow) }
        screen.waitUntil("A1 chưa cuộn khỏi đầu bài") { !topA1.isHittable }
        let marker = try XCTUnwrap(visibleMarker(in: screen, pane: "A")).label

        screen.open(testPage: 1, in: "B")
        let codeB1 = screen.documentCode(in: "B", page: 1)
        let formDraft = "Biểu mẫu B1"
        screen.typeInPageInput("B", text: formDraft)
        screen.dismissWebKeyboard()
        screen.beginEditingAddress("B")
        screen.address("B").clearAndType("nhap-dia-chi-B1")
        // Chuyển con trỏ sang ô địa chỉ A rồi hủy ở A: B thoát sửa nhưng bản nháp vẫn ở lại trong tab B1.
        screen.beginEditingAddress("A")
        screen.waitUntil("B chưa thoát sửa địa chỉ") { !screen.button("cancel.B").exists }
        screen.button("cancel.A").tap()
        screen.waitUntil("A chưa thoát sửa địa chỉ") { !screen.button("cancel.A").exists }

        screen.newTab("A")
        XCTAssertEqual(screen.tabCountValue("A"), "2 tab thường")
        screen.open(testPage: 1, in: "A")
        let codeA2 = screen.documentCode(in: "A", page: 1)
        XCTAssertFalse(screen.button("back.A").isEnabled, "A2 có Quay lại/Tiến riêng")
        attachScreenshot("QA03-01-A2")

        screen.selectTab("A", 1)
        XCTAssertEqual(screen.documentCode(in: "A", page: 2), codeA1, "A1 không bị tải lại")
        XCTAssertTrue(screen.webView("A").staticTexts[marker].firstMatch.isHittable, "A1 giữ vị trí đọc")
        XCTAssertTrue(screen.button("back.A").isEnabled)
        XCTAssertEqual(screen.address("A").value as? String, "local/page2")

        screen.dragDivider(toFirstFraction: 0.35)
        screen.waitForFirstPercent(34...36, "chưa đặt được 35/65")
        screen.menu("A", choose: "Đổi chỗ")
        screen.waitUntil("A chưa xuống dưới") { !screen.isAOnTop() }
        let swapped = try XCTUnwrap(screen.dividerReading())
        XCTAssertEqual(swapped.first, "B")
        XCTAssertTrue((64...66).contains(swapped.firstPercent), "B mang 65% lên trên")
        let swappedValue = screen.divider.value as? String

        XCUIDevice.shared.orientation = .landscapeLeft
        screen.waitUntil("chưa xoay ngang") { screen.webView("B").frame.maxX <= screen.webView("A").frame.minX }
        XCUIDevice.shared.orientation = .portrait
        screen.waitUntil("chưa xoay dọc") { screen.webView("B").frame.maxY <= screen.webView("A").frame.minY }
        screen.menu("A", choose: "Phóng to")
        screen.waitUntil("A chưa phóng to") { !screen.webView("B").exists }
        screen.button("restore.A").tap()
        screen.waitUntil("chưa chia lại") { screen.webView("B").exists && screen.divider.exists }
        XCTAssertEqual(screen.divider.value as? String, swappedValue, "B vẫn 65% ở trên")

        XCTAssertEqual(screen.documentCode(in: "A", page: 2), codeA1)
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB1)
        XCTAssertEqual(screen.pageInput("B").value as? String, formDraft)
        screen.beginEditingAddress("B")
        XCTAssertEqual(screen.address("B").value as? String, "nhap-dia-chi-B1", "Bản nháp địa chỉ của B1 còn nguyên")
        screen.button("cancel.B").tap()

        screen.selectTab("A", 2)
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA2, "A2 không bị tải lại")
        XCTAssertFalse(screen.button("back.A").isEnabled)
        attachScreenshot("QA03-01-sau-doi-cho")
    }

    // MARK: QA03-02

    /// A1 tải chậm rồi chuyển sang A2: lượt tải của A1 không chiếm A2. Đóng tab nền, tab cuối, hủy đóng tất cả.
    @MainActor
    func testQA03_02_BackgroundLoadsNeverTakeOverAndCloseRules() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.tapInPage(screen.link("Trang tải chậm", in: "A"), in: "A")
        screen.waitUntil("A1 chưa bắt đầu tải chậm") { screen.button("reload.A").label.hasPrefix("Dừng") }

        screen.newTab("A")
        screen.open(testPage: 2, in: "A")
        let codeA2 = screen.documentCode(in: "A", page: 2)

        // Chờ A1 (đang ở nền) tải xong: tiêu đề trong danh sách tab đổi sang trang 3.
        screen.openTabList("A")
        let rowA1 = screen.tabRow("A", 1)
        screen.waitUntil(timeout: 15, "A1 ở nền chưa tải xong") { rowA1.label.contains("Trang thử nghiệm 3") }
        XCTAssertTrue((screen.tabRow("A", 2).value as? String)?.contains("đang xem") == true, "Vẫn đang xem A2")
        attachScreenshot("QA03-02-danh-sach-tab")
        screen.closeTabList("A")
        XCTAssertEqual(screen.documentCode(in: "A", page: 2), codeA2, "A2 không bị A1 chiếm hay tải lại")
        XCTAssertEqual(screen.address("A").value as? String, "local/page2")
        XCTAssertFalse(screen.bannerTitle("A").exists)

        // Đóng tab nền: vẫn xem A2.
        screen.openTabList("A")
        screen.button("tab.close.A.1").tap()
        screen.waitUntil("chưa đóng A1") { screen.tabRows("A").count == 1 }
        XCTAssertTrue((screen.tabRow("A", 1).value as? String)?.contains("đang xem") == true)

        // Hủy “Đóng tất cả”: không đổi gì.
        screen.button("tabs.new.A").tap()
        screen.waitUntil("chưa mở tab mới") { !screen.tabList("A").exists }
        screen.openTabList("A")
        XCTAssertEqual(screen.tabRows("A").count, 2)
        screen.button("tabs.closeAll.A").tap()
        let cancel = screen.app.alerts.buttons["Hủy"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertEqual(screen.tabRows("A").count, 2, "Hủy đóng tất cả không đóng tab nào")

        // Đóng tab thường cuối cùng: còn đúng một tab trống mới.
        screen.button("tab.close.A.2").tap()
        screen.waitUntil("chưa đóng tab 2") { screen.tabRows("A").count == 1 }
        screen.button("tab.close.A.1").tap()
        screen.waitUntil("chưa thay bằng tab trống") {
            screen.tabRows("A").count == 1 && screen.tabRow("A", 1).label.hasPrefix("Trang bắt đầu")
        }
        screen.closeTabList("A")
        XCTAssertTrue(screen.button("shortcut.test1.A").exists, "Tab trống mới ở trang bắt đầu")
        XCTAssertEqual(screen.tabCountValue("A"), "1 tab thường")
        XCTAssertEqual(screen.tabCountValue("B"), "1 tab thường", "Khung B không bị ảnh hưởng")
    }

    // MARK: QA03-04

    /// Thêm, sửa trùng, tìm, mở trong tab mới, xóa, mở lại app; địa chỉ sai; hai hồ sơ cùng trang khác tên.
    @MainActor
    func testQA03_04_BookmarksPerProfile() {
        let screen = BrowserScreen.launch()
        screen.addBookmark("A", title: "Bài một", url: "https://duobrowse.test/bai?id=1")
        screen.addBookmark("A", title: "Bài hai", url: "https://duobrowse.test/bai?id=2")

        // Địa chỉ sai không bao giờ thành tìm kiếm.
        screen.addBookmark("A", title: "Sai", url: "khong phai dia chi", expectSaved: false)
        XCTAssertTrue(screen.app.otherElements["bookmark.error"].waitForExistence(timeout: 5)
            || screen.app.staticTexts["Địa chỉ không hợp lệ. Kiểm tra lại rồi thử lại."].exists)
        screen.button("bookmark.cancel").tap()

        // Cùng URL (khác hoa thường, cổng mặc định) trong một hồ sơ: sửa mục đang có.
        screen.addBookmark("A", title: "Bài một (sửa)", url: "HTTPS://DUOBROWSE.TEST:443/bai?id=1")
        screen.addBookmark("B", title: "Tên ở B", url: "https://duobrowse.test/bai?id=1")

        screen.openBookmarks("A")
        XCTAssertEqual(screen.bookmarkRows("A").count, 2)
        XCTAssertTrue(screen.app.staticTexts["Bài một (sửa)"].exists)
        XCTAssertFalse(screen.app.staticTexts["Tên ở B"].exists, "Dấu trang của B không lẫn sang A")
        attachScreenshot("QA03-04-dau-trang-A")

        let search = screen.app.searchFields.firstMatch
        search.tap()
        search.typeText("hai")
        screen.waitUntil("tìm chưa lọc") { screen.bookmarkRows("A").count == 1 }
        XCTAssertTrue(screen.app.staticTexts["Bài hai"].exists)
        // Nút Hủy của thanh tìm theo ngôn ngữ hệ thống: xóa chữ đã gõ thay vì bấm nút đó.
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
        screen.waitUntil("chưa bỏ tìm") { screen.bookmarkRows("A").count == 2 }

        // Xóa: vuốt rồi bấm Xóa.
        let rowTwo = screen.app.cells.containing(.staticText, identifier: "Bài hai").firstMatch
        rowTwo.swipeLeft()
        screen.app.buttons["Xóa"].firstMatch.tap()
        screen.waitUntil("chưa xóa") { screen.bookmarkRows("A").count == 1 }

        // Mở trong tab mới của cùng khung.
        screen.bookmarkRows("A").firstMatch.press(forDuration: 1)
        let openInNewTab = screen.app.buttons["Mở trong tab mới"]
        XCTAssertTrue(openInNewTab.waitForExistence(timeout: 5))
        openInNewTab.tap()
        screen.waitUntil("chưa mở tab mới từ dấu trang") { screen.tabCountValue("A") == "2 tab thường" }
        XCTAssertEqual(screen.tabCountValue("B"), "1 tab thường")

        screen.openBookmarks("B")
        XCTAssertEqual(screen.bookmarkRows("B").count, 1)
        XCTAssertTrue(screen.app.staticTexts["Tên ở B"].exists)
        screen.dismissSheet(doneButton: "bookmarks.done.B")

        // Mở lại app: dấu trang còn, đúng hồ sơ.
        let relaunched = screen.relaunchKeepingLibrary()
        relaunched.openBookmarks("A")
        XCTAssertEqual(relaunched.bookmarkRows("A").count, 1)
        XCTAssertTrue(relaunched.app.staticTexts["Bài một (sửa)"].exists)
        relaunched.dismissSheet(doneButton: "bookmarks.done.A")
    }

    // MARK: QA03-05

    /// Lịch sử mặc định tắt, chỉ bật cho A; trang nội bộ không được ghi; mở lại app giữ tùy chọn; tắt lại.
    @MainActor
    func testQA03_05_HistoryIsOffByDefaultAndPerProfile() {
        let screen = BrowserScreen.launch()
        screen.openHistory("A")
        XCTAssertTrue(screen.app.cells["history.enable.A"].exists, "Mặc định tắt, có nút bật cho khung A")
        attachScreenshot("QA03-05-lich-su-tat")
        screen.app.cells["history.enable.A"].tap()
        XCTAssertTrue(screen.app.cells["history.disable.A"].waitForExistence(timeout: 5))
        XCTAssertFalse(screen.button("history.clear.A").isEnabled, "Chưa có mục nào để xóa")
        screen.dismissSheet(doneButton: "history.done.A")

        screen.openHistory("B")
        XCTAssertTrue(screen.app.cells["history.enable.B"].exists, "Bật A không bật B")
        screen.dismissSheet(doneButton: "history.done.B")

        // Trang thử nghiệm nội bộ không phải HTTPS: không bao giờ vào lịch sử.
        screen.open(testPage: 1, in: "A")
        screen.follow("Sang trang tiếp theo", in: "A", toPage: 2)
        screen.openHistory("A")
        XCTAssertTrue(screen.app.staticTexts["Chưa có mục nào."].exists)
        XCTAssertEqual(screen.app.cells.matching(NSPredicate(format: "identifier BEGINSWITH 'history.row.'")).count, 0)
        screen.dismissSheet(doneButton: "history.done.A")

        let relaunched = screen.relaunchKeepingLibrary()
        relaunched.openHistory("A")
        XCTAssertTrue(relaunched.app.cells["history.disable.A"].exists, "Tùy chọn bật được giữ sau khi mở lại")
        relaunched.app.cells["history.disable.A"].tap()
        XCTAssertTrue(relaunched.app.cells["history.enable.A"].waitForExistence(timeout: 5))
        relaunched.dismissSheet(doneButton: "history.done.A")
        relaunched.openHistory("B")
        XCTAssertTrue(relaunched.app.cells["history.enable.B"].exists)
        relaunched.dismissSheet(doneButton: "history.done.B")
    }

    // MARK: QA03-06

    /// Tab riêng tư: nhãn luôn hiện (kể cả khi phóng to), không có thư viện, nhóm giữ trong RAM khi
    /// chuyển sang Thường, lớp che được gỡ khi quay lại app, đóng tab riêng tư cuối trở về tab thường.
    @MainActor
    func testQA03_06_PrivateTabsAreMarkedAndKeptOnlyInMemory() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        let codeNormal = screen.documentCode(in: "A", page: 1)

        screen.openTabList("A")
        screen.selectTabGroup("A", private: true)
        XCTAssertTrue(screen.button("tabs.newPrivate.A").waitForExistence(timeout: 5), "Nhóm riêng tư trống mời tạo tab")
        screen.button("tabs.newPrivate.A").tap()
        screen.waitUntil("chưa mở tab riêng tư") { !screen.tabList("A").exists }
        XCTAssertTrue(screen.privateIndicator("A").waitForExistence(timeout: 5))
        XCTAssertEqual(screen.privateIndicator("A").label, "Tab riêng tư, khung A")
        XCTAssertEqual(screen.tabCountValue("A"), "1 tab riêng tư")
        XCTAssertFalse(screen.privateIndicator("B").exists)
        XCTAssertTrue(screen.app.staticTexts["start.note.A"].label.contains("riêng tư"))
        screen.open(testPage: 2, in: "A")
        attachScreenshot("QA03-06-tab-rieng-tu")

        // Không tạo dấu trang, không có thư viện của hồ sơ thường.
        screen.button("more.A").tap()
        XCTAssertTrue(screen.app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Phóng to'")).firstMatch
            .waitForExistence(timeout: 5))
        XCTAssertFalse(screen.app.buttons["Dấu trang"].exists)
        XCTAssertFalse(screen.app.buttons["Thêm dấu trang"].exists)
        XCTAssertFalse(screen.app.buttons["Lịch sử"].exists)
        screen.app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Phóng to'")).firstMatch.tap()
        screen.waitUntil("A chưa phóng to") { !screen.webView("B").exists }
        XCTAssertTrue(screen.privateIndicator("A").exists, "Nhãn riêng tư vẫn hiện khi phóng to")
        attachScreenshot("QA03-06-phong-to")
        screen.button("restore.A").tap()
        // B đang ở trang bắt đầu nên chưa có web view: chờ thanh chia.
        screen.waitUntil("chưa chia lại") { screen.divider.exists }

        // Ra nền với danh sách tab đang mở rồi quay lại: lớp che được gỡ, nội dung còn nguyên.
        screen.openTabList("A")
        XCUIDevice.shared.press(.home)
        screen.waitUntil("app chưa ra nền") { screen.app.state != .runningForeground }
        screen.app.activate()
        screen.waitUntil("app chưa quay lại") { screen.app.state == .runningForeground }
        XCTAssertTrue(screen.tabList("A").waitForExistence(timeout: 5))
        screen.waitUntil("lớp che chưa được gỡ") { !screen.app.otherElements["privacyCover"].exists }

        // Chuyển sang Thường: nhóm riêng tư vẫn giữ trong RAM.
        screen.selectTabGroup("A", private: false)
        screen.waitUntil("chưa về nhóm thường") { !screen.privateIndicator("A").exists }
        XCTAssertTrue(screen.tabList("A").buttons["Riêng tư (1)"].exists)
        screen.closeTabList("A")
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeNormal)
        screen.openTabList("A")
        screen.selectTabGroup("A", private: true)
        screen.waitUntil("chưa về nhóm riêng tư") { screen.privateIndicator("A").exists }
        _ = screen.documentCode(in: "A", page: 2)

        // Đóng tab riêng tư cuối: kết thúc phiên, trở về tab thường trước đó.
        screen.button("tab.close.A.1").tap()
        XCTAssertTrue(screen.button("tabs.newPrivate.A").waitForExistence(timeout: 5))
        screen.closeTabList("A")
        XCTAssertFalse(screen.privateIndicator("A").exists)
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeNormal)
        XCTAssertEqual(screen.tabCountValue("A"), "1 tab thường")
    }

    // MARK: QA03-07

    /// Sau khi đổi chỗ, xóa dữ liệu A khi A có tab thường, tab riêng tư và tab đang tải.
    @MainActor
    func testQA03_07_ClearingPaneAAfterSwapLeavesBUntouched() throws {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 2, in: "B")
        let codeB = screen.documentCode(in: "B", page: 2)
        let draft = "Đang soạn ở B"
        screen.typeInPageInput("B", text: draft)
        screen.dismissWebKeyboard()
        screen.open(testPage: 1, in: "A")
        screen.addBookmark("A", title: "Giữ lại", url: "https://duobrowse.test/bai?id=7")
        screen.newTab("A")
        screen.open(testPage: 1, in: "A")
        screen.tapInPage(screen.link("Trang tải chậm", in: "A"), in: "A")
        screen.newTab("A", private: true)
        screen.open(testPage: 2, in: "A")

        screen.menu("A", choose: "Đổi chỗ")
        screen.waitUntil("A chưa xuống dưới") { !screen.isAOnTop() }
        let ratio = screen.divider.value as? String

        screen.menu("A", choose: "Xóa dữ liệu khung A")
        let alert = screen.app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'tab thường và riêng tư'"))
            .firstMatch.exists)
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'cặp website đã lưu và khung B'"))
            .firstMatch.exists)
        attachScreenshot("QA03-07-xac-nhan")
        alert.buttons["Xóa dữ liệu khung A"].tap()

        XCTAssertTrue(screen.bannerTitle("A").waitForExistence(timeout: 15))
        XCTAssertEqual(screen.bannerTitle("A").label, "Đã xóa dữ liệu khung A")
        XCTAssertEqual(screen.tabCountValue("A"), "1 tab thường")
        XCTAssertFalse(screen.privateIndicator("A").exists)
        XCTAssertTrue(screen.button("shortcut.test1.A").exists)
        XCTAssertFalse(screen.isAOnTop(), "Thứ tự sau đổi chỗ được giữ")
        XCTAssertEqual(screen.divider.value as? String, ratio)
        XCTAssertEqual(screen.documentCode(in: "B", page: 2), codeB, "B không bị tải lại")
        XCTAssertEqual(screen.pageInput("B").value as? String, draft)
        XCTAssertEqual(screen.tabCountValue("B"), "1 tab thường")
        attachScreenshot("QA03-07-sau-khi-xoa")

        screen.openBookmarks("A")
        XCTAssertTrue(screen.app.staticTexts["Giữ lại"].exists, "Dấu trang được giữ")
        screen.dismissSheet(doneButton: "bookmarks.done.A")
    }
}
