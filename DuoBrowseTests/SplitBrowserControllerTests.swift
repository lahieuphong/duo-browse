import UIKit
import WebKit
import XCTest
@testable import DuoBrowse

/// Kiểm tra màn hình hai khung trong app host, không cần UI test: trợ năng của thanh chia,
/// nhóm menu, tên lệnh xóa sau khi đổi chỗ, khung đang dùng, đổi tab, lớp che riêng tư và việc
/// dữ liệu riêng tư không ra đĩa. Mỗi test dùng hồ sơ, cài đặt và thư mục thư viện mới, dọn sạch
/// khi kết thúc. Chỉ tải trang cục bộ khi cần.
@MainActor
final class SplitBrowserControllerTests: XCTestCase {
    private var window: UIWindow?

    private var libraryDirectory: URL?

    private func makeController(servesTestPages: Bool = false) throws -> (SplitBrowserViewController, UserDefaults) {
        let name = "DuoBrowseTests.controller.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let profiles = SettingsStore(defaults: defaults).profileIDs()
        let library = FileManager.default.temporaryDirectory
            .appending(path: "DuoBrowseTests-controller-\(UUID().uuidString)", directoryHint: .isDirectory)
        libraryDirectory = library
        addTeardownBlock { @MainActor in
            try? FileManager.default.removeItem(at: library)
            self.window?.isHidden = true
            self.window?.rootViewController = nil
            self.window = nil
            for id in SessionID.allCases {
                _ = await WebsiteDataCleaner.clear(profileID: profiles[id], attempts: 2)
            }
            UserDefaults.standard.removePersistentDomain(forName: name)
        }

        var environment = AppEnvironment(defaults: defaults, isUITesting: servesTestPages, isHostedUnitTest: true)
        environment.libraryDirectory = library
        let controller = SplitBrowserViewController(environment: environment)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 440, height: 956)
        window.rootViewController = controller
        window.isHidden = false
        controller.view.layoutIfNeeded()
        self.window = window
        return (controller, defaults)
    }

    private func pane(_ id: SessionID, in controller: SplitBrowserViewController) throws -> PaneView {
        try XCTUnwrap(controller.view.descendants(of: PaneView.self).first { $0.paneID == id })
    }

    private func badgeValue(_ id: SessionID, in controller: SplitBrowserViewController) -> String? {
        controller.view.descendants(of: UILabel.self)
            .first { $0.accessibilityIdentifier == "badge.\(id.rawValue)" }?
            .accessibilityValue
    }

    private func perform(_ name: String, on divider: DividerView) throws {
        let action = try XCTUnwrap(divider.accessibilityCustomActions?.first { $0.name == name })
        XCTAssertEqual(action.actionHandler?(action), true)
    }

    func testVoiceOverStepsFivePercentAndSwapKeepsNamesAndRatio() throws {
        let (controller, defaults) = try makeController()
        let divider = try XCTUnwrap(controller.view.descendants(of: DividerView.self).first)
        XCTAssertEqual(divider.accessibilityValue, "Khung trên A 50%, khung dưới B 50%")
        XCTAssertTrue(divider.accessibilityTraits.contains(.adjustable))

        divider.accessibilityIncrement()
        XCTAssertEqual(divider.accessibilityValue, "Khung trên A 55%, khung dưới B 45%")
        divider.accessibilityDecrement()
        divider.accessibilityDecrement()
        XCTAssertEqual(divider.accessibilityValue, "Khung trên A 45%, khung dưới B 55%")
        XCTAssertEqual(SettingsStore(defaults: defaults).loadLayout().firstFraction, 0.45, accuracy: 0.005)

        // Quy ước 01: mỗi phiên mang phần diện tích của mình sang vị trí mới.
        try perform("Đổi chỗ hai khung", on: divider)
        XCTAssertEqual(divider.accessibilityValue, "Khung trên B 55%, khung dưới A 45%")
        XCTAssertEqual(SettingsStore(defaults: defaults).loadLayout().first, .b)

        try perform("Chia đều", on: divider)
        XCTAssertEqual(divider.accessibilityValue, "Khung trên B 50%, khung dưới A 50%")

        // Không vượt giới hạn 25–75%.
        for _ in 0..<12 { divider.accessibilityIncrement() }
        XCTAssertEqual(divider.accessibilityValue, "Khung trên B 75%, khung dưới A 25%")
    }

    private func menuTitles(_ id: SessionID, in controller: SplitBrowserViewController) throws -> [[String]] {
        let groups = controller.paneViewMenuElements(try pane(id, in: controller)).compactMap { $0 as? UIMenu }
        XCTAssertTrue(groups.allSatisfy { $0.options.contains(.displayInline) })
        let clear = try XCTUnwrap(groups.last?.children.last as? UIAction)
        XCTAssertTrue(clear.attributes.contains(.destructive), "Lệnh xóa là thao tác phá hủy, nằm cuối menu")
        return groups.map { $0.children.compactMap { ($0 as? UIAction)?.title } }
    }

    func testMenuIsGroupedAndClearDataNamesTheRightProfileAfterSwap() throws {
        let (controller, _) = try makeController()
        let divider = try XCTUnwrap(controller.view.descendants(of: DividerView.self).first)
        try perform("Đổi chỗ hai khung", on: divider)

        for id in SessionID.allCases {
            // 03 thêm nhóm thư viện (dấu trang, lịch sử) cho tab thường, 04 thêm cặp website vào cùng nhóm,
            // 06 thêm “Quyền riêng tư” vào nhóm cuối: vẫn năm nhóm, lệnh xóa vẫn ở cuối cùng.
            let titles = try menuTitles(id, in: controller)
            XCTAssertEqual(titles.count, 5, "Điều hướng, thư viện, bố cục, chia sẻ, xóa dữ liệu")
            XCTAssertEqual(titles[0], ["Tiến"])
            XCTAssertEqual(titles[1], ["Thêm dấu trang", "Dấu trang", "Lịch sử", "Cặp website", "Lưu cặp hiện tại"])
            XCTAssertEqual(titles[2], ["Phóng to", "Đổi chỗ", "Chia đều"])
            XCTAssertEqual(titles[3], ["Chia sẻ", "Mở liên kết bên ngoài"])
            XCTAssertEqual(titles[4], ["Quyền riêng tư", "Xóa dữ liệu khung \(id.label)"],
                           "Lệnh xóa ở cuối, đúng hồ sơ sau đổi chỗ")
        }

        // Tab riêng tư: không tạo/sửa dấu trang, không hiện thư viện của hồ sơ thường.
        let tabsA = try XCTUnwrap(controller.paneTabs(for: .a))
        tabsA.newTab(in: .private)
        let privateTitles = try menuTitles(.a, in: controller)
        XCTAssertEqual(privateTitles.count, 4)
        XCTAssertFalse(privateTitles.joined().contains { $0.contains("dấu trang") || $0 == "Lịch sử" })
        XCTAssertFalse(privateTitles.joined().contains { $0.contains("cặp") || $0.contains("Cặp") })
        XCTAssertEqual(privateTitles.last, ["Quyền riêng tư", "Xóa dữ liệu khung A"],
                       "Thông tin quyền riêng tư có ở cả tab riêng tư, lệnh xóa vẫn ở cuối")
        let titlesB = try menuTitles(.b, in: controller)
        XCTAssertEqual(titlesB.count, 5, "Khung B vẫn là tab thường")
        // Một khung đang riêng tư: lệnh cặp ẩn ở cả hai khung.
        XCTAssertEqual(titlesB[1], ["Thêm dấu trang", "Dấu trang", "Lịch sử"])
    }

    func testOnlyUserInteractionChangesTheActivePane() throws {
        let (controller, _) = try makeController()
        XCTAssertEqual(badgeValue(.a, in: controller), "đang chọn")
        XCTAssertNil(badgeValue(.b, in: controller))

        let paneB = try pane(.b, in: controller)
        controller.paneViewDidReceiveInteraction(paneB)
        XCTAssertEqual(badgeValue(.b, in: controller), "đang chọn")
        XCTAssertNil(badgeValue(.a, in: controller))

        // Trạng thái tải thay đổi ở khung A (tải nền, chuyển hướng) không lấy trạng thái đang dùng.
        let paneA = try pane(.a, in: controller)
        let tabsA = try XCTUnwrap(controller.paneTabs(for: .a))
        controller.paneTabs(tabsA, currentTabDidChangeState: paneA.session)
        XCTAssertEqual(badgeValue(.b, in: controller), "đang chọn")

        // Mở hay đổi tab ở khung A bằng mã (không phải chạm) cũng không lấy trạng thái đang dùng.
        tabsA.newTab(in: .normal)
        XCTAssertEqual(badgeValue(.b, in: controller), "đang chọn")
    }

    func testSwitchingTabsHostsOnlyTheCurrentWebViewAndKeepsThePaneAndRatio() throws {
        let (controller, _) = try makeController()
        let divider = try XCTUnwrap(controller.view.descendants(of: DividerView.self).first)
        divider.accessibilityDecrement()
        divider.accessibilityDecrement()
        divider.accessibilityDecrement()
        let ratio = divider.accessibilityValue
        let paneA = try pane(.a, in: controller)
        let frameA = paneA.frame
        let tabsA = try XCTUnwrap(controller.paneTabs(for: .a))
        let first = tabsA.current
        let firstWebView = try XCTUnwrap(first.webView)

        let second = tabsA.newTab(in: .normal)
        XCTAssertTrue(paneA.session === second)
        XCTAssertNil(firstWebView.superview, "Web view của tab nền ra khỏi cây giao diện")
        XCTAssertTrue(second.webView?.isDescendant(of: paneA) == true)
        let hosted = controller.view.descendants(of: WKWebView.self)
        XCTAssertEqual(hosted.filter { $0.accessibilityIdentifier == "webView.A" }.count, 1)
        XCTAssertEqual(hosted.filter { $0.accessibilityIdentifier == "webView.B" }.count, 1)
        XCTAssertEqual(paneA.frame, frameA, "Đổi tab không đổi bố cục")
        XCTAssertEqual(divider.accessibilityValue, ratio)

        let tabsButton = try XCTUnwrap(paneA.header.tabsButton)
        XCTAssertEqual(tabsButton.accessibilityIdentifier, "tabs.A")
        XCTAssertEqual(tabsButton.accessibilityValue, "2 tab thường")

        tabsA.select(first.tabID)
        XCTAssertTrue(firstWebView.isDescendant(of: paneA))
        XCTAssertNil(second.webView?.superview)

        tabsA.newTab(in: .private)
        XCTAssertEqual(tabsButton.accessibilityValue, "1 tab riêng tư")
        let indicator = try XCTUnwrap(paneA.descendants(of: UIImageView.self).first {
            $0.accessibilityIdentifier == "private.A"
        })
        XCTAssertFalse(indicator.isHidden)
        XCTAssertEqual(indicator.accessibilityLabel, "Tab riêng tư, khung A")
    }

    func testPrivacyCoverIsShownOnlyWhileAPrivateTabExistsAndRemovedOnReturn() throws {
        let (controller, _) = try makeController()
        let window = try XCTUnwrap(controller.view.window)
        let center = NotificationCenter.default
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        XCTAssertTrue(window.descendants(of: PrivacyCoverView.self).isEmpty, "Không có tab riêng tư: không che")
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)

        try XCTUnwrap(controller.paneTabs(for: .b)).newTab(in: .private)
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        let cover = try XCTUnwrap(window.descendants(of: PrivacyCoverView.self).first)
        XCTAssertTrue(window.subviews.last === cover, "Lớp che nằm trên cùng, kể cả trên các màn hình đang mở")
        XCTAssertEqual(cover.frame, window.bounds)
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        XCTAssertTrue(window.descendants(of: PrivacyCoverView.self).isEmpty)
    }

    /// QA03-06: chuỗi đánh dấu giả chỉ xuất hiện trong tab riêng tư không được ra tệp thư viện,
    /// UserDefaults thử nghiệm hay UserDefaults chuẩn. Một chuỗi đối chứng ở tab thường chứng minh
    /// việc quét tìm được dữ liệu khi nó thật sự được ghi.
    func testPrivateMarkerNeverReachesDiskOrDefaults() async throws {
        let (controller, defaults) = try makeController(servesTestPages: true)
        let marker = "DUOPRIVATEMARKER\(Int.random(in: 100_000...999_999))"
        let control = "DUOCONTROLMARKER\(Int.random(in: 100_000...999_999))"
        let tabsA = try XCTUnwrap(controller.paneTabs(for: .a))
        let tabsB = try XCTUnwrap(controller.paneTabs(for: .b))
        await tabsA.library.load()
        await tabsB.library.load()
        tabsA.library.setHistoryRecording(true)
        tabsB.library.setHistoryRecording(true)

        let privateTab = tabsA.newTab(in: .private)
        privateTab.addressDraft = "nhap \(marker)"
        let markedPage = try XCTUnwrap(URL(string: TestPages.first.absoluteString + "?m=\(marker)"))
        privateTab.open(markedPage)
        let deadline = Date().addingTimeInterval(10)
        while privateTab.state.url != markedPage || privateTab.state.isLoading, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(privateTab.state.url, markedPage)
        privateTab.simulateCompletedNavigation(CompletedNavigation(
            url: URL(string: "https://duobrowse.test/bai?id=\(marker)"), title: "Tiêu đề \(marker)", statusCode: 200,
            isFormSubmission: false, historyToken: tabsA.library.historyToken
        ))
        XCTAssertTrue(try menuTitles(.a, in: controller).joined().allSatisfy { !$0.contains("dấu trang") })

        tabsB.current.simulateCompletedNavigation(CompletedNavigation(
            url: URL(string: "https://duobrowse.test/bai?id=\(control)"), title: "Đối chứng", statusCode: 200,
            isFormSubmission: false, historyToken: tabsB.library.historyToken
        ))
        await tabsA.library.flush()
        await tabsB.library.flush()

        let directory = try XCTUnwrap(libraryDirectory)
        var stored = ""
        let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL } ?? []
        for file in files where (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            stored += String(decoding: try Data(contentsOf: file), as: UTF8.self)
            XCTAssertTrue(["bookmarks.json", "history.json"].contains(file.lastPathComponent),
                          "Không có tệp danh sách tab hay dữ liệu khôi phục: \(file.lastPathComponent)")
        }
        XCTAssertTrue(stored.contains(control), "Đối chứng: dữ liệu tab thường được ghi và quét thấy")
        XCTAssertFalse(stored.contains(marker), "Dữ liệu tab riêng tư không ra tệp")
        XCTAssertFalse(String(describing: defaults.dictionaryRepresentation()).contains(marker))
        XCTAssertFalse(String(describing: UserDefaults.standard.dictionaryRepresentation()).contains(marker))
        XCTAssertNil(controller.restorationIdentifier, "Không dùng khôi phục trạng thái UIKit cho tab")
    }

    func testClearingDataFromTheControllerReportsTheResultInPaneAOnly() async throws {
        let (controller, _) = try makeController()
        let tabsA = try XCTUnwrap(controller.paneTabs(for: .a))
        let tabsB = try XCTUnwrap(controller.paneTabs(for: .b))
        await tabsA.library.load()
        tabsA.newTab(in: .normal)
        tabsA.newTab(in: .private)
        let sessionB = tabsB.current
        sessionB.addressDraft = "nhap-B"

        await controller.clearData(for: .a)
        XCTAssertEqual(tabsA.count(in: .normal), 1)
        XCTAssertEqual(tabsA.count(in: .private), 0)
        XCTAssertEqual(tabsA.current.state.issue, .dataCleared(pane: .a))
        let paneA = try pane(.a, in: controller)
        XCTAssertTrue(paneA.session === tabsA.current)
        XCTAssertFalse(paneA.isLocked)
        XCTAssertTrue(tabsB.current === sessionB)
        XCTAssertEqual(sessionB.addressDraft, "nhap-B")
        XCTAssertNil(sessionB.state.issue)
    }

    // MARK: Cặp website (04)

    private func waitUntil(
        timeout: TimeInterval = 10, _ message: String, file: StaticString = #filePath, line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("Hết thời gian chờ: \(message)", file: file, line: line)
                return
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Lưu một cặp với địa chỉ HTTPS giả, ứng với trang thử cục bộ khi mở.
    private func savePair(
        in controller: SplitBrowserViewController, name: String = "Cặp thử", a: URL = TestPages.first,
        b: URL = TestPages.second, first: SessionID = .b, fraction: Double = 0.65
    ) async throws -> WebsitePair {
        let library = controller.pairLibrary
        await library.load()
        let draft = PairDraft(
            name: name, urlA: try XCTUnwrap(TestPages.pairAddress(forPage: a)),
            urlB: try XCTUnwrap(TestPages.pairAddress(forPage: b)), first: first, firstFraction: fraction
        )
        return try await library.save(draft, editing: nil).get()
    }

    private func documentCode(_ session: BrowserSession) async throws -> String? {
        try await XCTUnwrap(session.webView).evaluateJavaScript("document.getElementById('code').textContent") as? String
    }

    func testOpeningAPairLoadsBothSidesAppliesItsLayoutOnceAndOpeningAgainOnlyRestoresTheLayout() async throws {
        let (controller, defaults) = try makeController(servesTestPages: true)
        let pair = try await savePair(in: controller)
        let tabsA = try XCTUnwrap(controller.paneTabs(for: .a))
        let tabsB = try XCTUnwrap(controller.paneTabs(for: .b))
        let divider = try XCTUnwrap(controller.view.descendants(of: DividerView.self).first)

        controller.openPair(pair.id)
        XCTAssertEqual(controller.currentLayout, LayoutSettings(first: .b, firstFraction: 0.65))
        XCTAssertEqual(SettingsStore(defaults: defaults).loadLayout(), LayoutSettings(first: .b, firstFraction: 0.65))
        XCTAssertEqual(divider.accessibilityValue, "Khung trên B 65%, khung dưới A 35%")
        await waitUntil("hai bên tải xong") {
            tabsA.current.confirmedURL == TestPages.first && tabsB.current.confirmedURL == TestPages.second
        }
        XCTAssertEqual(tabsA.count(in: .normal), 1, "Tab trống sạch được dùng lại")
        XCTAssertEqual(tabsB.count(in: .normal), 1)
        let codeA = try await documentCode(tabsA.current)
        let codeB = try await documentCode(tabsB.current)

        // Người dùng đổi bố cục, rồi mở lại đúng cặp: chỉ khôi phục bố cục, không tải lại, không thêm tab.
        try perform("Đổi chỗ hai khung", on: divider)
        try perform("Chia đều", on: divider)
        XCTAssertEqual(controller.currentLayout, LayoutSettings(first: .a, firstFraction: 0.5))
        controller.openPair(pair.id)
        XCTAssertEqual(controller.currentLayout, LayoutSettings(first: .b, firstFraction: 0.65))
        XCTAssertEqual(tabsA.count(in: .normal), 1)
        XCTAssertEqual(tabsB.count(in: .normal), 1)
        XCTAssertFalse(tabsA.current.state.isLoading)
        let codeAAfter = try await documentCode(tabsA.current)
        let codeBAfter = try await documentCode(tabsB.current)
        XCTAssertEqual(codeAAfter, codeA)
        XCTAssertEqual(codeBAfter, codeB)
        XCTAssertEqual(controller.pairLibrary.pair(id: pair.id)?.modifiedAt, pair.modifiedAt, "Mở cặp không đổi thứ tự")
    }

    func testOpeningExitsMaximizeAndKeepsATabWithADraftOpen() async throws {
        let (controller, _) = try makeController(servesTestPages: true)
        let pair = try await savePair(in: controller, first: .a, fraction: 0.3)
        let tabsA = try XCTUnwrap(controller.paneTabs(for: .a))
        let drafted = tabsA.current
        drafted.addressDraft = "dang go do"
        controller.toggleMaximizeForTesting(.a)
        XCTAssertEqual(controller.currentArrangement.maximized, .a)

        controller.openPair(pair.id)
        XCTAssertEqual(controller.currentLayout, LayoutSettings(first: .a, firstFraction: 0.3))
        XCTAssertNil(controller.currentArrangement.maximized, "Đã thoát phóng to")
        XCTAssertEqual(tabsA.count(in: .normal), 2, "Mở tab mới, không ghi đè tab đang gõ dở")
        XCTAssertTrue(tabsA.session(for: drafted.tabID) === drafted)
        XCTAssertEqual(drafted.addressDraft, "dang go do")
        XCTAssertFalse(tabsA.current === drafted)
    }

    func testAPrivateTabInEitherPaneHidesPairsAndBlocksOpeningWithoutChangingAnything() async throws {
        let (controller, defaults) = try makeController(servesTestPages: true)
        let pair = try await savePair(in: controller)
        _ = await controller.pairLibrary.setPinned(true, id: pair.id)
        let tabsA = try XCTUnwrap(controller.paneTabs(for: .a))
        let tabsB = try XCTUnwrap(controller.paneTabs(for: .b))
        func visiblePinned(_ pane: String) -> [UIButton] {
            controller.view.descendants(of: UIButton.self)
                .filter { $0.accessibilityIdentifier == "start.pair.\(pane).1" && !$0.isHidden }
        }
        controller.view.layoutIfNeeded()
        XCTAssertEqual(visiblePinned("A").count, 1, "Cặp ghim hiện ở khung đầu đang thấy trang bắt đầu")
        XCTAssertTrue(visiblePinned("B").isEmpty, "Chỉ hiện một lần")

        let privateTab = tabsA.newTab(in: .private)
        XCTAssertNotNil(controller.pairContextProblem())
        XCTAssertTrue(visiblePinned("A").isEmpty && visiblePinned("B").isEmpty, "Ẩn cặp ghim khi có tab riêng tư")
        let layoutBefore = SettingsStore(defaults: defaults).loadLayout()
        let sessionB = tabsB.current
        controller.openPair(pair.id)
        XCTAssertTrue(tabsA.current === privateTab, "Không tự rời tab riêng tư")
        XCTAssertTrue(tabsB.current === sessionB)
        XCTAssertFalse(sessionB.state.isLoading, "Không khung nào bị thay đổi")
        XCTAssertEqual(SettingsStore(defaults: defaults).loadLayout(), layoutBefore)
        XCTAssertTrue(controller.bookmarks(for: .a).isEmpty)

        // Tab riêng tư bị che vì khung kia phóng to vẫn chặn.
        controller.toggleMaximizeForTesting(.b)
        XCTAssertNotNil(controller.pairContextProblem())
        controller.openPair(pair.id)
        XCTAssertEqual(controller.currentArrangement.maximized, .b)

        // Tab riêng tư nằm nền không chặn.
        tabsA.select(try XCTUnwrap(tabsA.sessions(in: .normal).first).tabID)
        XCTAssertNil(controller.pairContextProblem())
        controller.openPair(pair.id)
        XCTAssertEqual(controller.currentLayout, pair.layout)
        XCTAssertEqual(tabsA.count(in: .private), 1, "Tab riêng tư vẫn còn")
    }

    func testCapturingCurrentPagesUsesTheConfirmedAddressesAndTheCommittedLayout() async throws {
        let (controller, _) = try makeController(servesTestPages: true)
        let tabsA = try XCTUnwrap(controller.paneTabs(for: .a))
        let tabsB = try XCTUnwrap(controller.paneTabs(for: .b))
        XCTAssertEqual(controller.pairCaptureStatus().problemMessages.count, 2, "Hai khung đều ở trang bắt đầu")

        tabsA.current.open(TestPages.first)
        tabsB.current.open(TestPages.second)
        await waitUntil("hai trang tải xong") {
            tabsA.current.confirmedURL != nil && tabsB.current.confirmedURL != nil
        }
        let divider = try XCTUnwrap(controller.view.descendants(of: DividerView.self).first)
        divider.accessibilityIncrement()
        let capture = controller.capturePair()
        XCTAssertEqual(capture.urls, .ready([
            .a: try XCTUnwrap(TestPages.pairAddress(forPage: TestPages.first)),
            .b: try XCTUnwrap(TestPages.pairAddress(forPage: TestPages.second)),
        ]))
        XCTAssertEqual(capture.layout, LayoutSettings(first: .a, firstFraction: 0.55))

        // Bản nháp trong ô địa chỉ không phải trang đã tải.
        tabsB.current.addressDraft = "https://khac.duobrowse.test/"
        XCTAssertEqual(controller.capturePair().urls, capture.urls)
    }

    func testTheSameAddressInBothProfilesNeverSharesCookies() async throws {
        let (controller, _) = try makeController(servesTestPages: true)
        let pair = try await savePair(in: controller, b: TestPages.first, first: .a, fraction: 0.5)
        let tabsA = try XCTUnwrap(controller.paneTabs(for: .a))
        let tabsB = try XCTUnwrap(controller.paneTabs(for: .b))
        let storeA = try XCTUnwrap(tabsA.current.webView?.configuration.websiteDataStore)
        let storeB = try XCTUnwrap(tabsB.current.webView?.configuration.websiteDataStore)
        XCTAssertFalse(storeA === storeB)
        func cookie(_ value: String) throws -> HTTPCookie {
            try XCTUnwrap(HTTPCookie(properties: [
                .name: "duobrowse_cap", .value: value, .domain: "cap.duobrowse.test", .path: "/", .secure: "TRUE",
                .expires: Date().addingTimeInterval(3600),
            ]))
        }
        func values(_ store: WKWebsiteDataStore) async -> [String] {
            await store.httpCookieStore.allCookies().filter { $0.name == "duobrowse_cap" }.map(\.value)
        }
        await storeA.httpCookieStore.setCookie(try cookie("gia-A"))
        await storeB.httpCookieStore.setCookie(try cookie("gia-B"))

        controller.openPair(pair.id)
        await waitUntil("hai bên tải xong cùng địa chỉ") {
            tabsA.current.confirmedURL == TestPages.first && tabsB.current.confirmedURL == TestPages.first
        }
        let cookiesA = await values(storeA)
        let cookiesB = await values(storeB)
        XCTAssertEqual(cookiesA, ["gia-A"])
        XCTAssertEqual(cookiesB, ["gia-B"])
        XCTAssertEqual(tabsA.current.webView?.configuration.websiteDataStore.identifier, tabsA.profileID)
        XCTAssertEqual(tabsB.current.webView?.configuration.websiteDataStore.identifier, tabsB.profileID)
    }

    func testASmallStartPageShowsOnlyTheLinkToPairs() {
        let page = StartPageView(sessionID: .a, shortcuts: [])
        let pinned = StartPageView.PinnedPair(id: UUID(), name: "Cặp giả", hosts: "A · a.duobrowse.test",
                                              placement: "A ở trên 50%, B ở dưới 50%")
        page.setPairs(available: true, pinned: [pinned], showsPinned: true)
        func visible(_ identifier: String) -> Bool {
            page.descendants(of: UIButton.self).contains { $0.accessibilityIdentifier == identifier && !$0.isHidden }
        }
        // iPhone SE ở 50/50: trang bắt đầu khoảng 267 pt, vẫn hiện cặp ghim.
        page.frame = CGRect(x: 0, y: 0, width: 375, height: 267)
        page.layoutIfNeeded()
        XCTAssertTrue(visible("start.pairs.A"))
        XCTAssertTrue(visible("start.pair.A.1"))
        // Khung đã kéo nhỏ (35% trên SE): chỉ còn lối vào danh sách.
        page.frame = CGRect(x: 0, y: 0, width: 375, height: 176)
        page.layoutIfNeeded()
        XCTAssertTrue(visible("start.pairs.A"))
        XCTAssertFalse(visible("start.pair.A.1"))
    }

    func testClearingAPaneKeepsSavedPairs() async throws {
        let (controller, _) = try makeController(servesTestPages: true)
        let pair = try await savePair(in: controller)
        await controller.clearData(for: .a)
        XCTAssertEqual(controller.pairLibrary.pairs.items.map(\.id), [pair.id])
        let directory = try XCTUnwrap(libraryDirectory)
        let reopened = PairLibrary(profiles: controller.pairLibrary.profiles, rootDirectory: directory)
        await reopened.load()
        XCTAssertEqual(reopened.pairs.items.map(\.id), [pair.id])
    }

    func testControllerAndSessionsAreReleasedWithTheScreen() throws {
        weak var weakController: SplitBrowserViewController?
        weak var weakSession: BrowserSession?
        weak var weakPane: PaneView?
        try autoreleasepool {
            let (controller, _) = try makeController()
            weakController = controller
            let pane = try pane(.a, in: controller)
            weakPane = pane
            weakSession = pane.session
            window?.isHidden = true
            window?.rootViewController = nil
            window = nil
        }
        // UIKit có thể giải phóng cửa sổ ở vòng chạy kế tiếp: chờ theo điều kiện, tối đa 3 giây.
        let deadline = Date().addingTimeInterval(3)
        while weakController != nil || weakSession != nil, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertNil(weakController, "Màn hình hai khung bị giữ lại (vòng tham chiếu)")
        XCTAssertNil(weakPane)
        XCTAssertNil(weakSession)
    }
}

private extension UIView {
    func descendants<T: UIView>(of type: T.Type) -> [T] {
        subviews.flatMap { subview -> [T] in
            (subview as? T).map { [$0] + subview.descendants(of: type) } ?? subview.descendants(of: type)
        }
    }
}
