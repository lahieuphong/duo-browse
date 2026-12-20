import XCTest

/// UI test chạy hoàn toàn bằng trang HTML cục bộ (scheme `duobrowse-test:`), không cần Internet.
/// Các kịch bản QA01–QA06 của bản 02 nằm trong `QAUITests`.
final class DuoBrowseUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: Khởi động

    @MainActor
    func testLaunchShowsTwoBalancedPanesWithCompactStartPages() {
        let screen = BrowserScreen.launch()
        for pane in ["A", "B"] {
            XCTAssertTrue(screen.badge(pane).exists)
            XCTAssertTrue(screen.button("shortcut.apple.\(pane)").exists)
            XCTAssertTrue(screen.button("shortcut.wikipedia.\(pane)").exists)
            XCTAssertFalse(screen.app.textFields["start.field.\(pane)"].exists,
                           "Không được có ô tìm kiếm thứ hai trong cùng khung")
            XCTAssertFalse(screen.button("back.\(pane)").isEnabled, "Quay lại phải bị vô hiệu ở trang bắt đầu")
            XCTAssertFalse(screen.button("reload.\(pane)").isEnabled, "Tải lại phải bị vô hiệu ở trang bắt đầu")
            XCTAssertFalse(screen.webView(pane).exists, "Chưa được kết nối trước khi người dùng chọn")
            XCTAssertFalse(screen.progress(pane).exists, "Không có đường tiến độ khi không tải")
            // Lối tắt đầu tiên nằm gọn ngay dưới thanh địa chỉ.
            let gap = screen.button("shortcut.test1.\(pane)").frame.minY - screen.address(pane).frame.maxY
            XCTAssertLessThan(gap, 60, "Lối tắt phải nằm gần thanh địa chỉ")
        }
        XCTAssertLessThan(screen.badge("A").frame.minY, screen.badge("B").frame.minY, "A phải ở trên B")
        XCTAssertTrue(screen.isActive("A"), "Lúc mở app, khung A là khung đang dùng")
        XCTAssertFalse(screen.isActive("B"))
        XCTAssertEqual(screen.dividerReading()?.first, "A")
        XCTAssertEqual(screen.firstPercent(), 50)

        // Nhãn trợ năng nêu rõ khung.
        XCTAssertEqual(screen.button("back.B").label, "Quay lại, khung B")
        XCTAssertEqual(screen.button("reload.A").label, "Tải lại, khung A")
        XCTAssertEqual(screen.button("more.B").label, "Thêm thao tác, khung B")
        XCTAssertEqual(screen.address("A").label, "Địa chỉ, khung A")
    }

    // MARK: Bàn phím

    @MainActor
    func testKeyboardKeepsFieldVisibleAndRestoresExactLayout() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 1, in: "B")
        let frameA = screen.webView("A").frame
        let frameB = screen.webView("B").frame

        // Ô địa chỉ của B (khung dưới): bắt đầu sửa không làm dịch nội dung web.
        screen.beginEditingAddress("B")
        XCTAssertEqual(screen.address("B").value as? String, "duobrowse-test://local/page1",
                       "Khi sửa phải thấy URL đầy đủ")
        XCTAssertTrue(screen.address("B").isHittable)
        XCTAssertTrue(screen.button("cancel.B").isHittable, "Nút Hủy phải nằm trong hàng và nhìn thấy được")
        XCTAssertFalse(screen.button("reload.B").exists, "Nút phụ thu lại khi sửa địa chỉ")
        screen.waitUntil("bàn phím chưa mở") { screen.keyboard.exists }
        XCTAssertEqual(screen.webView("A").frame, frameA, "Nội dung khung A bị dịch khi sửa địa chỉ B")
        XCTAssertEqual(screen.webView("B").frame.minY, frameB.minY, "Nội dung khung B bị dịch khi sửa địa chỉ")
        screen.button("cancel.B").tap()
        screen.waitUntil("bố cục chưa trở lại sau khi Hủy") {
            screen.webView("A").frame == frameA && screen.webView("B").frame == frameB
        }
        XCTAssertEqual(screen.address("B").value as? String, "local/page1")

        // Ô nhập HTML sát đáy khung dưới (B) rồi khung trên (A).
        for pane in ["B", "A"] {
            let input = screen.pageInput(pane)
            screen.typeInPageInput(pane, text: "x")
            XCTAssertTrue(input.isHittable, "Ô nhập ở \(pane) bị che")
            let accessoryTop = screen.keyboardDoneButton.frame.minY
            XCTAssertLessThanOrEqual(input.frame.maxY, accessoryTop + 1, "Ô nhập ở \(pane) nằm dưới bàn phím")
            XCTAssertTrue(screen.badge(pane == "A" ? "B" : "A").exists, "Nhãn của khung kia phải còn thấy")
            screen.dismissWebKeyboard()
            screen.waitUntil("bố cục chưa trở lại sau khi đóng bàn phím ở \(pane)") {
                screen.webView("A").frame == frameA && screen.webView("B").frame == frameB
            }
        }
    }

    // MARK: Xoay màn hình và chuyển nền

    @MainActor
    func testRotationAndBackgroundingKeepPagesAndAxisFollowsOrientation() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 2, in: "B")
        let codeA = screen.documentCode(in: "A", page: 1)
        let codeB = screen.documentCode(in: "B", page: 2)

        XCUIDevice.shared.orientation = .landscapeLeft
        screen.waitUntil("chưa chuyển sang trái/phải") {
            screen.webView("A").frame.maxX <= screen.webView("B").frame.minX
        }
        XCTAssertEqual((screen.divider.value as? String)?.hasPrefix("Khung trái A"), true,
                       "Tên vị trí trong giá trị thanh chia phải theo trục ngang")
        // Bàn phím mở ở chế độ ngang không được làm đổi trục.
        screen.typeInPageInput("B", text: "ngang")
        XCTAssertLessThanOrEqual(screen.webView("A").frame.maxX, screen.webView("B").frame.minX)
        screen.dismissWebKeyboard()

        XCUIDevice.shared.orientation = .portrait
        screen.waitUntil("chưa quay về trên/dưới") { screen.webView("A").frame.maxY <= screen.webView("B").frame.minY }

        XCUIDevice.shared.press(.home)
        screen.waitUntil("app chưa vào nền") {
            screen.app.state == .runningBackground || screen.app.state == .runningBackgroundSuspended
        }
        screen.app.activate()
        screen.waitUntil("app chưa trở lại") { screen.app.state == .runningForeground }

        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA)
        XCTAssertEqual(screen.documentCode(in: "B", page: 2), codeB)
        XCTAssertEqual(screen.pageInput("B").value as? String, "ngang")
    }

    // MARK: Điều hướng, cửa sổ mới và hộp thoại

    @MainActor
    func testBlockedAddressesShowBannerOnlyInThatPane() {
        let screen = BrowserScreen.launch()
        screen.beginEditingAddress("A")
        screen.address("A").typeText("javascript:alert(1)\n")
        XCTAssertTrue(screen.bannerTitle("A").waitForExistence(timeout: 5))
        XCTAssertEqual(screen.bannerTitle("A").label, "Địa chỉ bị chặn")
        XCTAssertFalse(screen.bannerTitle("B").exists)
        XCTAssertFalse(screen.webView("A").exists, "Không được tải gì khi địa chỉ bị chặn")

        screen.beginEditingAddress("A")
        screen.address("A").clearAndType("http://example.com\n")
        screen.waitUntil("chưa báo HTTP") { screen.bannerTitle("A").label == "Chỉ hỗ trợ HTTPS" }
        XCTAssertEqual(screen.button("banner.action.A").label, "Thử HTTPS")
        screen.button("cancel.A").tap()
        screen.button("banner.close.A").tap()
        screen.waitUntil("thông báo chưa đóng") { !screen.bannerTitle("A").exists }
    }

    @MainActor
    func testTargetBlankOpensOnceInSourcePaneAndScriptPopupIsBlocked() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 1, in: "B")
        let codeB = screen.documentCode(in: "B", page: 1)

        screen.tapInPage(screen.link("Mở liên kết target blank", in: "A"), in: "A")
        _ = screen.documentCode(in: "A", page: 2)
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB, "Khung B không được bị đè")
        screen.button("back.A").tap()
        _ = screen.documentCode(in: "A", page: 1)
        screen.waitUntil("liên kết target=_blank tạo nhiều hơn một mục lịch sử") {
            !screen.button("back.A").isEnabled
        }

        screen.tapInPage(screen.webView("A").buttons["Mở cửa sổ bằng script"], in: "A")
        XCTAssertTrue(screen.bannerTitle("A").waitForExistence(timeout: 5))
        XCTAssertEqual(screen.bannerTitle("A").label, "Đã chặn cửa sổ bật lên")
        XCTAssertFalse(screen.bannerTitle("B").exists)
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB)
    }

    @MainActor
    func testJavaScriptConfirmUsesNativeDialogForThatPane() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "B")
        screen.tapInPage(screen.webView("B").buttons["Hộp xác nhận"], in: "B")
        let alert = screen.app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.label.hasPrefix("Khung B"), "Hộp thoại phải nêu rõ khung: \(alert.label)")
        alert.buttons["OK"].tap()
        XCTAssertTrue(screen.webView("B").staticTexts["CONFIRM-OK"].waitForExistence(timeout: 5))
    }

    // MARK: Xóa dữ liệu một khung

    @MainActor
    func testClearingDataOfAAfterSwapResetsOnlyA() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.follow("Sang trang tiếp theo", in: "A", toPage: 2)
        screen.open(testPage: 1, in: "B")
        let codeB = screen.documentCode(in: "B", page: 1)
        screen.typeInPageInput("B", text: "con nguyen")
        screen.dismissWebKeyboard()

        // Sau khi đổi chỗ, A ở dưới nhưng lệnh xóa vẫn gọi đúng hồ sơ A.
        screen.menu("A", choose: "Đổi chỗ")
        screen.waitUntil("A chưa xuống dưới") { !screen.isAOnTop() }
        screen.menu("A", choose: "Xóa dữ liệu khung A")
        let alert = screen.app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.label.contains("khung A"))
        alert.buttons["Xóa dữ liệu khung A"].tap()

        XCTAssertTrue(screen.button("shortcut.test1.A").waitForExistence(timeout: 10), "A phải về trang bắt đầu")
        screen.waitUntil("lịch sử của A chưa được làm sạch") { !screen.button("back.A").isEnabled }
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB)
        XCTAssertEqual(screen.pageInput("B").value as? String, "con nguyen")
        XCTAssertEqual(screen.dividerReading()?.first, "B", "Xóa dữ liệu không được đổi bố cục")
    }
}
