import XCTest

/// Kịch bản QA06 của bản 06.
///
/// Chạy trong bộ thường: lối vào “Quyền riêng tư” ở menu Thêm (trang thử nghiệm cục bộ, không cần mạng).
///
/// Chạy theo yêu cầu, bị bỏ qua nếu thiếu biến môi trường (truyền qua `TEST_RUNNER_<TÊN>=1`):
/// - `DUOBROWSE_SCREENSHOTS`: ảnh minh chứng QA của bản Debug với trang thử nghiệm cục bộ. Không dùng làm ảnh
///   App Store.
/// - `DUOBROWSE_RELEASE_CHECK`: app khởi chạy thường (không cờ kiểm thử), hai trang HTTPS công khai thật, cặp,
///   tab riêng tư, đóng rồi mở lại app. Cần mạng; dùng kho dữ liệu thật của simulator và tự xóa cặp đã tạo.
///   `scripts/qa06.sh release` chạy bài này với app bản Release.
/// - `DUOBROWSE_INSTALL_CHECK=fresh` hoặc `upgraded`: màn hình đầu tiên sau khi cài mới hoặc sau khi cài đè lên
///   dữ liệu mẫu của bản cũ (`scripts/qa06.sh upgrade`, simulator riêng).
final class QA06UITests: XCTestCase {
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

    private func requireEnvironment(_ name: String) throws -> String {
        guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else {
            throw XCTSkip("Chỉ chạy khi có \(name) (truyền bằng TEST_RUNNER_\(name)).")
        }
        return value
    }

    @MainActor
    private func text(containing fragment: String, in element: XCUIElement) -> XCUIElement {
        element.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch
    }

    /// Ô địa chỉ của tab ở trang bắt đầu: không có chữ, XCUITest đọc ra chữ gợi ý.
    @MainActor
    private func showsNoAddress(_ screen: BrowserScreen, _ pane: String) -> Bool {
        let value = screen.address(pane).value as? String ?? ""
        return value.isEmpty || value.hasPrefix("Tìm kiếm hoặc nhập địa chỉ")
    }

    /// Mở tab mới khi app chạy thường (không có lối tắt trang thử nghiệm): chờ danh sách đóng và ô địa chỉ trống.
    @MainActor
    private func openNewTab(_ screen: BrowserScreen, _ pane: String, private isPrivate: Bool = false) {
        screen.openTabList(pane)
        screen.selectTabGroup(pane, private: isPrivate)
        let firstPrivate = screen.button("tabs.newPrivate.\(pane)")
        if isPrivate, firstPrivate.waitForExistence(timeout: 2) {
            firstPrivate.tap()
        } else {
            screen.button("tabs.new.\(pane)").tap()
        }
        screen.waitUntil("danh sách tab chưa đóng sau khi mở tab mới") { !screen.tabList(pane).exists }
        XCTAssertTrue(showsNoAddress(screen, pane), "Tab mới phải ở trang bắt đầu")
    }

    /// Chờ xoay xong: thứ tự hai web view đúng trục mới và khung của thanh chia giống nhau ở hai lần đọc liên
    /// tiếp. Hướng của cửa sổ đổi ngay khi bắt đầu xoay, nên chỉ chờ hướng thì ảnh chụp còn đang xoay dở.
    @MainActor
    private func waitForRotation(_ screen: BrowserScreen, firstPane: String, vertical: Bool) {
        let first = screen.webView(firstPane)
        let second = screen.webView(firstPane == "A" ? "B" : "A")
        var previous: CGRect?
        screen.waitUntil("chưa xoay xong") {
            let ordered = vertical ? first.frame.maxY <= second.frame.minY : first.frame.maxX <= second.frame.minX
            let current = screen.divider.frame
            defer { previous = current }
            return screen.isVertical == vertical && ordered && current == previous
        }
    }

    // MARK: Quyền riêng tư (bộ thường)

    /// Mở “Quyền riêng tư” từ khung A (tab thường) và khung B (tab riêng tư): nội dung cục bộ, đọc được hết,
    /// không tải lại trang, không rời chế độ riêng tư và không tạo mục lịch sử nào.
    @MainActor
    func testQA06_PrivacyInfoOpensFromBothPanesWithoutTouchingPagesOrHistory() {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        let codeA = screen.documentCode(in: "A", page: 1)

        screen.menu("A", choose: "Quyền riêng tư")
        let privacy = screen.app.tables["privacy"]
        XCTAssertTrue(privacy.waitForExistence(timeout: 5), "Chưa mở màn hình Quyền riêng tư")
        XCTAssertTrue(screen.app.navigationBars["Quyền riêng tư"].exists)
        XCTAssertTrue(text(containing: "không có tài khoản, quảng cáo", in: privacy).exists)
        attachScreenshot("QA06-quyen-rieng-tu-A")
        screen.dismissSheet(doneButton: "privacy.done")
        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA, "Mở thông tin không được tải lại trang")

        screen.newTab("B", private: true)
        XCTAssertTrue(screen.privateIndicator("B").exists)
        screen.menu("B", choose: "Quyền riêng tư")
        XCTAssertTrue(privacy.waitForExistence(timeout: 5), "Tab riêng tư cũng mở được Quyền riêng tư")
        let lastParagraph = text(containing: "camera hoặc micro", in: privacy)
        for _ in 0..<8 where !lastParagraph.isHittable { privacy.swipeUp() }
        XCTAssertTrue(lastParagraph.isHittable, "Đoạn cuối phải đọc được khi cuộn")
        screen.dismissSheet(doneButton: "privacy.done")
        XCTAssertTrue(screen.privateIndicator("B").exists, "Vẫn ở tab riêng tư")

        screen.openHistory("A")
        XCTAssertTrue(screen.app.cells["history.enable.A"].exists, "Lịch sử vẫn tắt")
        XCTAssertEqual(screen.app.cells.matching(NSPredicate(format: "identifier BEGINSWITH 'history.row.'")).count, 0)
        screen.dismissSheet(doneButton: "history.done.A")
    }

    // MARK: Ảnh minh chứng (theo yêu cầu)

    /// Ảnh QA bản Debug: hai khung 35/65 (B ở trên 65%), xoay ngang, danh sách tab, cặp ghim trên trang bắt đầu,
    /// tab riêng tư, màn hình Quyền riêng tư, rồi giao diện tối với chữ lớn. Chỉ có trang thử nghiệm cục bộ và
    /// địa chỉ giả `duobrowse.test`.
    @MainActor
    func testQA06_EvidenceScreenshots() throws {
        _ = try requireEnvironment("DUOBROWSE_SCREENSHOTS")
        let screen = BrowserScreen.launch()
        screen.createPair(name: "Đọc song song", urlA: BrowserScreen.pairAddress(page: 1),
                          urlB: BrowserScreen.pairAddress(page: 2))
        screen.openPairs(from: "A")
        screen.pairAction(1, "Ghim")
        screen.closePairs()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 2, in: "B")
        let topA = screen.heading("Trang thử nghiệm 1", in: "A")
        XCTAssertTrue(topA.waitForExistence(timeout: 5))
        _ = try XCTUnwrap(screen.scrollToReadingPoint(in: "A", pastHeading: topA))
        screen.dragDivider(toFirstFraction: 0.35)
        screen.waitForFirstPercent(34...36, "chưa đặt được 35/65")
        screen.menu("A", choose: "Đổi chỗ")
        screen.waitUntil("A chưa xuống dưới") { !screen.isAOnTop() }
        attachScreenshot("QA06-01-hai-khung-B-tren-65")

        XCUIDevice.shared.orientation = .landscapeLeft
        waitForRotation(screen, firstPane: "B", vertical: false)
        attachScreenshot("QA06-02-xoay-ngang-B-trai-65")
        XCUIDevice.shared.orientation = .portrait
        waitForRotation(screen, firstPane: "B", vertical: true)

        screen.newTab("A")
        screen.openTabList("A")
        attachScreenshot("QA06-03-danh-sach-tab")
        screen.closeTabList("A")
        screen.menu("B", choose: "Chia đều")
        screen.waitForFirstPercent(50...50, "chưa chia đều")
        attachScreenshot("QA06-04-cap-ghim-tren-trang-bat-dau")

        screen.newTab("B", private: true)
        screen.open(testPage: 1, in: "B")
        attachScreenshot("QA06-05-tab-rieng-tu")
        screen.menu("B", choose: "Quyền riêng tư")
        XCTAssertTrue(screen.app.tables["privacy"].waitForExistence(timeout: 5))
        attachScreenshot("QA06-06-quyen-rieng-tu")
        screen.dismissSheet(doneButton: "privacy.done")

        screen.app.terminate()
        let large = BrowserScreen.launch(
            keepLayout: true, keepLibrary: true, dark: true,
            extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        )
        attachScreenshot("QA06-07-toi-chu-lon")
        large.openMenu("A")
        attachScreenshot("QA06-08-menu-chu-lon")
        // Chữ lớn trên màn nhỏ: menu cuộn được, nhóm cuối (Quyền riêng tư, Xóa dữ liệu) nằm dưới cùng.
        let privacyItem = large.app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Quyền riêng tư")).firstMatch
        for _ in 0..<8 where !(privacyItem.exists && privacyItem.isHittable) {
            large.app.collectionViews.firstMatch.swipeUp(velocity: .slow)
        }
        attachScreenshot("QA06-08b-cuoi-menu-chu-lon")
        privacyItem.tap()
        XCTAssertTrue(large.app.tables["privacy"].waitForExistence(timeout: 5))
        attachScreenshot("QA06-09-quyen-rieng-tu-chu-lon")
        large.dismissSheet(doneButton: "privacy.done")
        // Không cần dọn: thư viện của chế độ UI test được làm trống ở lần khởi chạy kế tiếp.
    }

    // MARK: Bản Release với trang thật (theo yêu cầu)

    /// Khởi chạy thường (không cờ kiểm thử, không debugger): hai trang HTTPS công khai ở hai khung, lưu và mở cặp,
    /// tab riêng tư, rồi đóng hẳn app và mở lại. Không đăng nhập, không gửi biểu mẫu.
    /// App Release ghi vào kho dữ liệu thật, nên bài cần một simulator mới cài (`scripts/qa06.sh release` tạo sẵn):
    /// cặp còn sót từ một lượt trượt trước sẽ bị app từ chối lưu vì trùng, đúng hành vi của app.
    @MainActor
    func testQA06_10_RealPagesPairPrivateTabAndRelaunch() throws {
        _ = try requireEnvironment("DUOBROWSE_RELEASE_CHECK")
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        let screen = BrowserScreen(app: app)
        XCTAssertTrue(screen.button("more.A").waitForExistence(timeout: 20), "App chưa hiện hai khung")
        XCTAssertEqual(screen.tabCountValue("A"), "1 tab thường", "Không khôi phục tab cũ")
        XCTAssertEqual(screen.tabCountValue("B"), "1 tab thường")

        let pageA = (typed: "example.com", host: "example.com", text: "Example Domain")
        let pageB = (typed: "https://www.iana.org/help/example-domains", host: "www.iana.org", text: "Example Domains")
        for (pane, page) in [("A", pageA), ("B", pageB)] {
            screen.beginEditingAddress(pane)
            screen.address(pane).clearAndType(page.typed + "\n")
            XCTAssertTrue(text(containing: page.text, in: screen.webView(pane)).waitForExistence(timeout: 30),
                          "Khung \(pane) chưa tải được trang HTTPS thật")
            screen.waitUntil(timeout: 30, "khung \(pane) chưa tải xong") {
                screen.button("reload.\(pane)").label.hasPrefix("Tải lại")
            }
            XCTAssertEqual(screen.address(pane).value as? String, page.host)
        }
        attachScreenshot("QA06-10-hai-trang-https")

        screen.menu("A", choose: "Lưu cặp hiện tại")
        XCTAssertTrue(screen.pairEditor.waitForExistence(timeout: 5))
        XCTAssertEqual(screen.app.textFields["pair.url.A"].value as? String, "https://example.com/")
        screen.fillPairEditor(name: "QA06 Release")
        screen.savePairEditor()

        openNewTab(screen, "A")
        openNewTab(screen, "B")
        screen.openPairs(from: "A")
        let savedRow = screen.pairRows.matching(NSPredicate(format: "label CONTAINS %@", "QA06 Release")).firstMatch
        XCTAssertTrue(savedRow.waitForExistence(timeout: 5))
        savedRow.tap()
        screen.waitUntil("danh sách cặp chưa đóng") { !screen.pairList.exists }
        for (pane, page) in [("A", pageA), ("B", pageB)] {
            XCTAssertTrue(text(containing: page.text, in: screen.webView(pane)).waitForExistence(timeout: 30),
                          "Cặp chưa mở được trang ở khung \(pane)")
        }
        XCTAssertEqual(screen.tabCountValue("A"), "2 tab thường", "Tab trống sạch được dùng lại")

        openNewTab(screen, "B", private: true)
        XCTAssertTrue(screen.privateIndicator("B").exists)
        screen.beginEditingAddress("B")
        screen.address("B").clearAndType(pageA.typed + "\n")
        XCTAssertTrue(text(containing: pageA.text, in: screen.webView("B")).waitForExistence(timeout: 30))
        attachScreenshot("QA06-10-tab-rieng-tu")
        // Đóng tab riêng tư cuối: danh sách ở lại nhóm Riêng tư trống (như QA03-06), khung về tab thường.
        screen.openTabList("B")
        screen.button("tab.close.B.1").tap()
        XCTAssertTrue(screen.button("tabs.newPrivate.B").waitForExistence(timeout: 5), "Nhóm riêng tư chưa trống")
        screen.closeTabList("B")
        XCTAssertFalse(screen.privateIndicator("B").exists, "Đóng tab riêng tư cuối phải rời chế độ riêng tư")
        XCTAssertEqual(screen.tabCountValue("B"), "2 tab thường")

        app.terminate()
        app.launch()
        XCTAssertTrue(screen.button("more.A").waitForExistence(timeout: 20))
        XCTAssertEqual(screen.tabCountValue("A"), "1 tab thường", "Mở lại không khôi phục tab")
        XCTAssertEqual(screen.tabCountValue("B"), "1 tab thường")
        XCTAssertFalse(screen.privateIndicator("B").exists, "Mở lại không còn phiên riêng tư")
        attachScreenshot("QA06-10-mo-lai")

        // Dọn: xóa cặp vừa tạo để kho thật của simulator trở lại như trước.
        screen.openPairs(from: "A")
        let row = screen.pairRows.matching(NSPredicate(format: "label CONTAINS %@", "QA06 Release")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Cặp đã lưu phải còn sau khi mở lại")
        let index = try XCTUnwrap(Int(row.identifier.replacingOccurrences(of: "pair.row.", with: "")))
        screen.pairAction(index, "Xóa…")
        let confirm = screen.app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Xóa")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        screen.waitUntil("chưa xóa cặp") { !row.exists }
        screen.closePairs()
    }

    // MARK: Cài mới và nâng cấp (theo yêu cầu)

    /// Sau khi cài mới: hai tab thường trống ở trang bắt đầu, 50/50, A ở trên. Sau khi cài đè lên dữ liệu mẫu của
    /// bản cũ (`UpgradeCheckTests`): B ở trên 65%, cặp ghim hiện trên trang bắt đầu, nhưng tab vẫn mới và trống.
    @MainActor
    func testQA06_01_FirstScreenAfterInstall() throws {
        let mode = try requireEnvironment("DUOBROWSE_INSTALL_CHECK")
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        let screen = BrowserScreen(app: app)
        XCTAssertTrue(screen.button("more.A").waitForExistence(timeout: 20), "App chưa hiện hai khung")
        for pane in ["A", "B"] {
            XCTAssertEqual(screen.tabCountValue(pane), "1 tab thường", "Khung \(pane) chỉ có một tab thường")
            XCTAssertTrue(screen.button("start.pairs.\(pane)").exists, "Khung \(pane) ở trang bắt đầu")
            XCTAssertTrue(showsNoAddress(screen, pane), "Không tự mở địa chỉ nào ở \(pane)")
            XCTAssertFalse(screen.privateIndicator(pane).exists)
        }
        switch mode {
        case "fresh":
            XCTAssertEqual(screen.divider.value as? String, "Khung trên A 50%, khung dưới B 50%")
            attachScreenshot("QA06-01-cai-moi")
        case "upgraded":
            XCTAssertEqual(screen.divider.value as? String, "Khung trên B 65%, khung dưới A 35%")
            XCTAssertTrue(text(containing: "Cặp nâng cấp ghim", in: app).exists, "Cặp ghim hiện trên trang bắt đầu")
            attachScreenshot("QA06-01-sau-nang-cap")
        default:
            XCTFail("DUOBROWSE_INSTALL_CHECK phải là fresh hoặc upgraded")
        }
    }
}
