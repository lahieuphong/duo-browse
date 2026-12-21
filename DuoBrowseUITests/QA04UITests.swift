import XCTest

/// Kịch bản QA04 của bản 04: lưu và mở lại cặp website yêu thích.
///
/// Cặp chỉ dùng địa chỉ HTTPS giả `https://duobrowse.test/thu/<trang>` (tên miền dành riêng, không có máy chủ).
/// Chỉ trong UI test bản Debug, sau khi đã qua chính sách URL thật, địa chỉ này được tải bằng trang thử cục bộ
/// tương ứng. Mọi bước chờ theo điều kiện.
///
/// Phần không kiểm tra được bằng UI test (tệp hỏng, phiên bản mới hơn, ghi thất bại, sai UUID hồ sơ, cookie
/// trong kho dữ liệu, callback cũ) nằm ở unit test `PairLibraryTests`, `WebsitePairTests`, `PaneTabsTests`
/// và `SplitBrowserControllerTests`.
final class QA04UITests: XCTestCase {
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
    private func hasText(_ element: XCUIElement, _ text: String) -> Bool {
        element.label.contains(text)
            || element.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).count > 0
    }

    @MainActor
    private func pairRow(named name: String, in screen: BrowserScreen) -> XCUIElement {
        screen.pairRows.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    /// Kéo thanh trượt tỉ lệ của trình sửa từ vị trí `from` tới `to` (0…1 theo chiều rộng).
    @MainActor
    private func dragRatio(in screen: BrowserScreen, from: CGFloat, to: CGFloat) {
        let slider = screen.app.sliders["pair.ratio"]
        slider.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5)))
    }

    @MainActor
    private func visibleMarker(in screen: BrowserScreen, pane: String) -> XCUIElement? {
        let web = screen.webView(pane).frame
        let markers = screen.webView(pane).staticTexts.matching(NSPredicate(format: "label MATCHES %@", "Mục [0-9]+"))
        return markers.allElementsBoundByIndex.first { marker in
            marker.isHittable && marker.frame.minY >= web.minY && marker.frame.maxY <= web.minY + web.height / 2
        }
    }

    private let pairCommands = ["Cặp website", "Lưu cặp hiện tại"]

    // MARK: QA04-01

    /// Tạo cặp bằng tay từ hai trang trống, chọn URL từ dấu trang đúng hồ sơ, tìm không dấu, ghim, sửa rồi hủy,
    /// mở lại app (không tự mở cặp, không khôi phục tab) và xóa.
    @MainActor
    func testQA04_01_CreateSearchPinEditCancelRelaunchAndDelete() {
        let screen = BrowserScreen.launch()
        screen.addBookmark("B", title: "Trang B giả", url: BrowserScreen.pairAddress(page: 2))

        let link = screen.button("start.pairs.A")
        XCTAssertTrue(link.waitForExistence(timeout: 5), "Trang bắt đầu có lối vào Cặp website")
        link.tap()
        XCTAssertTrue(screen.pairList.waitForExistence(timeout: 5))
        XCTAssertTrue(screen.app.staticTexts["pairs.empty"].exists, "Trạng thái trống có lời nhắc")
        let saveCurrent = screen.app.cells["pairs.saveCurrent"]
        XCTAssertTrue(hasText(saveCurrent, "Khung A đang ở trang bắt đầu"), "Nói rõ khung nào chưa đủ điều kiện")
        XCTAssertTrue(hasText(saveCurrent, "Khung B đang ở trang bắt đầu"))

        screen.app.cells["pairs.create"].tap()
        XCTAssertTrue(screen.pairEditor.waitForExistence(timeout: 5), "Vẫn tạo tay được khi chưa mở trang nào")
        screen.fillPairEditor(name: "Triển khai đơn hàng", urlA: BrowserScreen.pairAddress(page: 1))

        // Dấu trang của hồ sơ A không chứa dấu trang của B.
        screen.app.cells["pair.bookmarks.A"].tap()
        XCTAssertTrue(screen.app.tables["pairBookmarks.A"].waitForExistence(timeout: 5))
        XCTAssertFalse(screen.app.cells["pairBookmark.A.1"].exists)
        screen.app.navigationBars["Dấu trang · Hồ sơ A"].buttons.element(boundBy: 0).tap()
        screen.app.cells["pair.bookmarks.B"].tap()
        let pick = screen.app.cells["pairBookmark.B.1"]
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        pick.tap()
        let urlB = screen.app.textFields["pair.url.B"]
        screen.waitUntil("chưa điền địa chỉ B từ dấu trang") {
            (urlB.value as? String) == BrowserScreen.pairAddress(page: 2)
        }
        screen.revealPairLayout()
        attachScreenshot("QA04-01-trinh-sua")
        screen.savePairEditor()

        let row = screen.pairRow(1)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.hasPrefix("Triển khai đơn hàng"))
        XCTAssertTrue(row.label.contains("hồ sơ A duobrowse.test"))
        XCTAssertTrue(row.label.contains("A ở trên 50%, B ở dưới 50%"), "VoiceOver đọc thứ tự và phần trăm")
        attachScreenshot("QA04-01-danh-sach")

        // Tìm không dấu và tìm không khớp.
        let search = screen.app.searchFields.firstMatch
        search.tap()
        search.typeText("trien khai")
        screen.waitUntil("tìm không dấu chưa khớp") { screen.pairRows.count == 1 }
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10) + "khong co")
        screen.waitUntil("tìm không khớp vẫn còn hàng") { screen.pairRows.count == 0 }
        XCTAssertTrue(screen.app.staticTexts["pairs.empty"].label.contains("Không có cặp khớp"))
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
        screen.waitUntil("chưa bỏ tìm") { screen.pairRows.count == 1 }
        // Nút Hủy của thanh tìm theo ngôn ngữ hệ thống.
        screen.app.navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Hủy"])).firstMatch.tap()
        screen.waitUntil("thanh tìm chưa đóng") { screen.button("pairs.done").isHittable }

        // Ghim.
        screen.pairAction(1, "Ghim")
        screen.waitUntil("chưa ghim") { screen.pairRow(1).label.contains("đã ghim") }

        // Sửa rồi hủy: không đổi gì.
        screen.pairAction(1, "Sửa")
        XCTAssertTrue(screen.pairEditor.waitForExistence(timeout: 5))
        screen.fillPairEditor(name: "Tên chưa lưu")
        screen.app.cells["pair.swap"].tap()
        screen.button("pair.cancel").tap()
        screen.waitUntil("trình sửa chưa đóng") { !screen.pairEditor.exists }
        XCTAssertTrue(screen.pairRow(1).label.hasPrefix("Triển khai đơn hàng"))
        XCTAssertTrue(screen.pairRow(1).label.contains("A ở trên 50%"))
        screen.closePairs()

        // Cặp ghim hiện một lần trên trang bắt đầu, ở khung đầu tiên.
        XCTAssertTrue(screen.button("start.pair.A.1").waitForExistence(timeout: 5))
        XCTAssertFalse(screen.button("start.pair.B.1").exists, "Chỉ hiện một lần")

        // Mở lại app: cặp còn, không tự mở, không khôi phục tab, không tải trang nào.
        let relaunched = screen.relaunchKeepingLibrary()
        XCTAssertTrue(relaunched.button("shortcut.test1.A").waitForExistence(timeout: 5))
        XCTAssertTrue(relaunched.button("shortcut.test1.B").exists)
        XCTAssertFalse(relaunched.webView("A").exists, "Không tự mở trang")
        XCTAssertFalse(relaunched.webView("B").exists)
        XCTAssertEqual(relaunched.tabCountValue("A"), "1 tab thường")
        XCTAssertEqual(relaunched.tabCountValue("B"), "1 tab thường")
        XCTAssertTrue(relaunched.button("start.pair.A.1").waitForExistence(timeout: 5), "Cặp ghim còn sau khi mở lại")

        // Xóa có xác nhận; dấu trang không bị đụng tới.
        relaunched.openPairs(from: "A")
        relaunched.pairAction(1, "Xóa…")
        let alert = relaunched.app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.label.contains("Triển khai đơn hàng"))
        alert.buttons["Xóa cặp"].tap()
        relaunched.waitUntil("chưa xóa cặp") { relaunched.pairRows.count == 0 }
        relaunched.closePairs()
        XCTAssertFalse(relaunched.webView("A").exists, "Xóa cặp không mở hay đóng tab nào")
        relaunched.openBookmarks("B")
        XCTAssertEqual(relaunched.bookmarkRows("B").count, 1)
    }

    // MARK: QA04-02

    /// Lưu hai trang đang mở với B trên 65%; đổi về A trên 50%, phóng to, mở cặp: B trên ~65%, đúng địa chỉ,
    /// không tải lại; xoay ngang thành B bên trái. Biên 25/75 và 50/50 trong trình sửa không đụng màn hình chính.
    @MainActor
    func testQA04_02_SaveCurrentPagesAndRestoreOrderRatioAndAddresses() throws {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 2, in: "B")
        let codeA = screen.documentCode(in: "A", page: 1)
        let codeB = screen.documentCode(in: "B", page: 2)

        screen.menu("A", choose: "Đổi chỗ")
        screen.waitUntil("A chưa xuống dưới") { !screen.isAOnTop() }
        screen.dragDivider(toFirstFraction: 0.65)
        screen.waitForFirstPercent(63...67, "chưa đặt được B trên 65%")
        let saved = try XCTUnwrap(screen.dividerReading())
        XCTAssertEqual(saved.first, "B")

        screen.menu("A", choose: "Lưu cặp hiện tại")
        XCTAssertTrue(screen.pairEditor.waitForExistence(timeout: 5))
        XCTAssertEqual(screen.app.textFields["pair.url.A"].value as? String, BrowserScreen.pairAddress(page: 1))
        XCTAssertEqual(screen.app.textFields["pair.url.B"].value as? String, BrowserScreen.pairAddress(page: 2))
        let slider = screen.app.sliders["pair.ratio"]
        XCTAssertEqual(slider.value as? String,
                       "B ở trên \(saved.firstPercent)%, A ở dưới \(saved.secondPercent)%")
        screen.fillPairEditor(name: "Đọc song song")
        screen.revealPairLayout()
        attachScreenshot("QA04-02-luu-cap-hien-tai")
        screen.savePairEditor()

        // Về A trên 50%, phóng to A.
        screen.menu("A", choose: "Đổi chỗ")
        screen.waitUntil("A chưa lên trên") { screen.isAOnTop() }
        screen.menu("A", choose: "Chia đều")
        screen.waitForFirstPercent(50...50, "chưa chia đều")
        screen.menu("A", choose: "Phóng to")
        screen.waitUntil("A chưa phóng to") { !screen.webView("B").exists }

        screen.openPair(1, from: "A")
        screen.waitUntil("chưa thoát phóng to") { screen.webView("B").exists && screen.divider.exists }
        let opened = try XCTUnwrap(screen.dividerReading())
        XCTAssertEqual(opened.first, "B")
        XCTAssertEqual(opened.firstPercent, saved.firstPercent)
        XCTAssertFalse(screen.isAOnTop())
        XCTAssertEqual(screen.address("A").value as? String, "local/page1", "Không đảo địa chỉ giữa A và B")
        XCTAssertEqual(screen.address("B").value as? String, "local/page2")
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA, "Trang đã hiển thị đúng thì không tải lại")
        XCTAssertEqual(screen.documentCode(in: "B", page: 2), codeB)
        XCTAssertEqual(screen.tabCountValue("A"), "1 tab thường")
        attachScreenshot("QA04-02-ket-qua-65-35")

        XCUIDevice.shared.orientation = .landscapeLeft
        screen.waitUntil("chưa xoay ngang") { screen.webView("B").frame.maxX <= screen.webView("A").frame.minX }
        XCTAssertEqual(screen.divider.value as? String,
                       "Khung trái B \(saved.firstPercent)%, khung phải A \(saved.secondPercent)%")
        XCUIDevice.shared.orientation = .portrait
        screen.waitUntil("chưa xoay dọc") { screen.webView("B").frame.maxY <= screen.webView("A").frame.minY }

        // Biên trong trình sửa: 25/75, 50/50; hủy thì màn hình chính giữ nguyên.
        screen.openPairs(from: "A")
        screen.pairAction(1, "Sửa")
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        screen.app.cells["pair.equalize"].tap()
        screen.waitUntil("chưa chia đều trong trình sửa") { (slider.value as? String)?.contains("50%") == true }
        dragRatio(in: screen, from: 0.5, to: -0.3)
        screen.waitUntil("chưa tới biên 25%") { (slider.value as? String) == "B ở trên 25%, A ở dưới 75%" }
        dragRatio(in: screen, from: 0.03, to: 1.3)
        screen.waitUntil("chưa tới biên 75%") { (slider.value as? String) == "B ở trên 75%, A ở dưới 25%" }
        screen.button("pair.cancel").tap()
        screen.waitUntil("trình sửa chưa đóng") { !screen.pairEditor.exists }
        screen.closePairs()
        XCTAssertEqual(screen.dividerReading()?.firstPercent, saved.firstPercent, "Bản nháp không đổi màn hình chính")
    }

    // MARK: QA04-03

    /// A1 có chữ đang gõ và lịch sử Quay lại, B1 đã cuộn: mở cặp vào hai tab thường mới, A1/B1 còn nguyên.
    /// Tab trống có bản nháp địa chỉ không bị dùng lại.
    @MainActor
    func testQA04_03_OpeningKeepsTypedTextScrollPositionAndHistoryOfCurrentTabs() throws {
        let screen = BrowserScreen.launch()
        screen.createPair(name: "Trang hai", urlA: BrowserScreen.pairAddress(page: 2),
                          urlB: BrowserScreen.pairAddress(page: 2))

        screen.open(testPage: 2, in: "A")
        screen.follow("Sang trang tiếp theo", in: "A", toPage: 1)
        let codeA1 = screen.documentCode(in: "A", page: 1)
        let typed = "Chữ đang gõ A1"
        screen.typeInPageInput("A", text: typed)
        screen.dismissWebKeyboard()

        screen.open(testPage: 1, in: "B")
        let codeB1 = screen.documentCode(in: "B", page: 1)
        let topB1 = screen.heading("Trang thử nghiệm 1", in: "B")
        for _ in 0..<3 { screen.webView("B").swipeUp(velocity: .slow) }
        screen.waitUntil("B1 chưa cuộn") { !topB1.isHittable }
        let marker = try XCTUnwrap(visibleMarker(in: screen, pane: "B")).label

        screen.openPair(1, from: "A")
        screen.waitUntil("chưa mở tab mới ở hai khung") {
            screen.tabCountValue("A") == "2 tab thường" && screen.tabCountValue("B") == "2 tab thường"
        }
        _ = screen.documentCode(in: "A", page: 2)
        _ = screen.documentCode(in: "B", page: 2)

        screen.selectTab("A", 1)
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA1, "A1 không bị tải lại hay ghi đè")
        XCTAssertEqual(screen.pageInput("A").value as? String, typed, "Chữ đang gõ còn nguyên")
        XCTAssertTrue(screen.button("back.A").isEnabled, "Quay lại của A1 còn nguyên")

        screen.selectTab("B", 1)
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB1)
        XCTAssertTrue(screen.webView("B").staticTexts[marker].firstMatch.isHittable, "B1 giữ vị trí đọc")
        attachScreenshot("QA04-03-tab-cu-con-nguyen")

        // Tab trống có bản nháp địa chỉ: không dùng lại; cặp chọn lại đúng tab nó đã mở.
        screen.newTab("A")
        screen.beginEditingAddress("A")
        screen.address("A").typeText("nhap-do-A3")
        screen.beginEditingAddress("B")
        screen.button("cancel.B").tap()
        screen.waitUntil("B chưa thoát sửa") { !screen.button("cancel.B").exists }
        screen.openPair(1, from: "B")
        screen.waitUntil("chưa chọn lại tab của cặp") { screen.webView("A").exists }
        XCTAssertEqual(screen.tabCountValue("A"), "3 tab thường", "Không thêm tab, không dùng tab có bản nháp")
        _ = screen.documentCode(in: "A", page: 2)
        screen.selectTab("A", 3)
        screen.beginEditingAddress("A")
        XCTAssertEqual(screen.address("A").value as? String, "nhap-do-A3")
        screen.button("cancel.A").tap()
    }

    // MARK: QA04-04

    /// Cùng URL ở A/B, cặp trùng, cùng URL khác thứ tự/fragment, mở lặp 20 lần và chạm đúp.
    @MainActor
    func testQA04_04_DuplicatesAndRepeatedOpensNeverAddTabsOrReload() {
        let screen = BrowserScreen.launch()
        let page1 = BrowserScreen.pairAddress(page: 1)
        screen.createPair(name: "Cùng trang", urlA: page1, urlB: page1)

        screen.openPair(1, from: "A")
        let codeA = screen.documentCode(in: "A", page: 1)
        let codeB = screen.documentCode(in: "B", page: 1)
        XCTAssertNotEqual(codeA, codeB, "Mỗi hồ sơ tải tài liệu riêng của mình")

        // Trùng hoàn toàn: đề nghị mở hoặc cập nhật, không tạo bản sao.
        screen.openPairs(from: "A")
        screen.app.cells["pairs.create"].tap()
        XCTAssertTrue(screen.pairEditor.waitForExistence(timeout: 5))
        screen.fillPairEditor(name: "Bản sao", urlA: page1, urlB: "HTTPS://DUOBROWSE.TEST:443/thu/page1")
        screen.savePairEditor(expectClosed: false)
        let alert = screen.app.alerts["Đã có cặp giống hệt"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.buttons["Mở cặp đã có"].exists)
        XCTAssertTrue(alert.buttons["Cập nhật cặp đã có"].exists)
        attachScreenshot("QA04-04-cap-trung")
        alert.buttons["Hủy"].tap()

        // Cùng URL, khác thứ tự: cặp khác.
        screen.app.cells["pair.swap"].tap()
        screen.savePairEditor()
        screen.waitUntil("chưa lưu cặp khác thứ tự") { screen.pairRows.count == 2 }

        // Khác fragment: cặp khác.
        screen.app.cells["pairs.create"].tap()
        XCTAssertTrue(screen.pairEditor.waitForExistence(timeout: 5))
        screen.fillPairEditor(name: "Có fragment", urlA: page1 + "#muc-2", urlB: page1)
        screen.savePairEditor()
        screen.waitUntil("chưa lưu cặp khác fragment") { screen.pairRows.count == 3 }
        screen.closePairs()

        // Mở lặp 20 lần cặp đang hiển thị: không thêm tab, không tải lại.
        for _ in 0..<20 {
            screen.openPairs(from: "A")
            let row = pairRow(named: "Cùng trang", in: screen)
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
            screen.waitUntil("danh sách cặp chưa đóng") { !screen.pairList.exists }
        }
        screen.openPairs(from: "B")
        pairRow(named: "Cùng trang", in: screen).doubleTap()
        screen.waitUntil("danh sách cặp chưa đóng sau chạm đúp") { !screen.pairList.exists }
        XCTAssertEqual(screen.tabCountValue("A"), "1 tab thường")
        XCTAssertEqual(screen.tabCountValue("B"), "1 tab thường")
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA)
        XCTAssertEqual(screen.documentCode(in: "B", page: 1), codeB)
        XCTAssertEqual(screen.dividerReading()?.first, "A")
        XCTAssertEqual(screen.firstPercent(), 50)
    }

    // MARK: QA04-05

    /// Tab riêng tư đang hiển thị ở bất kỳ khung nào (kể cả khi bị ẩn vì khung kia phóng to) ẩn mọi lệnh và hàng
    /// ghim của cặp ở cả hai khung; tab riêng tư chỉ nằm nền thì không chặn. Không tự thoát riêng tư.
    @MainActor
    func testQA04_05_PrivateTabsHidePairsWithoutLeavingPrivateMode() {
        let screen = BrowserScreen.launch()
        screen.createPair(name: "Cặp bí mật", urlA: BrowserScreen.pairAddress(page: 1),
                          urlB: BrowserScreen.pairAddress(page: 2))
        screen.openPairs(from: "A")
        screen.pairAction(1, "Ghim")
        screen.waitUntil("chưa ghim") { screen.pairRow(1).label.contains("đã ghim") }
        screen.closePairs()
        XCTAssertTrue(screen.button("start.pair.A.1").waitForExistence(timeout: 5))
        XCTAssertEqual(screen.menuItems("A", among: pairCommands), Set(pairCommands))

        // A riêng tư, B thường.
        screen.newTab("A", private: true)
        XCTAssertTrue(screen.menuItems("A", among: pairCommands).isEmpty)
        XCTAssertTrue(screen.menuItems("B", among: pairCommands).isEmpty, "Ẩn ở cả khung thường")
        XCTAssertFalse(screen.button("start.pairs.B").exists)
        XCTAssertFalse(screen.button("start.pair.A.1").exists)
        XCTAssertFalse(screen.button("start.pair.B.1").exists)
        XCTAssertEqual(screen.app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Cặp bí mật")).count, 0, "Không lộ tên cặp")
        attachScreenshot("QA04-05-A-rieng-tu")

        // A riêng tư bị ẩn vì B phóng to: vẫn chặn.
        screen.menu("B", choose: "Phóng to")
        screen.waitUntil("B chưa phóng to") { !screen.button("more.A").exists }
        XCTAssertTrue(screen.menuItems("B", among: pairCommands).isEmpty)
        screen.button("restore.B").tap()
        screen.waitUntil("chưa chia lại") { screen.button("more.A").exists }

        // Cả hai riêng tư.
        screen.newTab("B", private: true)
        XCTAssertTrue(screen.menuItems("A", among: pairCommands).isEmpty)
        XCTAssertTrue(screen.menuItems("B", among: pairCommands).isEmpty)

        // B về tab thường, A vẫn riêng tư: vẫn chặn; A không bị tự đưa về tab thường.
        screen.openTabList("B")
        screen.selectTabGroup("B", private: false)
        screen.tabRow("B", 1).tap()
        screen.waitUntil("B chưa về tab thường") { !screen.tabList("B").exists && !screen.privateIndicator("B").exists }
        XCTAssertTrue(screen.menuItems("B", among: pairCommands).isEmpty)
        XCTAssertTrue(screen.privateIndicator("A").exists, "Không tự thoát riêng tư")

        // Tab riêng tư chỉ còn ở nền: lệnh cặp hiện lại.
        screen.openTabList("A")
        screen.selectTabGroup("A", private: false)
        screen.tabRow("A", 1).tap()
        screen.waitUntil("A chưa về tab thường") { !screen.tabList("A").exists && !screen.privateIndicator("A").exists }
        XCTAssertEqual(screen.menuItems("A", among: pairCommands), Set(pairCommands))
        XCTAssertTrue(screen.button("start.pair.A.1").waitForExistence(timeout: 5))

        // Callback cũ: mở cặp có B tải chậm rồi xóa dữ liệu B ngay; lượt tải cũ không quay lại khung B.
        screen.createPair(name: "Có trang chậm", urlA: BrowserScreen.pairAddress(page: 1),
                          urlB: "https://duobrowse.test/thu/slow")
        screen.openPairs(from: "A")
        pairRow(named: "Có trang chậm", in: screen).tap()
        screen.waitUntil("danh sách cặp chưa đóng") { !screen.pairList.exists }
        screen.waitUntil("B chưa bắt đầu tải chậm") { screen.button("reload.B").label.hasPrefix("Dừng") }
        screen.menu("B", choose: "Xóa dữ liệu khung B")
        let clearAlert = screen.app.alerts.firstMatch
        XCTAssertTrue(clearAlert.waitForExistence(timeout: 5))
        clearAlert.buttons["Xóa dữ liệu khung B"].tap()
        XCTAssertTrue(screen.bannerTitle("B").waitForExistence(timeout: 15))
        XCTAssertEqual(screen.bannerTitle("B").label, "Đã xóa dữ liệu khung B")
        // Kiểm tra phủ định: phải để quá hạn trả về của trang chậm (3 giây) thì mới biết lượt tải cũ không
        // quay lại khung B. Đây là khoảng chờ có chủ đích cho phép kiểm tra, không để làm test qua.
        let deadline = Date().addingTimeInterval(4)
        screen.waitUntil(timeout: 6, "chờ quá hạn trả về của trang chậm") { Date() > deadline }
        XCTAssertEqual(screen.bannerTitle("B").label, "Đã xóa dữ liệu khung B")
        XCTAssertFalse(screen.webView("B").exists)
        XCTAssertEqual(screen.tabCountValue("B"), "1 tab thường")
        _ = screen.documentCode(in: "A", page: 1)
    }

    // MARK: QA04-06

    /// URL bị từ chối, trang đang tải, trang lỗi, redirect; lỗi mạng sau khi mở chỉ ảnh hưởng bên lỗi và
    /// Thử lại không tải lại bên đã mở thành công.
    @MainActor
    func testQA04_06_RejectedLoadingFailedRedirectAndNetworkErrorAfterOpening() {
        let screen = BrowserScreen.launch()

        // Địa chỉ bị từ chối: báo lỗi trong trình sửa, không lưu, không đổi thành tìm kiếm.
        screen.openPairs(from: "A")
        screen.app.cells["pairs.create"].tap()
        XCTAssertTrue(screen.pairEditor.waitForExistence(timeout: 5))
        screen.fillPairEditor(name: "Sai", urlA: "http://duobrowse.test/thu/page1", urlB: "duobrowse-test://local/page2")
        screen.savePairEditor(expectClosed: false)
        let errorA = screen.app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Hồ sơ A:")).firstMatch
        XCTAssertTrue(errorA.waitForExistence(timeout: 5))
        XCTAssertTrue(screen.app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Hồ sơ B:")).firstMatch.exists)
        attachScreenshot("QA04-06-tu-choi")
        screen.button("pair.cancel").tap()
        screen.waitUntil("trình sửa chưa đóng") { !screen.pairEditor.exists }
        XCTAssertEqual(screen.pairRows.count, 0)
        screen.closePairs()

        // Đang tải: không lưu cặp hiện tại, nói rõ khung nào.
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 1, in: "B")
        screen.tapInPage(screen.link("Trang tải chậm", in: "B"), in: "B")
        screen.waitUntil("B chưa bắt đầu tải chậm") { screen.button("reload.B").label.hasPrefix("Dừng") }
        screen.openMenu("A")
        let saveItem = screen.app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Lưu cặp hiện tại")).firstMatch
        XCTAssertTrue(saveItem.waitForExistence(timeout: 5))
        XCTAssertFalse(saveItem.isEnabled)
        XCTAssertTrue(hasText(saveItem, "Khung B đang tải trang"))
        screen.closeMenu("A")

        // Trang lỗi: không lấy địa chỉ cũ.
        screen.waitUntil(timeout: 10, "B chưa tải xong trang chậm") { screen.button("reload.B").label.hasPrefix("Tải lại") }
        screen.tapInPage(screen.link("Trang lỗi", in: "B"), in: "B")
        XCTAssertTrue(screen.bannerTitle("B").waitForExistence(timeout: 10))
        screen.openMenu("A")
        XCTAssertTrue(saveItem.waitForExistence(timeout: 5))
        XCTAssertFalse(saveItem.isEnabled, "Không lưu địa chỉ cũ sau khi tải lỗi")
        XCTAssertTrue(hasText(saveItem, "Khung B chưa có trang tải thành công"))
        screen.closeMenu("A")

        // Redirect: lấy địa chỉ cuối sau khi chuyển hướng.
        screen.button("banner.close.B").tap()
        screen.newTab("B")
        screen.open(testPage: 1, in: "B")
        screen.tapInPage(screen.link("Trang chuyển hướng", in: "B"), in: "B")
        _ = screen.documentCode(in: "B", page: 2, timeout: 20)
        screen.menu("A", choose: "Lưu cặp hiện tại")
        XCTAssertTrue(screen.pairEditor.waitForExistence(timeout: 5))
        XCTAssertEqual(screen.app.textFields["pair.url.B"].value as? String, BrowserScreen.pairAddress(page: 2))
        screen.button("pair.cancel").tap()
        screen.waitUntil("trình sửa chưa đóng") { !screen.pairEditor.exists }

        // Lỗi mạng sau khi mở: chỉ bên lỗi báo lỗi, Thử lại chỉ ở bên đó.
        screen.createPair(name: "Một bên lỗi", urlA: BrowserScreen.pairAddress(page: 1),
                          urlB: "https://duobrowse.test/thu/fail")
        let codeA = screen.documentCode(in: "A", page: 1)
        screen.openPair(1, from: "A")
        XCTAssertTrue(screen.bannerTitle("B").waitForExistence(timeout: 10))
        XCTAssertTrue(screen.button("banner.action.B").exists, "Có Thử lại ở bên lỗi")
        XCTAssertFalse(screen.bannerTitle("A").exists)
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA, "A đang hiển thị đúng trang: giữ nguyên")
        attachScreenshot("QA04-06-mot-ben-loi")
        screen.button("banner.action.B").tap()
        XCTAssertTrue(screen.bannerTitle("B").waitForExistence(timeout: 10))
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA, "Thử lại ở B không tải lại A")
        XCTAssertFalse(screen.bannerTitle("A").exists)
    }

    // MARK: QA04-07

    /// Xóa dữ liệu A giữ cặp, dấu trang và trang của B; xóa cặp không đóng tab.
    @MainActor
    func testQA04_07_ClearingDataKeepsPairsAndDeletingAPairKeepsTabs() {
        let screen = BrowserScreen.launch()
        screen.addBookmark("A", title: "Dấu trang A", url: "https://duobrowse.test/dau-trang")
        screen.createPair(name: "Giữ lại", urlA: BrowserScreen.pairAddress(page: 1),
                          urlB: BrowserScreen.pairAddress(page: 2))
        screen.openPair(1, from: "A")
        _ = screen.documentCode(in: "A", page: 1)
        let codeB = screen.documentCode(in: "B", page: 2)

        screen.menu("A", choose: "Xóa dữ liệu khung A")
        let alert = screen.app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "cặp website đã lưu"))
            .firstMatch.exists, "Xác nhận nói rõ cặp được giữ")
        alert.buttons["Xóa dữ liệu khung A"].tap()
        XCTAssertTrue(screen.bannerTitle("A").waitForExistence(timeout: 15))
        XCTAssertEqual(screen.documentCode(in: "B", page: 2), codeB, "Khung B không bị đụng tới")

        screen.openPairs(from: "B")
        XCTAssertEqual(screen.pairRows.count, 1, "Cặp còn sau khi xóa dữ liệu A")
        screen.closePairs()
        screen.openBookmarks("A")
        XCTAssertEqual(screen.bookmarkRows("A").count, 1, "Dấu trang còn sau khi xóa dữ liệu A")
        screen.dismissSheet(doneButton: "bookmarks.done.A")

        // Mở lại cặp rồi xóa cặp: tab vẫn mở, trang không tải lại.
        screen.openPair(1, from: "B")
        let codeA = screen.documentCode(in: "A", page: 1)
        screen.openPairs(from: "A")
        screen.pairAction(1, "Xóa…")
        let confirm = screen.app.alerts.firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.buttons["Xóa cặp"].tap()
        screen.waitUntil("chưa xóa cặp") { screen.pairRows.count == 0 }
        screen.closePairs()
        XCTAssertEqual(screen.tabCountValue("A"), "1 tab thường")
        XCTAssertEqual(screen.tabCountValue("B"), "1 tab thường")
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA)
        XCTAssertEqual(screen.documentCode(in: "B", page: 2), codeB)
    }

    // MARK: QA04-08

    /// Giao diện tối, Reduce Motion và cỡ chữ trợ năng lớn: menu hai hồ sơ có lệnh cặp, danh sách và trình sửa
    /// dùng được, VoiceOver đọc tên, thứ tự và phần trăm.
    @MainActor
    func testQA04_08_DarkLargeTextReduceMotionMenusAndVoiceOverLabels() {
        let screen = BrowserScreen.launch(
            reduceMotion: true, dark: true,
            extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        )
        XCTAssertEqual(screen.menuItems("A", among: pairCommands), Set(pairCommands))
        XCTAssertEqual(screen.menuItems("B", among: pairCommands), Set(pairCommands))

        screen.openPairs(from: "B")
        screen.app.cells["pairs.create"].tap()
        XCTAssertTrue(screen.pairEditor.waitForExistence(timeout: 5))
        screen.fillPairEditor(name: "Chữ lớn", urlA: BrowserScreen.pairAddress(page: 1),
                              urlB: BrowserScreen.pairAddress(page: 2))
        let swap = screen.app.cells["pair.swap"]
        if !swap.isHittable { screen.pairEditor.swipeUp() }
        swap.tap()
        XCTAssertEqual(screen.app.sliders["pair.ratio"].value as? String, "B ở trên 50%, A ở dưới 50%")
        attachScreenshot("QA04-08-trinh-sua-toi-chu-lon")
        XCTAssertTrue(screen.button("pair.save").isHittable)
        screen.savePairEditor()
        let row = screen.pairRow(1)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Chữ lớn"))
        XCTAssertTrue(row.label.contains("khi cầm dọc B ở trên 50%, A ở dưới 50%"))
        attachScreenshot("QA04-08-danh-sach-toi-chu-lon")
        screen.closePairs()

        screen.openPair(1, from: "A")
        screen.waitUntil("chưa đổi thứ tự theo cặp") { !screen.isAOnTop() }
        XCTAssertEqual(screen.dividerReading()?.first, "B")
        _ = screen.documentCode(in: "A", page: 1)
        _ = screen.documentCode(in: "B", page: 2)
    }
}
