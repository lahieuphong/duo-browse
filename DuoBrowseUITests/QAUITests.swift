import XCTest

/// Kịch bản QA01–QA06 của bản 02. Chỉ dùng trang thử nghiệm cục bộ; mọi bước chờ theo điều kiện.
///
/// Quy ước đổi chỗ (giữ từ bản 01): mỗi phiên mang theo phần diện tích của mình,
/// nên A trên 35% / B dưới 65% thành B trên 65% / A dưới 35%.
final class QAUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func attachScreenshot(_ name: String) {
        // Chụp cả màn hình: app.screenshot() cắt lệch khung khi máy nằm ngang.
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func coordinate(_ screen: BrowserScreen, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        screen.app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    /// Mốc “Mục n” trên cùng đang nằm trong nửa trên của web view A.
    @MainActor
    private func visibleMarker(in screen: BrowserScreen, pane: String) -> XCUIElement? {
        let web = screen.webView(pane).frame
        let markers = screen.webView(pane).staticTexts.matching(NSPredicate(format: "label MATCHES %@", "Mục [0-9]+"))
        return markers.allElementsBoundByIndex.first { marker in
            marker.isHittable && marker.frame.minY >= web.minY && marker.frame.maxY <= web.minY + web.height / 2
        }
    }

    // MARK: QA01

    /// Cuộn A tới một mốc, gõ ở B, đặt 35/65, đổi chỗ, phóng to B, chia lại, xoay ngang rồi dọc.
    @MainActor
    func testQA01_PagesDraftHistoryAndReadingPositionSurviveEveryLayoutChange() throws {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.follow("Sang trang tiếp theo", in: "A", toPage: 2)
        let codeA = screen.documentCode(in: "A", page: 2)
        screen.open(testPage: 1, in: "B")
        let codeB = screen.documentCode(in: "B", page: 1)
        XCTAssertTrue(screen.button("back.A").isEnabled)
        XCTAssertFalse(screen.button("back.B").isEnabled)
        XCTAssertEqual(screen.firstPercent(), 50, "Mở app phải là 50/50")

        // A: cuộn tới một mốc giữa bài.
        let topA = screen.heading("Trang thử nghiệm 2", in: "A")
        XCTAssertTrue(topA.waitForExistence(timeout: 5))
        for _ in 0..<3 { screen.webView("A").swipeUp(velocity: .slow) }
        screen.waitUntil("A chưa cuộn khỏi đầu bài") { !topA.isHittable }
        let marker = try XCTUnwrap(visibleMarker(in: screen, pane: "A"), "Không thấy mốc đọc trong A")
        let markerName = marker.label

        // B: gõ một đoạn chưa gửi vào ô nhập sát đáy rồi đóng bàn phím.
        let draft = "Đang soạn ở B"
        screen.typeInPageInput("B", text: draft)
        screen.dismissWebKeyboard()
        XCTAssertEqual(screen.pageInput("B").value as? String, draft)

        // Đặt 35/65.
        screen.dragDivider(toFirstFraction: 0.35)
        screen.waitForFirstPercent(34...36, "chưa đặt được 35/65")
        let chosen = screen.firstPercent()
        XCTAssertEqual(screen.dividerReading()?.first, "A")

        // Đổi chỗ: B lên trên, mỗi phiên giữ phần diện tích của mình.
        screen.menu("A", choose: "Đổi chỗ")
        screen.waitUntil("A chưa xuống dưới") { !screen.isAOnTop() }
        let swapped = try XCTUnwrap(screen.dividerReading())
        XCTAssertEqual(swapped.first, "B")
        XCTAssertEqual(swapped.firstPercent, 100 - chosen)
        XCTAssertEqual(swapped.second, "A")
        XCTAssertEqual(swapped.secondPercent, chosen)
        let swappedValue = screen.divider.value as? String

        // Phóng to B rồi chia lại.
        screen.menu("B", choose: "Phóng to")
        screen.waitUntil("B chưa phóng to") { !screen.webView("A").exists && !screen.divider.exists }
        XCTAssertFalse(screen.badge("A").exists, "Khung bị ẩn phải ra khỏi thứ tự đọc")
        XCTAssertTrue(screen.button("restore.B").exists, "Khung phóng to phải luôn có lối quay về hai khung")
        screen.button("restore.B").tap()
        screen.waitUntil("chưa quay về hai khung") { screen.webView("A").exists && screen.divider.exists }
        XCTAssertEqual(screen.divider.value as? String, swappedValue, "Chia lại phải về đúng tỉ lệ trước khi phóng to")
        XCTAssertFalse(screen.isAOnTop(), "Thứ tự sau khi đổi chỗ phải được giữ khi chia lại")
        let markerAgain = screen.webView("A").staticTexts[markerName].firstMatch
        XCTAssertTrue(markerAgain.isHittable, "Vị trí đọc của A bị đổi sau kéo, đổi chỗ, phóng to")

        // Xoay ngang rồi dọc.
        XCUIDevice.shared.orientation = .landscapeLeft
        screen.waitUntil("chưa chuyển sang trái/phải") {
            screen.webView("B").frame.maxX <= screen.webView("A").frame.minX
        }
        XCTAssertEqual(screen.dividerReading()?.first, "B")
        XCUIDevice.shared.orientation = .portrait
        screen.waitUntil("chưa quay về trên/dưới") {
            screen.webView("B").frame.maxY <= screen.webView("A").frame.minY
        }
        XCTAssertEqual(screen.divider.value as? String, swappedValue, "Xoay máy không được đổi tỉ lệ đã chọn")

        // Không trang nào bị tải lại; bản nháp, vị trí đọc, lịch sử và địa chỉ đi theo đúng phiên.
        XCTAssertEqual(screen.documentCode(in: "A", page: 2), codeA)
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB)
        XCTAssertEqual(screen.pageInput("B").value as? String, draft)
        XCTAssertFalse(topA.isHittable, "Vị trí đọc của A bị đưa về đầu trang")
        XCTAssertEqual(screen.address("A").value as? String, "local/page2")
        XCTAssertEqual(screen.address("B").value as? String, "local/page1")
        XCTAssertTrue(screen.button("back.A").isEnabled)
        XCTAssertFalse(screen.button("back.B").isEnabled)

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

    // MARK: QA02

    /// Liên kết ở khung chưa chọn mở ngay lần chạm đầu; cuộn, chọn chữ, thu phóng và vuốt cạnh
    /// gần thanh chia không kéo thanh chia.
    @MainActor
    func testQA02_FirstTapWorksAndGesturesNearDividerDoNotDragIt() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 1, in: "B")

        screen.badge("A").tap()
        screen.waitUntil("A chưa thành khung đang dùng") { screen.isActive("A") && !screen.isActive("B") }

        // B chưa được chọn: liên kết phải mở ngay ở lần chạm đầu tiên.
        screen.link("Sang trang tiếp theo", in: "B").tap()
        _ = screen.documentCode(in: "B", page: 2)
        XCTAssertTrue(screen.isActive("B"), "Chạm vào trang B phải chuyển khung đang dùng sang B")
        XCTAssertFalse(screen.isActive("A"))

        let ratio = screen.divider.value as? String
        let divider = screen.divider.frame
        let topA = screen.heading("Trang thử nghiệm 1", in: "A")

        // Cuộn A, bắt đầu ở giữa, cách thanh chia 40 pt.
        coordinate(screen, divider.midX, divider.minY - 40).press(
            forDuration: 0.05, thenDragTo: coordinate(screen, divider.midX, divider.minY - 260),
            withVelocity: .default, thenHoldForDuration: 0.1
        )
        screen.waitUntil("A chưa cuộn") { !topA.isHittable }
        XCTAssertEqual(screen.divider.value as? String, ratio, "Cuộn gần thanh chia đã kéo thanh chia")

        // Cuộn ở mép bên, sát thanh chia.
        coordinate(screen, divider.width * 0.12, divider.minY - 8).press(
            forDuration: 0.05, thenDragTo: coordinate(screen, divider.width * 0.12, divider.minY - 160),
            withVelocity: .default, thenHoldForDuration: 0.1
        )
        XCTAssertEqual(screen.divider.value as? String, ratio, "Cuộn ở mép bên đã kéo thanh chia")

        // Vuốt ngang ngay trên tay nắm.
        coordinate(screen, divider.midX - 60, divider.minY - 6).press(
            forDuration: 0.05, thenDragTo: coordinate(screen, divider.midX + 100, divider.minY - 6),
            withVelocity: .default, thenHoldForDuration: 0.1
        )
        XCTAssertEqual(screen.divider.value as? String, ratio, "Vuốt ngang đã kéo thanh chia")

        // Thu phóng trang A.
        screen.webView("A").pinch(withScale: 1.6, velocity: 2)
        XCTAssertEqual(screen.divider.value as? String, ratio, "Thu phóng đã kéo thanh chia")
        screen.webView("A").pinch(withScale: 0.6, velocity: -2)

        // Giữ để chọn chữ gần thanh chia (trên ô nhập cố định ở đáy trang). Làm sau khi thu phóng:
        // trên màn hình nhỏ, menu sửa (Sao chép, Tra cứu…) hiện ra có thể nằm dưới ngón tay thu phóng.
        coordinate(screen, divider.width * 0.25, divider.minY - 90).press(forDuration: 1.2)
        XCTAssertEqual(screen.divider.value as? String, ratio, "Chọn chữ đã kéo thanh chia")

        // Vuốt từ cạnh trái để quay lại ở B, ngay dưới thanh chia.
        let webB = screen.webView("B").frame
        coordinate(screen, 1, webB.minY + 60).press(
            forDuration: 0.05, thenDragTo: coordinate(screen, webB.width * 0.85, webB.minY + 60),
            withVelocity: .fast, thenHoldForDuration: 0
        )
        _ = screen.documentCode(in: "B", page: 1)
        XCTAssertEqual(screen.divider.value as? String, ratio, "Vuốt cạnh đã kéo thanh chia")
    }

    // MARK: QA03

    /// Các mốc 25/35/49/50/51/65/75, chạm hai lần, Chia đều, lưu tỉ lệ và mở lại app.
    @MainActor
    func testQA03_DividerMarksSnapDoubleTapAndSavedRatio() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 1, in: "B")

        let marks: [(target: CGFloat, expected: ClosedRange<Int>)] = [
            (0.10, 25...25), (0.25, 25...26), (0.35, 34...36), (0.49, 50...50), (0.50, 50...50),
            (0.51, 50...50), (0.65, 64...66), (0.75, 74...75), (0.90, 75...75),
        ]
        for mark in marks {
            screen.dragDivider(toFirstFraction: mark.target)
            screen.waitForFirstPercent(mark.expected, "thả ở \(mark.target) phải cho \(mark.expected)")
        }

        screen.dragDivider(toFirstFraction: 0.35)
        screen.waitForFirstPercent(34...36, "chưa về 35/65")
        screen.divider.doubleTap()
        screen.waitForFirstPercent(50...50, "chạm hai lần chưa chia đều")

        screen.dragDivider(toFirstFraction: 0.65)
        screen.waitForFirstPercent(64...66, "chưa về 65/35")
        screen.menu("B", choose: "Chia đều")
        screen.waitForFirstPercent(50...50, "Chia đều chưa về 50/50")

        // Tỉ lệ và thứ tự được lưu sau thao tác hoàn tất, và còn nguyên khi mở lại app.
        screen.dragDivider(toFirstFraction: 0.35)
        screen.waitForFirstPercent(34...36, "chưa về 35/65")
        screen.menu("A", choose: "Đổi chỗ")
        screen.waitUntil("chưa đổi chỗ") { screen.dividerReading()?.first == "B" }
        let saved = screen.divider.value as? String
        let relaunched = screen.relaunchKeepingLayout()
        XCTAssertEqual(relaunched.divider.value as? String, saved, "Tỉ lệ đã lưu phải còn sau khi mở lại app")
    }

    /// 20 vòng kéo, đổi chỗ, phóng to, chia lại: không trang nào tải lại, tỉ lệ luôn trong giới hạn.
    @MainActor
    func testQA03_TwentyCyclesOfDragSwapMaximizeRestoreNeverReload() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 2, in: "B")
        let codeA = screen.documentCode(in: "A", page: 1)
        let codeB = screen.documentCode(in: "B", page: 2)
        screen.typeInPageInput("A", text: "giu nguyen")
        screen.dismissWebKeyboard()

        for round in 1...20 {
            screen.dragDivider(toFirstFraction: round.isMultiple(of: 2) ? 0.7 : 0.3)
            let aWasOnTop = screen.isAOnTop()
            screen.menu("A", choose: "Đổi chỗ")
            screen.waitUntil("vòng \(round): chưa đổi chỗ") { screen.isAOnTop() != aWasOnTop }
            let share = screen.shareOfA()
            XCTAssertGreaterThanOrEqual(share, 0.22, "Vòng \(round): khung A nhỏ hơn giới hạn 25%")
            XCTAssertLessThanOrEqual(share, 0.78, "Vòng \(round): khung A lớn hơn giới hạn 75%")
            let ratio = screen.divider.value as? String

            let pane = round.isMultiple(of: 3) ? "A" : "B"
            let other = pane == "A" ? "B" : "A"
            screen.menu(pane, choose: "Phóng to")
            screen.waitUntil("vòng \(round): \(pane) chưa phóng to") { !screen.webView(other).exists }
            screen.button("restore.\(pane)").tap()
            screen.waitUntil("vòng \(round): chưa chia lại") {
                screen.webView(other).exists && screen.divider.exists
            }
            XCTAssertEqual(screen.divider.value as? String, ratio, "Vòng \(round): chia lại sai tỉ lệ")
        }

        XCTAssertTrue(screen.isAOnTop(), "20 lần đổi chỗ phải đưa A về trên")
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA)
        XCTAssertEqual(screen.documentCode(in: "B", page: 2), codeB)
        XCTAssertEqual(screen.pageInput("A").value as? String, "giu nguyen")
    }

    // MARK: QA04

    /// Chuyển nhanh ô nhập A→B, gõ địa chỉ khi trang đang chuyển hướng, xoay máy khi bàn phím mở,
    /// đóng bàn phím khi phóng to. Không mất chữ, không che trường, không lưu tỉ lệ tạm.
    @MainActor
    func testQA04_KeyboardFocusSwitchRedirectRotationAndMaximizeKeepTextAndChosenRatio() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 1, in: "B")
        screen.dragDivider(toFirstFraction: 0.35)
        screen.waitForFirstPercent(34...36, "chưa đặt được 35/65")
        let chosen = screen.divider.value as? String

        // 1. Chuyển thẳng từ ô nhập A sang khung B khi bàn phím đang mở.
        screen.typeInPageInput("A", text: "a1")
        let inputB = screen.pageInput("B")
        if screen.webView("B").exists {
            inputB.tap()
            inputB.typeText("b1")
            XCTAssertTrue(screen.hasVisibleKeyboardDoneButton, "Bàn phím phải còn mở khi chuyển ô nhập")
            XCTAssertTrue(inputB.isHittable, "Ô nhập B bị che")
            XCTAssertLessThanOrEqual(inputB.frame.maxY, screen.keyboardDoneButton.frame.minY + 1)
            XCTAssertTrue(screen.badge("A").exists, "Nhãn của khung kia phải còn thấy")
            XCTAssertEqual(screen.pageInput("A").value as? String, "a1")
            XCTAssertTrue(screen.isActive("B"))
            screen.dismissWebKeyboard()
            screen.waitUntil("tỉ lệ đã chọn chưa trở lại") { screen.divider.value as? String == chosen }
            XCTAssertEqual(inputB.value as? String, "b1")
        } else {
            // Màn hình thấp (iPhone SE): khi bàn phím mở, khung kia thu gọn còn thanh công cụ, nên lối
            // chuyển thẳng sang B là ô địa chỉ B. Bàn phím vẫn mở, bố cục đổi ngay sang B.
            XCTAssertTrue(screen.address("B").isHittable, "Thanh công cụ của khung thu gọn phải chạm được")
            screen.address("B").tap()
            screen.waitUntil("chưa chuyển sang ô địa chỉ B") { screen.button("cancel.B").exists }
            XCTAssertTrue(screen.keyboard.exists, "Bàn phím phải còn mở khi chuyển ô nhập")
            XCTAssertTrue(screen.address("B").isHittable, "Ô địa chỉ B bị che")
            XCTAssertTrue(screen.badge("A").exists, "Nhãn của khung kia phải còn thấy")
            XCTAssertTrue(screen.isActive("B"))
            screen.button("cancel.B").tap()
            screen.waitUntil("chưa đóng bàn phím") { !screen.keyboard.exists }
            screen.waitUntil("tỉ lệ đã chọn chưa trở lại") { screen.divider.value as? String == chosen }
            XCTAssertEqual(screen.pageInput("A").value as? String, "a1")
        }

        // 2. Gõ địa chỉ trong lúc trang đang chuyển hướng.
        let codeA = screen.documentCode(in: "A", page: 1)
        screen.tapInPage(screen.link("Trang chuyển hướng", in: "B"), in: "B")
        XCTAssertTrue(screen.heading("Đang chuyển hướng", in: "B").waitForExistence(timeout: 10))
        screen.beginEditingAddress("B")
        screen.address("B").clearAndType("dang go do")
        XCTAssertFalse(screen.documentCodeElement(in: "B", page: 2).exists,
                       "Trang chuyển hướng xong trước khi gõ xong, kịch bản không còn hiệu lực")
        _ = screen.documentCode(in: "B", page: 2)
        XCTAssertEqual(screen.address("B").value as? String, "dang go do", "Chuyển hướng đã xóa chữ đang gõ")
        XCTAssertTrue(screen.button("cancel.B").exists)
        screen.button("cancel.B").tap()
        screen.waitUntil("Hủy chưa trả về địa chỉ thật mới nhất") {
            screen.address("B").value as? String == "local/page2"
        }

        // Đi: điều hướng đúng một lần, đúng khung B.
        screen.beginEditingAddress("B")
        screen.address("B").clearAndType("duobrowse-test://local/page1\n")
        _ = screen.documentCode(in: "B", page: 1)
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA, "Đi ở B không được chạm vào A")
        screen.button("back.B").tap()
        _ = screen.documentCode(in: "B", page: 2)
        screen.waitUntil("chưa đóng bàn phím của ô địa chỉ") { !screen.keyboard.exists }
        screen.waitUntil("tỉ lệ đã chọn chưa trở lại") { screen.divider.value as? String == chosen }

        // 3. Xoay máy khi bàn phím đang mở.
        screen.typeInPageInput("B", text: "x")
        XCUIDevice.shared.orientation = .landscapeLeft
        // So theo nhãn A/B: trên màn hình thấp, khung A có thể đang thu gọn (không có web view).
        screen.waitUntil("chưa chuyển sang trái/phải") {
            screen.badge("A").frame.maxX <= screen.badge("B").frame.minX
        }
        screen.waitUntil("ô nhập B bị che sau khi xoay") {
            screen.hasVisibleKeyboardDoneButton && inputB.isHittable
                && inputB.frame.maxY <= screen.keyboardDoneButton.frame.minY + 1
        }
        XCUIDevice.shared.orientation = .portrait
        screen.waitUntil("chưa quay về trên/dưới") {
            screen.badge("A").frame.maxY <= screen.badge("B").frame.minY
        }
        screen.dismissWebKeyboard()
        screen.waitUntil("tỉ lệ đã chọn chưa trở lại sau khi xoay") { screen.divider.value as? String == chosen }

        // 4. Đóng bàn phím khi đang phóng to không thoát phóng to.
        screen.menu("B", choose: "Phóng to")
        screen.waitUntil("B chưa phóng to") { !screen.webView("A").exists }
        screen.typeInPageInput("B", text: "y")
        XCTAssertTrue(inputB.isHittable)
        screen.dismissWebKeyboard()
        XCTAssertTrue(screen.button("restore.B").exists, "Đóng bàn phím không được thoát phóng to")
        XCTAssertFalse(screen.webView("A").exists)
        screen.button("restore.B").tap()
        screen.waitUntil("chia lại sai tỉ lệ") { screen.divider.value as? String == chosen }
        // B đang ở tài liệu trang 2 (sau chuyển hướng): chữ gõ lúc xoay và lúc phóng to phải còn đủ.
        // Không kiểm thứ tự: chạm lại vào ô, WebKit có thể đặt con trỏ ở đầu hoặc cuối chữ cũ.
        let typed = inputB.value as? String ?? ""
        XCTAssertTrue(typed.contains("x") && typed.contains("y"), "Mất chữ đã gõ: \(typed)")

        // 5. Kết thúc app khi bàn phím đang mở: bố cục tránh bàn phím không được lưu.
        screen.typeInPageInput("B", text: "z")
        let relaunched = screen.relaunchKeepingLayout()
        XCTAssertEqual(relaunched.divider.value as? String, chosen, "Tỉ lệ tạm khi có bàn phím đã bị lưu")
    }

    // MARK: QA05

    /// Tải nhanh, tải chậm, Dừng rồi Tải lại ngay, lỗi ở một khung khi khung kia đang tải.
    @MainActor
    func testQA05_ProgressStopReloadAndErrorsStayInTheirPane() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 1, in: "B")
        let codeA = screen.documentCode(in: "A", page: 1)
        let codeB = screen.documentCode(in: "B", page: 1)
        screen.waitUntil("còn đường tiến độ sau khi tải nhanh") {
            !screen.progress("A").exists && !screen.progress("B").exists
        }

        // Tải chậm ở A: nút Dừng có ngay, đường tiến độ hiện sau một nhịp ngắn.
        screen.tapInPage(screen.link("Trang tải chậm", in: "A"), in: "A")
        screen.waitUntil("nút chưa thành Dừng") { screen.button("reload.A").label == "Dừng tải, khung A" }
        screen.waitUntil("đường tiến độ chưa hiện khi tải chậm") { screen.progress("A").exists }
        XCTAssertFalse(screen.progress("B").exists, "Tiến độ của A không được hiện ở B")
        screen.button("reload.A").tap()
        screen.waitUntil(timeout: 2, "đường tiến độ chưa ẩn sau khi Dừng") { !screen.progress("A").exists }
        XCTAssertEqual(screen.button("reload.A").label, "Tải lại, khung A")
        XCTAssertFalse(screen.bannerTitle("A").exists, "Người dùng dừng tải không phải lỗi")
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA, "Dừng không được đổi trang đang xem")
        screen.waitUntil("địa chỉ chưa trở về trang thật") { screen.address("A").value as? String == "local/page1" }

        // Tải lại ngay sau khi dừng.
        screen.button("reload.A").tap()
        let codeElement = screen.documentCodeElement(in: "A", page: 1)
        screen.waitUntil("Tải lại chưa tạo tài liệu mới") { codeElement.exists && codeElement.label != codeA }
        screen.waitUntil("còn đường tiến độ cũ") { !screen.progress("A").exists }

        // Lỗi ở B trong lúc A đang tải chậm: thông báo ngắn chỉ ở B, A vẫn tải xong.
        screen.tapInPage(screen.link("Trang tải chậm", in: "A"), in: "A")
        screen.waitUntil("A chưa bắt đầu tải") { screen.button("reload.A").label == "Dừng tải, khung A" }
        screen.tapInPage(screen.link("Trang lỗi", in: "B"), in: "B")
        XCTAssertTrue(screen.bannerTitle("B").waitForExistence(timeout: 5))
        XCTAssertEqual(screen.bannerTitle("B").label, "Không kết nối được máy chủ")
        XCTAssertEqual(screen.button("banner.action.B").label, "Thử lại")
        XCTAssertFalse(screen.bannerTitle("A").exists)
        _ = screen.documentCode(in: "A", page: 3)
        XCTAssertFalse(screen.bannerTitle("A").exists, "Lỗi ở B không được lan sang A")
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB, "Trang hiện tại của B phải còn dưới thông báo")

        // Thử lại ở B (trang thử luôn lỗi): vẫn là thông báo của B.
        screen.button("banner.action.B").tap()
        screen.waitUntil("thông báo Thử lại chưa đúng") {
            screen.bannerTitle("B").exists && screen.bannerTitle("B").label == "Không kết nối được máy chủ"
        }
        screen.waitUntil("còn đường tiến độ cũ") { !screen.progress("A").exists && !screen.progress("B").exists }
        XCTAssertEqual(screen.button("reload.A").label, "Tải lại, khung A")
    }

    // MARK: QA06

    /// Giao diện tối và Reduce Motion: đổi chỗ, phóng to, chia lại vẫn đúng; khung ẩn ra khỏi thứ tự đọc.
    @MainActor
    func testQA06_DarkAppearanceAndReduceMotionKeepLayoutCorrect() {
        let screen = BrowserScreen.launch(reduceMotion: true, dark: true)
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 2, in: "B")
        attachScreenshot("QA06-toi-giam-chuyen-dong-doc")

        screen.menu("A", choose: "Đổi chỗ")
        screen.waitUntil("chưa đổi chỗ") { !screen.isAOnTop() }
        XCTAssertEqual(screen.dividerReading()?.first, "B")

        screen.menu("B", choose: "Phóng to")
        screen.waitUntil("B chưa phóng to") { !screen.webView("A").exists && !screen.divider.exists }
        XCTAssertFalse(screen.badge("A").exists, "Khung bị ẩn phải ra khỏi thứ tự đọc")
        XCTAssertFalse(screen.button("more.A").exists)
        attachScreenshot("QA06-toi-B-phong-to")
        screen.button("restore.B").tap()
        screen.waitUntil("chưa chia lại") { screen.webView("A").exists && screen.divider.exists }
        XCTAssertEqual(screen.firstPercent(), 50)
        XCTAssertTrue(screen.isActive("B"), "Dùng thanh công cụ B phải chọn khung B")
        XCTAssertFalse(screen.isActive("A"))

        XCUIDevice.shared.orientation = .landscapeLeft
        screen.waitUntil("chưa chuyển sang trái/phải") {
            screen.webView("B").frame.maxX <= screen.webView("A").frame.minX
        }
        attachScreenshot("QA06-toi-ngang")
        XCUIDevice.shared.orientation = .portrait
        screen.waitUntil("chưa quay về trên/dưới") {
            screen.webView("B").frame.maxY <= screen.webView("A").frame.minY
        }
    }

    /// Cỡ chữ trợ năng lớn: thanh công cụ vẫn một hàng, nút Hủy nằm trọn và chạm được.
    @MainActor
    func testQA06_LargeDynamicTypeKeepsToolbarUsable() {
        let screen = BrowserScreen.launch(
            extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        )
        let window = screen.app.windows.firstMatch.frame
        for pane in ["A", "B"] {
            XCTAssertTrue(screen.button("more.\(pane)").isHittable)
            XCTAssertTrue(screen.address(pane).isHittable)
            XCTAssertEqual(screen.badge(pane).frame.midY, screen.address(pane).frame.midY, accuracy: 2,
                           "Thanh công cụ khung \(pane) phải là một hàng")
        }
        screen.beginEditingAddress("B")
        let cancel = screen.button("cancel.B")
        XCTAssertTrue(cancel.isHittable)
        XCTAssertLessThanOrEqual(cancel.frame.maxX, window.maxX)
        XCTAssertGreaterThanOrEqual(cancel.frame.width, 44)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 44)
        attachScreenshot("QA06-chu-lon-sua-dia-chi")
        cancel.tap()
        screen.waitUntil("chưa thoát sửa địa chỉ") { !cancel.exists }
    }
}
