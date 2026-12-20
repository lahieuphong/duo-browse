import XCTest

/// UI test chạy hoàn toàn bằng hai trang HTML cục bộ (scheme `duobrowse-test:`), không cần Internet.
final class DuoBrowseUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: Khởi động

    @MainActor
    func testLaunchShowsTwoBalancedPanesWithStartPages() {
        let screen = BrowserScreen.launch()
        for pane in ["A", "B"] {
            XCTAssertTrue(screen.app.staticTexts["badge.\(pane)"].exists)
            XCTAssertTrue(screen.button("shortcut.apple.\(pane)").exists)
            XCTAssertTrue(screen.button("shortcut.wikipedia.\(pane)").exists)
            XCTAssertTrue(screen.app.textFields["start.field.\(pane)"].exists)
            XCTAssertFalse(screen.button("back.\(pane)").isEnabled, "Quay lại phải bị vô hiệu ở trang bắt đầu")
            XCTAssertFalse(screen.button("reload.\(pane)").isEnabled, "Tải lại phải bị vô hiệu ở trang bắt đầu")
            XCTAssertFalse(screen.webView(pane).exists, "Chưa được kết nối trước khi người dùng chọn")
        }
        let badgeA = screen.app.staticTexts["badge.A"].frame
        let badgeB = screen.app.staticTexts["badge.B"].frame
        XCTAssertLessThan(badgeA.minY, badgeB.minY, "A phải ở trên B")
        // Thanh chia nằm quanh giữa màn hình; tỉ lệ 50/50 chính xác được đo khi đã có trang (xem test dưới).
        let relativeDivider = screen.divider.frame.midY / screen.app.windows.firstMatch.frame.height
        XCTAssertEqual(relativeDivider, 0.5, accuracy: 0.05)
    }

    // MARK: Bài kiểm tra quan trọng (mục 1)

    @MainActor
    func testCriticalFlowKeepsTypedTextHistoryAndReadingPositionPerPane() {
        let screen = BrowserScreen.launch()

        // A: trang 1 → trang 2 để có lịch sử; B: trang 1.
        screen.open(testPage: 1, in: "A")
        screen.webView("A").links["Sang trang tiếp theo"].firstMatch.tap()
        let codeA = screen.documentCode(in: "A", page: 2)
        screen.open(testPage: 1, in: "B")
        let codeB = screen.documentCode(in: "B", page: 1)
        XCTAssertTrue(screen.button("back.A").isEnabled)
        XCTAssertFalse(screen.button("back.B").isEnabled)
        XCTAssertEqual(screen.shareOfA(), 0.5, accuracy: 0.01, "Mở app phải là 50/50")

        // Cuộn A tới giữa bài viết.
        let headingA = screen.heading("Trang thử nghiệm 2", in: "A")
        XCTAssertTrue(headingA.waitForExistence(timeout: 5))
        for _ in 0..<4 { screen.webView("A").swipeUp() }
        screen.waitUntil("A chưa cuộn khỏi đầu bài") { !headingA.isHittable }

        // B: gõ một đoạn chưa gửi rồi đóng bàn phím.
        let draft = "ban nhap B 42"
        screen.typeInPageInput("B", text: draft)
        screen.dismissWebKeyboard()
        XCTAssertEqual(screen.pageInput("B").value as? String, draft)

        // Kéo thanh chia, đổi chỗ, phóng to B rồi quay về chế độ chia.
        let shareBefore = screen.shareOfA()
        screen.dragDivider(by: -140)
        screen.waitUntil("thanh chia chưa di chuyển") { screen.shareOfA() < shareBefore - 0.08 }

        screen.menu("A", choose: "Đổi chỗ")
        screen.waitUntil("A chưa xuống dưới") { !screen.isAOnTop() }

        screen.menu("B", choose: "Phóng to")
        screen.waitUntil("B chưa phóng to") { !screen.webView("A").exists }
        XCTAssertTrue(screen.button("restore.B").exists, "Khung phóng to phải luôn có lối quay về hai khung")
        screen.button("restore.B").tap()
        screen.waitUntil("chưa quay về hai khung") { screen.webView("A").exists && screen.webView("B").exists }
        XCTAssertFalse(screen.isAOnTop(), "Thứ tự sau khi đổi chỗ phải được giữ khi chia lại")

        // Không trang nào bị tải lại; nội dung, vị trí đọc và địa chỉ đi theo đúng phiên.
        XCTAssertEqual(screen.documentCode(in: "A", page: 2), codeA)
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB)
        XCTAssertEqual(screen.pageInput("B").value as? String, draft)
        XCTAssertFalse(headingA.isHittable, "Vị trí đọc của A bị đưa về đầu trang")
        XCTAssertEqual(screen.address("A").value as? String, "local/page2")
        XCTAssertEqual(screen.address("B").value as? String, "local/page1")

        // Back/Forward chỉ đổi đúng khung A.
        screen.button("back.A").tap()
        _ = screen.documentCode(in: "A", page: 1)
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB)
        screen.menu("A", choose: "Tiến")
        _ = screen.documentCode(in: "A", page: 2)
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB)
        XCTAssertEqual(screen.pageInput("B").value as? String, draft)
        XCTAssertFalse(screen.button("back.B").isEnabled)
    }

    // MARK: Kéo và đổi chỗ 20 lần

    @MainActor
    func testDragAndSwapTwentyTimesNeverReloads() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 2, in: "B")
        let codeA = screen.documentCode(in: "A", page: 1)
        let codeB = screen.documentCode(in: "B", page: 2)
        screen.typeInPageInput("A", text: "giu nguyen")
        screen.dismissWebKeyboard()

        for round in 1...20 {
            screen.dragDivider(by: round.isMultiple(of: 2) ? 120 : -120)
            let aWasOnTop = screen.isAOnTop()
            screen.menu("A", choose: "Đổi chỗ")
            screen.waitUntil("lần đổi chỗ \(round) chưa xong") { screen.isAOnTop() != aWasOnTop }
            let share = screen.shareOfA()
            XCTAssertGreaterThanOrEqual(share, 0.22, "Lần \(round): khung A nhỏ hơn giới hạn 25%")
            XCTAssertLessThanOrEqual(share, 0.78, "Lần \(round): khung A lớn hơn giới hạn 75%")
        }

        XCTAssertTrue(screen.isAOnTop(), "20 lần đổi chỗ phải đưa A về trên")
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA)
        XCTAssertEqual(screen.documentCode(in: "B", page: 2), codeB)
        XCTAssertEqual(screen.pageInput("A").value as? String, "giu nguyen")
    }

    // MARK: Thanh chia

    @MainActor
    func testDividerClampsBetween25And75PercentAndDoubleTapBalances() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 1, in: "B")

        screen.dragDivider(by: -1000)
        screen.waitUntil("chưa chạm giới hạn trên") { screen.shareOfA() < 0.3 }
        XCTAssertEqual(screen.shareOfA(), 0.25, accuracy: 0.03)

        screen.dragDivider(by: 2000)
        screen.waitUntil("chưa chạm giới hạn dưới") { screen.shareOfA() > 0.7 }
        XCTAssertEqual(screen.shareOfA(), 0.75, accuracy: 0.03)

        screen.divider.doubleTap()
        screen.waitUntil("chạm hai lần chưa chia đều") { abs(screen.shareOfA() - 0.5) < 0.01 }
    }

    // MARK: Bàn phím

    @MainActor
    func testKeyboardKeepsFieldVisibleAndRestoresExactLayout() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 1, in: "B")
        let frameA = screen.webView("A").frame
        let frameB = screen.webView("B").frame

        // Ô địa chỉ của B.
        screen.beginEditingAddress("B")
        XCTAssertEqual(screen.address("B").value as? String, "duobrowse-test://local/page1",
                       "Khi sửa phải thấy URL đầy đủ")
        XCTAssertTrue(screen.address("B").isHittable)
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
        // Bàn phím mở ở chế độ ngang không được làm đổi trục.
        screen.typeInPageInput("B", text: "ngang")
        XCTAssertLessThanOrEqual(screen.webView("A").frame.maxX, screen.webView("B").frame.minX)
        screen.dismissWebKeyboard()

        XCUIDevice.shared.orientation = .portrait
        screen.waitUntil("chưa quay về trên/dưới") { screen.webView("A").frame.maxY <= screen.webView("B").frame.minY }

        XCUIDevice.shared.press(.home)
        screen.waitUntil("app chưa vào nền") { screen.app.state == .runningBackground || screen.app.state == .runningBackgroundSuspended }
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

        screen.webView("A").links["Mở liên kết target blank"].tap()
        _ = screen.documentCode(in: "A", page: 2)
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB, "Khung B không được bị đè")
        screen.button("back.A").tap()
        _ = screen.documentCode(in: "A", page: 1)
        screen.waitUntil("liên kết target=_blank tạo nhiều hơn một mục lịch sử") {
            !screen.button("back.A").isEnabled
        }

        screen.webView("A").buttons["Mở cửa sổ bằng script"].tap()
        XCTAssertTrue(screen.bannerTitle("A").waitForExistence(timeout: 5))
        XCTAssertEqual(screen.bannerTitle("A").label, "Đã chặn cửa sổ bật lên")
        XCTAssertFalse(screen.bannerTitle("B").exists)
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB)
    }

    @MainActor
    func testJavaScriptConfirmUsesNativeDialogForThatPane() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "B")
        screen.webView("B").buttons["Hộp xác nhận"].tap()
        let alert = screen.app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.label.hasPrefix("Khung B"), "Hộp thoại phải nêu rõ khung: \(alert.label)")
        alert.buttons["OK"].tap()
        XCTAssertTrue(screen.webView("B").staticTexts["CONFIRM-OK"].waitForExistence(timeout: 5))
    }

    // MARK: Xóa dữ liệu một khung

    @MainActor
    func testClearingDataOfAResetsOnlyA() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.webView("A").links["Sang trang tiếp theo"].firstMatch.tap()
        _ = screen.documentCode(in: "A", page: 2)
        screen.open(testPage: 1, in: "B")
        let codeB = screen.documentCode(in: "B", page: 1)
        screen.typeInPageInput("B", text: "con nguyen")
        screen.dismissWebKeyboard()

        screen.menu("A", choose: "Xóa dữ liệu khung A")
        let alert = screen.app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.label.contains("khung A"))
        alert.buttons["Xóa dữ liệu khung A"].tap()

        XCTAssertTrue(screen.button("shortcut.test1.A").waitForExistence(timeout: 10), "A phải về trang bắt đầu")
        screen.waitUntil("lịch sử của A chưa được làm sạch") { !screen.button("back.A").isEnabled }
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB)
        XCTAssertEqual(screen.pageInput("B").value as? String, "con nguyen")
    }
}

extension XCUIElement {
    /// Xóa nội dung của ô đang sửa (bằng nút xóa của UITextField nếu có) rồi gõ chuỗi mới.
    func clearAndType(_ text: String) {
        let clearButton = buttons.firstMatch
        if clearButton.exists {
            clearButton.tap()
        } else if let current = value as? String, !current.isEmpty {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }
}
