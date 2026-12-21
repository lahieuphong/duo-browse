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
        if let clear = groups.last?.children.first as? UIAction {
            XCTAssertTrue(clear.attributes.contains(.destructive), "Lệnh xóa là thao tác phá hủy")
        }
        return groups.map { $0.children.compactMap { ($0 as? UIAction)?.title } }
    }

    func testMenuIsGroupedAndClearDataNamesTheRightProfileAfterSwap() throws {
        let (controller, _) = try makeController()
        let divider = try XCTUnwrap(controller.view.descendants(of: DividerView.self).first)
        try perform("Đổi chỗ hai khung", on: divider)

        for id in SessionID.allCases {
            // 03 thêm nhóm thư viện (dấu trang, lịch sử) cho tab thường: năm nhóm, lệnh xóa vẫn ở cuối.
            let titles = try menuTitles(id, in: controller)
            XCTAssertEqual(titles.count, 5, "Điều hướng, thư viện, bố cục, chia sẻ, xóa dữ liệu")
            XCTAssertEqual(titles[0], ["Tiến"])
            XCTAssertEqual(titles[1], ["Thêm dấu trang", "Dấu trang", "Lịch sử"])
            XCTAssertEqual(titles[2], ["Phóng to", "Đổi chỗ", "Chia đều"])
            XCTAssertEqual(titles[3], ["Chia sẻ", "Mở liên kết bên ngoài"])
            XCTAssertEqual(titles[4], ["Xóa dữ liệu khung \(id.label)"], "Lệnh xóa ở cuối, đúng hồ sơ sau đổi chỗ")
        }

        // Tab riêng tư: không tạo/sửa dấu trang, không hiện thư viện của hồ sơ thường.
        let tabsA = try XCTUnwrap(controller.paneTabs(for: .a))
        tabsA.newTab(in: .private)
        let privateTitles = try menuTitles(.a, in: controller)
        XCTAssertEqual(privateTitles.count, 4)
        XCTAssertFalse(privateTitles.joined().contains { $0.contains("dấu trang") || $0 == "Lịch sử" })
        XCTAssertEqual(privateTitles.last, ["Xóa dữ liệu khung A"])
        XCTAssertEqual(try menuTitles(.b, in: controller).count, 5, "Khung B vẫn là tab thường")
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
