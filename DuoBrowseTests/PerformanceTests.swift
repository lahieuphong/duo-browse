import UIKit
import WebKit
import XCTest
@testable import DuoBrowse

// MARK: - Dữ liệu giả và màn hình thử

/// Thư viện giả cho QA05: tên tiếng Việt và địa chỉ HTTPS giả (`*.example.com`), không có dữ liệu thật.
struct PerfLibraryFixture {
    var history = 0
    var bookmarks = 0
    var pairs = 0
    var pinned = 0

    /// 500 lịch sử, 100 dấu trang, 100 cặp (10 cặp ghim) cho mỗi hồ sơ.
    static let qa05 = PerfLibraryFixture(history: 500, bookmarks: 100, pairs: 100, pinned: 10)

    static let themes = ["Đọc báo sáng", "Học tiếng Việt", "Ngân hàng và thuế", "Bản đồ đường đi", "Thời tiết miền Trung"]

    static func bookmarkURL(_ index: Int) -> URL {
        URL(string: "https://dau-trang-\(index).example.com/")!
    }

    /// Cùng cấu trúc với tệp của `ProfileLibrary`/`PairLibrary` (kiểu riêng của chúng là `private`).
    private struct HistoryFileMirror: Codable, Sendable {
        var isRecording: Bool
        var entries: [HistoryEntry]
    }

    private struct PairFileMirror: Codable, Sendable {
        var profileA: UUID
        var profileB: UUID
        var pairs: [WebsitePair]
    }

    func write(profiles: ProfileIDs, to root: URL) async throws {
        let base = Date(timeIntervalSince1970: 1_750_000_000)
        for id in SessionID.allCases {
            let store = LibraryFileStore(directory: root.appending(path: "Profiles/\(profiles[id].uuidString)"))
            let bookmarks = (0..<bookmarks).map { index in
                Bookmark(id: UUID(), title: "\(Self.themes[index % Self.themes.count]) \(index)",
                         url: Self.bookmarkURL(index), created: base + Double(index), modified: base + Double(index))
            }
            try await store.write(bookmarks, to: "bookmarks.json")
            let entries = (0..<history).map { index in
                HistoryEntry(id: UUID(), url: URL(string: "https://lich-su-\(index % 120).example.com/trang-\(index)")!,
                             title: "\(Self.themes[index % Self.themes.count]) – lượt \(index)",
                             visited: base - Double(index) * 600)
            }
            try await store.write(HistoryFileMirror(isRecording: true, entries: entries), to: "history.json")
        }
        guard pairs > 0 else { return }
        let items = (0..<pairs).map { index in
            WebsitePair(
                id: UUID(), name: "\(Self.themes[index % Self.themes.count]) \(index)",
                urlA: URL(string: "https://cap-\(index)-a.example.com/")!,
                urlB: URL(string: "https://cap-\(index)-b.example.org/")!,
                first: index.isMultiple(of: 2) ? .a : .b, firstFraction: 0.3 + Double(index % 5) * 0.1,
                isPinned: index < pinned, createdAt: base + Double(index), modifiedAt: base + Double(index)
            )
        }
        let store = LibraryFileStore(directory: root.appending(
            path: "Pairs/\(profiles.a.uuidString)-\(profiles.b.uuidString)", directoryHint: .isDirectory
        ))
        try await store.write(PairFileMirror(profileA: profiles.a, profileB: profiles.b, pairs: items), to: "pairs.json")
    }
}

/// Màn hình hai khung trong app host (cửa sổ 440×956), cài đặt và thư mục thư viện riêng, dọn sạch khi xong.
@MainActor
final class PerfScreen {
    let controller: SplitBrowserViewController
    let defaults: UserDefaults
    let libraryDirectory: URL
    private var window: UIWindow?

    private init(controller: SplitBrowserViewController, defaults: UserDefaults, libraryDirectory: URL, window: UIWindow) {
        self.controller = controller
        self.defaults = defaults
        self.libraryDirectory = libraryDirectory
        self.window = window
    }

    static func make(
        for test: XCTestCase, servesTestPages: Bool, fixture: PerfLibraryFixture? = nil
    ) async throws -> PerfScreen {
        let name = "DuoBrowseTests.perf.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let profiles = SettingsStore(defaults: defaults).profileIDs()
        let library = FileManager.default.temporaryDirectory
            .appending(path: "DuoBrowseTests-perf-\(UUID().uuidString)", directoryHint: .isDirectory)
        if let fixture { try await fixture.write(profiles: profiles, to: library) }

        var environment = AppEnvironment(defaults: defaults, isUITesting: servesTestPages, isHostedUnitTest: true)
        environment.libraryDirectory = library
        let controller = SplitBrowserViewController(environment: environment)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 440, height: 956)
        window.rootViewController = controller
        window.isHidden = false
        controller.view.layoutIfNeeded()
        let screen = PerfScreen(controller: controller, defaults: defaults, libraryDirectory: library, window: window)
        test.addTeardownBlock { @MainActor in
            screen.close()
            try? FileManager.default.removeItem(at: library)
            for id in SessionID.allCases {
                _ = await WebsiteDataCleaner.clear(profileID: profiles[id], attempts: 2)
            }
            UserDefaults.standard.removePersistentDomain(forName: name)
        }
        // Chờ thư viện đọc xong (màn hình đọc một lần; các lời gọi sau cùng chờ lượt đọc đó).
        for id in SessionID.allCases { await controller.paneTabs(for: id)?.library.load() }
        await controller.pairLibrary.load()
        return screen
    }

    func close() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func tabs(_ id: SessionID) throws -> PaneTabs { try XCTUnwrap(controller.paneTabs(for: id)) }

    func pane(_ id: SessionID) throws -> PaneView {
        try XCTUnwrap(controller.view.perfDescendants(of: PaneView.self).first { $0.paneID == id })
    }

    func view<T: UIView>(_ type: T.Type, _ identifier: String) throws -> T {
        try XCTUnwrap(controller.view.perfDescendants(of: type).first { $0.accessibilityIdentifier == identifier },
                      "Không thấy \(identifier)")
    }

    func evaluate(_ script: String, in session: BrowserSession) async throws -> Any? {
        try await XCTUnwrap(session.webView).evaluateJavaScript(script)
    }

    /// Mã ngẫu nhiên của tài liệu đang mở: đổi nghĩa là trang đã bị tải lại.
    func documentCode(_ session: BrowserSession) async throws -> String? {
        try await evaluate("document.getElementById('code').textContent", in: session) as? String
    }

    func load(_ url: URL, in session: BrowserSession, file: StaticString = #filePath, line: UInt = #line) async {
        session.open(url)
        await perfWaitUntil("tải \(url.path())", file: file, line: line) {
            session.state.url == url && !session.state.isLoading
        }
    }
}

extension UIView {
    func perfDescendants<T: UIView>(of type: T.Type) -> [T] {
        subviews.flatMap { subview -> [T] in
            (subview as? T).map { [$0] + subview.perfDescendants(of: type) } ?? subview.perfDescendants(of: type)
        }
    }
}

/// Chờ theo điều kiện với thời hạn; không có khoảng chờ cố định.
@MainActor
func perfWaitUntil(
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

/// Bộ đếm sự kiện của `PerfProbe` trong một đoạn: ghi ra log dạng `PERF|…` để so trước/sau.
struct PerfCounts {
    let values: [PerfProbe.Event: Int]

    subscript(_ event: PerfProbe.Event) -> Int { values[event, default: 0] }

    static func capture() -> PerfCounts { PerfCounts(values: PerfProbe.snapshot()) }

    func line(_ scenario: String, _ events: [PerfProbe.Event]) -> String {
        "PERF|\(scenario)|" + events.map { "\($0.rawValue)=\(self[$0])" }.joined(separator: "|")
    }
}

/// Đường kéo thanh chia tất định: 50% → 20% → 80% → 50% với bước `step` (vượt 25/75% để kiểm tra phần bị kẹp).
enum PerfDragPath {
    static func cycle(step: Double) -> [Double] {
        stride(from: 0.5, through: 0.2, by: -step).map { $0 }
            + stride(from: 0.2, through: 0.8, by: step).map { $0 }
            + stride(from: 0.8, through: 0.5, by: -step).map { $0 }
    }
}

// MARK: - Đếm việc lặp lại (chạy trong bộ hồi quy hằng ngày)

/// DUOBROWSE-05: đếm việc lặp lại trên các đường nóng — tiến độ tải, kéo thanh chia, danh sách cặp,
/// mở cặp — bằng trang cục bộ và dữ liệu giả. Mỗi test kiểm tra cả kết quả hiển thị, không chỉ số đếm.
@MainActor
final class PerformanceCountingTests: XCTestCase {
    private static let loggedEvents: [PerfProbe.Event] = [
        .stateChange, .progressOnlyChange, .currentTabStateDelivered, .paneRender, .progressRender,
        .bookmarkLookup, .pairSort, .pairSearch, .startPagePairsUpdate, .startPagePairsApplied,
        .pinnedButtonsRebuilt, .tabIndicatorUpdate, .tabsChangePosted, .layoutPass, .paneApply,
        .paneFrameChange, .paneLayout, .dividerAccessibilityUpdate, .layoutSaved, .loadRequested,
        .reloadRequested, .sessionCreated, .webViewCreated, .fileWrite, .pairListReload,
    ]

    private func record(_ scenario: String, _ counts: PerfCounts) {
        let line = counts.line(scenario, Self.loggedEvents)
        print(line)
        let attachment = XCTAttachment(string: line)
        attachment.name = scenario
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func address(_ id: SessionID, in screen: PerfScreen) throws -> AddressTextField {
        try screen.view(AddressTextField.self, "address.\(id.rawValue)")
    }

    // QA05-02: chuỗi sự kiện chỉ đổi tiến độ.
    func testProgressOnlyUpdatesMoveOnlyTheProgressBar() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: false, fixture: .qa05)
        let sessions = try SessionID.allCases.map { try screen.tabs($0).current }
        let page = PerfLibraryFixture.bookmarkURL(1)
        for session in sessions {
            session.injectStateForTesting { state in
                state.url = page
                state.title = "Trang giả"
                state.showsStartPage = false
                state.isLoading = true
                state.progress = 0.1
            }
        }
        let reloadA = try screen.view(UIButton.self, "reload.A")
        let progressA = try screen.view(UIProgressView.self, "progress.A")
        XCTAssertEqual(reloadA.accessibilityLabel, "Dừng tải, khung A", "Dừng hiện ngay, không chờ tiến độ")
        XCTAssertEqual(try address(.a, in: screen).accessibilityLabel?.hasSuffix("đã lưu dấu trang"), true)
        await perfWaitUntil("đường tiến độ hiện sau độ trễ của bản 02") { !progressA.isHidden }

        PerfProbe.reset()
        for step in 1...50 {
            for session in sessions {
                session.injectStateForTesting { $0.progress = 0.1 + Double(step) * 0.016 }
            }
        }
        let counts = PerfCounts.capture()
        record("qa05-02.progress-only.100", counts)
        XCTAssertEqual(counts[.progressOnlyChange], 100)
        XCTAssertEqual(counts[.currentTabStateDelivered], 100)
        XCTAssertEqual(counts[.pairSort], 0, "Không sắp xếp lại cặp ghim khi chỉ đổi tiến độ")
        XCTAssertEqual(counts[.bookmarkLookup], 0, "Không tra dấu trang khi địa chỉ không đổi")
        XCTAssertEqual(counts[.startPagePairsApplied], 0, "Không tính lại cặp ghim của trang bắt đầu")
        XCTAssertEqual(counts[.tabsChangePosted], 0, "Danh sách tab không đổi")
        XCTAssertEqual(counts[.tabIndicatorUpdate], 0)
        XCTAssertEqual(progressA.progress, Float(0.1 + 50 * 0.016), accuracy: 0.0001, "Đường tiến độ theo giá trị mới nhất")

        // Tải xong: Dừng thành Tải lại, đường tiến độ ẩn ngay, dấu trang vẫn đúng.
        sessions[0].injectStateForTesting { state in
            state.isLoading = false
            state.progress = 1
        }
        XCTAssertEqual(reloadA.accessibilityLabel, "Tải lại, khung A")
        XCTAssertTrue(progressA.isHidden)
        XCTAssertEqual(try address(.a, in: screen).accessibilityLabel?.hasSuffix("đã lưu dấu trang"), true)

        // Lỗi đến giữa chuỗi tiến độ của khung B: hiện ngay, không bị gộp hay trễ.
        sessions[1].injectStateForTesting { state in
            state.isLoading = false
            state.issue = PageIssue(symbolName: "wifi.exclamationmark", title: "Lỗi thử", message: "Lỗi giả", action: nil)
        }
        let bannerB = try screen.view(IssueBannerView.self, "banner.B")
        XCTAssertFalse(bannerB.isHidden)
        XCTAssertEqual(try screen.view(UIButton.self, "reload.B").accessibilityLabel, "Tải lại, khung B")
    }

    // Hai tab khác nhau có thể cùng địa chỉ: đổi tab vẫn vẽ đúng trạng thái của tab mới.
    func testSwitchingBetweenTabsWithTheSameAddressRendersTheNewTab() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: false, fixture: .qa05)
        let tabs = try screen.tabs(.a)
        let first = tabs.current
        let page = PerfLibraryFixture.bookmarkURL(2)
        first.injectStateForTesting { state in
            state.url = page
            state.showsStartPage = false
            state.isLoading = true
            state.progress = 0.4
        }
        let second = tabs.newTab(in: .normal)
        second.injectStateForTesting { state in
            state.url = page
            state.showsStartPage = false
            state.isLoading = false
            state.progress = 0.4
        }
        let reloadA = try screen.view(UIButton.self, "reload.A")
        XCTAssertEqual(reloadA.accessibilityLabel, "Tải lại, khung A")
        tabs.select(first.tabID)
        XCTAssertEqual(reloadA.accessibilityLabel, "Dừng tải, khung A")
        tabs.select(second.tabID)
        XCTAssertEqual(reloadA.accessibilityLabel, "Tải lại, khung A")
        XCTAssertEqual(try address(.a, in: screen).accessibilityLabel?.hasSuffix("đã lưu dấu trang"), true)

        // Tab nền chỉ đổi tiến độ: không vẽ gì lên khung.
        PerfProbe.reset()
        first.injectStateForTesting { $0.progress = 0.6 }
        XCTAssertEqual(PerfCounts.capture()[.currentTabStateDelivered], 0)
        XCTAssertEqual(reloadA.accessibilityLabel, "Tải lại, khung A")
    }

    // QA05-02: tải thật ở cả hai khung — trang chậm, Dừng, đổi tab, lỗi, Thử lại.
    func testRealLoadsStopErrorsAndRetryKeepTheHeaderRightWithoutResortingPairs() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: true, fixture: .qa05)
        let tabsA = try screen.tabs(.a)
        let tabsB = try screen.tabs(.b)
        let reloadA = try screen.view(UIButton.self, "reload.A")
        PerfProbe.reset()

        tabsA.current.open(TestPages.slow)
        await screen.load(TestPages.first, in: tabsB.current)
        await perfWaitUntil("A đang tải trang chậm") { tabsA.current.state.isLoading }
        XCTAssertEqual(reloadA.accessibilityLabel, "Dừng tải, khung A")
        tabsA.current.reloadOrStop()
        await perfWaitUntil("Dừng có hiệu lực") { !tabsA.current.state.isLoading }
        XCTAssertEqual(reloadA.accessibilityLabel, "Tải lại, khung A")

        tabsA.current.open(TestPages.failing)
        let bannerA = try screen.view(IssueBannerView.self, "banner.A")
        await perfWaitUntil("lỗi hiện ở khung A") {
            !tabsA.current.state.isLoading && tabsA.current.state.issue != nil && !bannerA.isHidden
        }

        // Đổi sang tab mới rồi quay lại: thông báo lỗi vẫn thuộc đúng tab.
        let errorTab = tabsA.current
        let fresh = tabsA.newTab(in: .normal)
        XCTAssertTrue(bannerA.isHidden)
        tabsA.select(errorTab.tabID)
        XCTAssertFalse(bannerA.isHidden)
        tabsA.close(fresh.tabID)

        // Thử lại: tải lại đúng trang, lỗi vẫn hiện vì trang thử luôn lỗi.
        let retry = try screen.view(UIButton.self, "banner.action.A")
        let loadsBeforeRetry = PerfCounts.capture()[.loadRequested]
        retry.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(PerfCounts.capture()[.loadRequested], loadsBeforeRetry + 1, "Thử lại tải lại đúng một lần")
        await perfWaitUntil("Thử lại xong") { !errorTab.state.isLoading && errorTab.state.issue != nil }
        await screen.load(TestPages.second, in: tabsA.current)
        XCTAssertTrue(bannerA.isHidden)

        let counts = PerfCounts.capture()
        record("qa05-02.real-loads", counts)
        XCTAssertEqual(counts[.pairSort], 0, "Tải trang không sắp xếp lại 100 cặp")
        XCTAssertGreaterThan(counts[.stateChange], 0)
    }

    // QA05-02 (đếm): trang tự chuyển hướng bằng `location.replace` (cách trang chuyển hướng thử làm, nhưng không
    // chờ 8 giây). Ô địa chỉ theo trang mới, dấu trang được tra lại, cặp không bị sắp xếp lại.
    func testClientRedirectUpdatesTheAddressWithoutResortingPairs() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: true, fixture: .qa05)
        let session = try screen.tabs(.a).current
        let address = try screen.view(UITextField.self, "address.A")
        await screen.load(TestPages.first, in: session)
        XCTAssertEqual(address.text, "local/page1")
        PerfProbe.reset()

        _ = try await screen.evaluate(
            "setTimeout(() => location.replace('\(TestPages.second.absoluteString)'), 0); 1", in: session
        )
        await perfWaitUntil("chuyển hướng xong") { session.state.url == TestPages.second && !session.state.isLoading }

        let counts = PerfCounts.capture()
        record("qa05-02.redirect", counts)
        XCTAssertEqual(address.text, "local/page2", "Ô địa chỉ theo trang sau chuyển hướng")
        XCTAssertGreaterThan(counts[.bookmarkLookup], 0, "Địa chỉ đổi thì tra lại dấu trang")
        XCTAssertEqual(counts[.pairSort], 0, "Chuyển hướng không sắp xếp lại 100 cặp")
        XCTAssertTrue(try screen.pane(.a).startPage.isHidden)
    }

    // QA05-03 (đếm): kéo 50 → 20 → 80 → 50%, mỗi bước ~0,9 pt, có đoạn vượt 25/75% bị kẹp.
    func testDividerDragDoesNotRelayoutPanesForUnchangedFramesAndKeepsThePages() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: true)
        let sessionA = try screen.tabs(.a).current
        let sessionB = try screen.tabs(.b).current
        await screen.load(TestPages.first, in: sessionA)
        await screen.load(TestPages.second, in: sessionB)
        _ = try await screen.evaluate("document.getElementById('draft').value = 'nhap-A'; window.scrollTo(0, 600); 1",
                                      in: sessionA)
        let codeA = try await screen.documentCode(sessionA)
        let codeB = try await screen.documentCode(sessionB)
        let divider = try XCTUnwrap(screen.controller.view.perfDescendants(of: DividerView.self).first)

        PerfProbe.reset()
        let path = PerfDragPath.cycle(step: 0.001)
        screen.controller.simulateDividerDrag(throughFirstFractions: path)
        let counts = PerfCounts.capture()
        record("qa05-03.drag.\(path.count)", counts)

        XCTAssertLessThanOrEqual(counts[.layoutSaved], 1, "Chỉ lưu bố cục khi thả tay, không lưu theo từng bước kéo")
        XCTAssertEqual(counts[.loadRequested] + counts[.reloadRequested], 0, "Kéo không tải lại trang")
        XCTAssertGreaterThan(counts[.paneFrameChange], path.count, "Hai khung vẫn bám theo ngón tay")
        XCTAssertLessThanOrEqual(counts[.paneLayout], counts[.paneFrameChange] + 2,
                                 "Không dàn lại khung khi frame không đổi")
        XCTAssertEqual(divider.accessibilityValue, "Khung trên A 50%, khung dưới B 50%")
        XCTAssertEqual(SettingsStore(defaults: screen.defaults).loadLayout().firstFraction, 0.5, accuracy: 0.005)

        let draft = try await screen.evaluate("document.getElementById('draft').value", in: sessionA) as? String
        let scrollY = try await screen.evaluate("window.scrollY", in: sessionA) as? Double
        XCTAssertEqual(draft, "nhap-A")
        XCTAssertEqual(scrollY, 600)
        let codeAAfter = try await screen.documentCode(sessionA)
        let codeBAfter = try await screen.documentCode(sessionB)
        XCTAssertEqual(codeAAfter, codeA)
        XCTAssertEqual(codeBAfter, codeB)
    }

    // Danh sách cặp đang mở: đổi tab hay tải trang không tìm và sắp xếp lại 100 cặp.
    func testPairListDoesNotSearchAgainWhenTabsChange() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: true, fixture: .qa05)
        let list = PairListViewController(library: screen.controller.pairLibrary, classifier: AddressClassifier(),
                                          navigator: screen.controller)
        list.loadViewIfNeeded()
        XCTAssertEqual(list.tableView.numberOfRows(inSection: 1), 100)
        let tabsA = try screen.tabs(.a)

        PerfProbe.reset()
        await screen.load(TestPages.first, in: tabsA.current)
        let tab = tabsA.newTab(in: .normal)
        tabsA.close(tab.tabID)
        let counts = PerfCounts.capture()
        record("qa05-06.pair-list.tab-changes", counts)
        XCTAssertGreaterThan(counts[.tabsChangePosted], 0)
        XCTAssertEqual(counts[.pairSearch], 0, "Đổi tab không tìm lại danh sách cặp")
        XCTAssertEqual(list.tableView.numberOfRows(inSection: 1), 100)

        // Thư viện cặp đổi thật (bỏ ghim): danh sách cập nhật.
        let first = try XCTUnwrap(screen.controller.pairLibrary.pairs.pinned.first)
        _ = await screen.controller.pairLibrary.setPinned(false, id: first.id)
        XCTAssertGreaterThan(PerfCounts.capture()[.pairSearch], 0)
    }

    // QA05-06: chỉ một trang bắt đầu hiện 3 cặp ghim đầu; ghim/bỏ ghim cập nhật đúng.
    func testOnlyOneStartPageShowsTheTopThreePinnedPairs() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: false, fixture: .qa05)
        func visiblePinned(_ id: SessionID) -> [String] {
            screen.controller.view.perfDescendants(of: UIButton.self)
                .filter { ($0.accessibilityIdentifier ?? "").hasPrefix("start.pair.\(id.rawValue).") && !$0.isHidden }
                .compactMap(\.accessibilityLabel)
        }
        let expected = screen.controller.pairLibrary.pairs.pinned.prefix(3).map { "Cặp \($0.name)" }
        XCTAssertEqual(expected.count, 3)
        XCTAssertEqual(visiblePinned(.a), expected)
        XCTAssertEqual(visiblePinned(.b), [])

        let library = screen.controller.pairLibrary
        let top = try XCTUnwrap(library.pairs.pinned.first)
        _ = await library.setPinned(false, id: top.id)
        let next = library.pairs.pinned.prefix(3).map { "Cặp \($0.name)" }
        XCTAssertEqual(visiblePinned(.a), next)
        XCTAssertFalse(next.contains("Cặp \(top.name)"))

        // Cửa sổ nằm ngang (như khi xoay): mô tả vị trí trong cặp ghim theo trục mới (trái/phải).
        let window = try XCTUnwrap(screen.controller.view.window)
        window.frame = CGRect(x: 0, y: 0, width: 956, height: 440)
        screen.controller.view.layoutIfNeeded()
        let firstButton = try screen.view(UIButton.self, "start.pair.A.1")
        XCTAssertEqual(firstButton.accessibilityValue?.contains("trái"), true, firstButton.accessibilityValue ?? "")
    }

    // QA05-07: cảnh báo bộ nhớ, tiến trình WebContent dừng (giả lập bằng callback của WebKit) và xóa dữ liệu A
    // khi có nhiều tab: không tab nào bị đóng hay tải lại ngoài ý muốn, tab đã đóng được giải phóng.
    func testMemoryWarningTerminationAndClearingKeepPagesAndReleaseClosedTabs() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: true, fixture: .qa05)
        let controller = screen.controller
        let tabsA = try screen.tabs(.a)
        let tabsB = try screen.tabs(.b)
        let sessionB = tabsB.current
        await screen.load(TestPages.first, in: tabsA.current)
        await screen.load(TestPages.second, in: sessionB)
        let codeB = try await screen.documentCode(sessionB)
        var closing: [Weak<BrowserSession>] = [Weak(tabsA.current)]
        var closingWebViews: [Weak<WKWebView>] = [Weak(tabsA.current.webView)]
        for index in 0..<6 {
            let session = tabsA.newTab(in: index < 3 ? .normal : .private)
            closing.append(Weak(session))
            closingWebViews.append(Weak(session.webView))
            if index.isMultiple(of: 2) { await screen.load(TestPages.second, in: session) }
        }
        // Tab thường thứ hai mở thêm chưa tải gì: A hiện trang bắt đầu với cặp ghim.
        tabsA.select(try XCTUnwrap(closing[2].object).tabID)
        XCTAssertTrue(tabsA.current.state.showsStartPage)
        func visiblePinned() -> Int {
            controller.view.perfDescendants(of: UIButton.self)
                .filter { ($0.accessibilityIdentifier ?? "").hasPrefix("start.pair.A.") && !$0.isHidden }.count
        }
        XCTAssertEqual(tabsA.count(in: .normal) + tabsA.count(in: .private), 7)

        // Cảnh báo bộ nhớ: chỉ bỏ phần dựng lại được; không đóng, không tải lại tab nào.
        PerfProbe.reset()
        controller.didReceiveMemoryWarning()
        var counts = PerfCounts.capture()
        record("qa05-07.memory-warning", counts)
        XCTAssertEqual(counts[.sessionClosed] + counts[.loadRequested] + counts[.reloadRequested], 0)
        XCTAssertEqual(tabsA.count(in: .normal) + tabsA.count(in: .private), 7)
        _ = await controller.pairLibrary.setPinned(true, id: try XCTUnwrap(controller.pairLibrary.pairs.items.last).id)
        XCTAssertEqual(visiblePinned(), 3, "Cặp ghim dựng lại đúng sau cảnh báo bộ nhớ")

        // WebContent của B dừng: thông báo Thử lại chỉ ở B, không tự tải lại.
        PerfProbe.reset()
        sessionB.webViewWebContentProcessDidTerminate(try XCTUnwrap(sessionB.webView))
        XCTAssertFalse(try screen.view(IssueBannerView.self, "banner.B").isHidden)
        XCTAssertEqual(sessionB.state.issue?.action, .retry(TestPages.second))
        XCTAssertTrue(try screen.view(IssueBannerView.self, "banner.A").isHidden)
        XCTAssertEqual(PerfCounts.capture()[.reloadRequested] + PerfCounts.capture()[.loadRequested], 0)
        sessionB.performIssueAction()
        await perfWaitUntil("B tải lại khi người dùng chọn Thử lại") {
            !sessionB.state.isLoading && sessionB.state.issue == nil && sessionB.state.url == TestPages.second
        }

        // Xóa dữ liệu A: 7 tab (có riêng tư) đóng và được giải phóng; B không đổi.
        let codeBBefore = try await screen.documentCode(sessionB)
        XCTAssertNotEqual(codeBBefore, codeB, "B đã được tải lại theo yêu cầu ở bước trước")
        PerfProbe.reset()
        await controller.clearData(for: .a)
        counts = PerfCounts.capture()
        record("qa05-07.clear-A", counts)
        XCTAssertEqual(counts[.sessionClosed], 7)
        await perfWaitUntil(timeout: 15, "giải phóng 7 tab của A") {
            closing.allSatisfy { $0.object == nil } && closingWebViews.allSatisfy { $0.object == nil }
        }
        closing = []
        closingWebViews = []
        XCTAssertTrue(tabsB.current === sessionB)
        let codeBAfter = try await screen.documentCode(sessionB)
        XCTAssertEqual(codeBAfter, codeBBefore, "Xóa A không tải lại B")
    }

    // QA05-05: mở lại cặp đang hiển thị 20 lần và bấm đúp: không tab mới, không điều hướng mới.
    func testOpeningTheDisplayedPairAgainCreatesNoTabsOrNavigations() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: true)
        let library = screen.controller.pairLibrary
        let draft = PairDraft(
            name: "Cặp thử", urlA: try XCTUnwrap(TestPages.pairAddress(forPage: TestPages.first)),
            urlB: try XCTUnwrap(TestPages.pairAddress(forPage: TestPages.second)), first: .b, firstFraction: 0.65
        )
        let pair = try await library.save(draft, editing: nil).get()
        let tabsA = try screen.tabs(.a)
        let tabsB = try screen.tabs(.b)
        screen.controller.openPair(pair.id)
        await perfWaitUntil("hai bên tải xong") {
            tabsA.current.confirmedURL == TestPages.first && tabsB.current.confirmedURL == TestPages.second
        }
        let codeA = try await screen.documentCode(tabsA.current)
        let codeB = try await screen.documentCode(tabsB.current)

        PerfProbe.reset()
        for _ in 0..<20 { screen.controller.openPair(pair.id) }
        screen.controller.openPair(pair.id)
        screen.controller.openPair(pair.id)
        let counts = PerfCounts.capture()
        record("qa05-05.reopen-22", counts)
        XCTAssertEqual(counts[.sessionCreated], 0, "Không mở tab mới")
        XCTAssertEqual(counts[.loadRequested] + counts[.reloadRequested], 0, "Không điều hướng mới")
        XCTAssertEqual(tabsA.count(in: .normal), 1)
        XCTAssertEqual(tabsB.count(in: .normal), 1)
        let codeAAfter = try await screen.documentCode(tabsA.current)
        let codeBAfter = try await screen.documentCode(tabsB.current)
        XCTAssertEqual(codeAAfter, codeA)
        XCTAssertEqual(codeBAfter, codeB)
    }
}

// MARK: - Đo dài (chạy riêng: TEST_RUNNER_DUOBROWSE_PERF=1)

/// Đo thời gian, CPU và bộ nhớ của app (không gồm tiến trình WebContent/Networking/GPU — đo riêng từ máy chủ).
/// Không chạy trong bộ hồi quy hằng ngày: bật bằng biến môi trường `DUOBROWSE_PERF=1` (xcodebuild:
/// `TEST_RUNNER_DUOBROWSE_PERF=1`). Kết quả in dạng `PERF|…` và đính vào result bundle.
@MainActor
final class PerformanceMeasurementTests: XCTestCase {
    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUOBROWSE_PERF"] == "1",
                          "Nhóm đo dài: chạy với TEST_RUNNER_DUOBROWSE_PERF=1")
    }

    private var lines: [String] = []

    private func log(_ line: String) {
        print(line)
        lines.append(line)
    }

    override func tearDown() async throws {
        guard !lines.isEmpty else { return }
        let attachment = XCTAttachment(string: lines.joined(separator: "\n"))
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Bộ nhớ vật lý (phys_footprint) của riêng tiến trình app, MB.
    private static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return Double(info.phys_footprint) / 1_048_576
    }

    /// Thời gian CPU (người dùng + hệ thống) của tiến trình app, giây.
    private static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    /// Chạy `warmUp` lần không tính rồi `runs` lần đo; in từng mẫu (ms) để tính trung vị và min–max.
    private func sample(_ scenario: String, runs: Int = 10, warmUp: Int = 2, _ body: () async throws -> Void) async rethrows {
        for _ in 0..<warmUp { try await body() }
        var values: [Double] = []
        for _ in 0..<runs {
            let start = ContinuousClock.now
            try await body()
            values.append(Self.milliseconds(ContinuousClock.now - start))
        }
        logSamples(scenario, values)
    }

    private func logSamples(_ scenario: String, _ values: [Double]) {
        log("PERF|\(scenario)|unit=ms|n=\(values.count)|" + values.map { String(format: "%.3f", $0) }.joined(separator: ","))
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
    }

    private static var now: String { String(format: "%.3f", Date().timeIntervalSince1970) }

    /// Giữ nguyên trạng thái để công cụ ngoài (`footprint` mỗi 2 giây) kịp lấy mẫu các tiến trình WebKit.
    private static let samplingWindow = 5

    /// Một lượt kéo với nhịp như cử chỉ thật: sau mỗi bước, trả vòng lặp chính (Core Animation ghi frame,
    /// WebKit nhận kích thước mới) rồi mới tới bước kế tiếp.
    private func pacedDrag(_ controller: SplitBrowserViewController, _ path: [Double]) async throws {
        controller.beginDividerDragForTesting()
        for fraction in path {
            controller.dragDividerForTesting(toFirstFraction: fraction)
            try await Task.sleep(for: .milliseconds(1))
        }
        controller.endDividerDragForTesting()
    }

    private var metricsOptions: XCTMeasureOptions {
        let options = XCTMeasureOptions()
        options.iterationCount = 10
        return options
    }

    // QA05-01: khởi động xong, hai trang tĩnh, đứng yên 60 giây.
    func testIdleSixtySecondsWithTwoStaticPages() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: true)
        await screen.load(TestPages.first, in: try screen.tabs(.a).current)
        await screen.load(TestPages.second, in: try screen.tabs(.b).current)
        PerfProbe.reset()
        let cpuStart = Self.cpuSeconds()
        let start = ContinuousClock.now
        let startTime = Self.now
        // Cửa sổ quan sát của kịch bản (không phải chờ để test xanh): đếm mọi việc app tự làm khi đứng yên.
        try await Task.sleep(for: .seconds(60))
        let elapsed = ContinuousClock.now - start
        let counts = PerfCounts.capture()
        log(counts.line("qa05-01.idle60", [
            .kvoSync, .stateChange, .currentTabStateDelivered, .paneRender, .layoutPass, .paneLayout,
            .tabsChangePosted, .loadRequested, .reloadRequested, .fileWrite, .layoutSaved,
        ]) + String(format: "|seconds=%.1f|cpuSeconds=%.3f", Self.milliseconds(elapsed) / 1000,
                    Self.cpuSeconds() - cpuStart) + "|t0=\(startTime)|t1=\(Self.now)")
        XCTAssertEqual(counts[.loadRequested] + counts[.reloadRequested], 0)
        XCTAssertEqual(counts[.fileWrite], 0)
    }

    // QA05-02: 200 sự kiện chỉ đổi tiến độ (100 mỗi khung) với 100 dấu trang và 100 cặp.
    func testMeasureProgressOnlySequence() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: false, fixture: .qa05)
        let sessions = try SessionID.allCases.map { try screen.tabs($0).current }
        for session in sessions {
            session.injectStateForTesting { state in
                state.url = PerfLibraryFixture.bookmarkURL(1)
                state.showsStartPage = false
                state.isLoading = true
                state.progress = 0
            }
        }
        var step = 0
        PerfProbe.reset()
        measure(metrics: [XCTClockMetric(), XCTCPUMetric()], options: metricsOptions) {
            MainActor.assumeIsolated {
                for _ in 0..<100 {
                    step += 1
                    for session in sessions {
                        session.injectStateForTesting { $0.progress = Double(step % 1000) / 1000 }
                    }
                }
            }
        }
        log(PerfCounts.capture().line("qa05-02.progress.measure-total", [
            .progressOnlyChange, .paneRender, .progressRender, .bookmarkLookup, .pairSort, .startPagePairsApplied,
        ]))
        await sample("qa05-02.progress-200") {
            for _ in 0..<100 {
                step += 1
                for session in sessions { session.injectStateForTesting { $0.progress = Double(step % 1000) / 1000 } }
            }
        }
    }

    // QA05-03: chu kỳ 50 → 20 → 80 → 50% (bước ~0,9 pt, có đoạn vượt 25/75% bị kẹp), hai trang thật.
    func testMeasureDividerDragCycles() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: true)
        let sessionA = try screen.tabs(.a).current
        let sessionB = try screen.tabs(.b).current
        await screen.load(TestPages.first, in: sessionA)
        await screen.load(TestPages.second, in: sessionB)
        let codeA = try await screen.documentCode(sessionA)
        let codeB = try await screen.documentCode(sessionB)
        let path = PerfDragPath.cycle(step: 0.001)
        PerfProbe.reset()
        try await pacedDrag(screen.controller, path)
        log(PerfCounts.capture().line("qa05-03.drag.paced.\(path.count)", [
            .layoutPass, .paneApply, .paneFrameChange, .paneLayout, .dividerAccessibilityUpdate, .layoutSaved,
            .loadRequested, .reloadRequested,
        ]))

        // Nhịp như cử chỉ thật: CPU của tiến trình app (mọi luồng) và thời gian thực cho mỗi chu kỳ.
        var cpu: [Double] = []
        var wall: [Double] = []
        for run in 0..<12 {
            let cpuStart = Self.cpuSeconds()
            let start = ContinuousClock.now
            try await pacedDrag(screen.controller, path)
            guard run >= 2 else { continue }
            cpu.append((Self.cpuSeconds() - cpuStart) * 1000)
            wall.append(Self.milliseconds(ContinuousClock.now - start))
        }
        logSamples("qa05-03.drag-cycle.paced.cpu", cpu)
        logSamples("qa05-03.drag-cycle.paced.wall", wall)
        // Chỉ phần việc trên luồng chính của từng bước (không trả vòng lặp, không gồm ghi frame).
        await sample("qa05-03.drag-cycle.sync", runs: 10, warmUp: 2) {
            screen.controller.simulateDividerDrag(throughFirstFractions: path)
        }
        let codeAAfter = try await screen.documentCode(sessionA)
        let codeBAfter = try await screen.documentCode(sessionB)
        XCTAssertEqual(codeAAfter, codeA)
        XCTAssertEqual(codeBAfter, codeB)
    }

    private func liveCounter() -> () -> (sessions: Int, webViews: Int) {
        let baseline = PerfProbe.snapshot()
        let initial = PerfProbe.liveWebViewCount
        return {
            let counts = PerfProbe.snapshot()
            let created = counts[.sessionCreated, default: 0] - baseline[.sessionCreated, default: 0]
            let freed = counts[.sessionDeinit, default: 0] - baseline[.sessionDeinit, default: 0]
            return (initial + created - freed, PerfProbe.liveWebViewCount)
        }
    }

    /// Ghi một mốc (bộ nhớ của app đo trong tiến trình) rồi giữ nguyên trạng thái cho công cụ ngoài lấy mẫu.
    private func reportMemory(
        _ scenario: String, round: Int, stage: String, tabs: Int, live: () -> (sessions: Int, webViews: Int)
    ) async throws {
        let now = live()
        log("PERF|\(scenario)|round=\(round)|stage=\(stage)|tabs=\(tabs)|"
            + String(format: "appFootprintMB=%.1f", Self.footprintMB())
            + "|liveSessions=\(now.sessions)|liveWebViews=\(now.webViews)|t=\(Self.now)|window=\(Self.samplingWindow)")
        try await Task.sleep(for: .seconds(Self.samplingWindow))
    }

    // QA05-04: 2, 4, 8 tab đã tải (chia đều A/B), đóng về 2 tab ban đầu, 3 vòng. Chạy riêng tiến trình.
    func testMemoryWithTwoFourAndEightTabsThreeRounds() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: true)
        let tabsA = try screen.tabs(.a)
        let tabsB = try screen.tabs(.b)
        let homeA = tabsA.current
        let homeB = tabsB.current
        await screen.load(TestPages.first, in: homeA)
        await screen.load(TestPages.second, in: homeB)
        let live = liveCounter()
        for round in 1...3 {
            try await reportMemory("qa05-04", round: round, stage: "initial", tabs: 2, live: live)
            var opened: [Weak<BrowserSession>] = []
            var openedWebViews: [Weak<WKWebView>] = []
            for target in [4, 8] {
                while tabsA.count(in: .normal) + tabsB.count(in: .normal) < target {
                    let tabs = tabsA.count(in: .normal) <= tabsB.count(in: .normal) ? tabsA : tabsB
                    let session = tabs.newTab(in: .normal)
                    opened.append(Weak(session))
                    openedWebViews.append(Weak(session.webView))
                    await screen.load(tabs === tabsA ? TestPages.first : TestPages.second, in: session)
                }
                try await reportMemory("qa05-04", round: round, stage: "open\(target)", tabs: target, live: live)
            }
            for session in opened.compactMap(\.object) {
                (session.id == .a ? tabsA : tabsB).close(session.tabID)
            }
            tabsA.select(homeA.tabID)
            tabsB.select(homeB.tabID)
            await perfWaitUntil(timeout: 15, "giải phóng tab đã đóng (vòng \(round))") {
                opened.allSatisfy { $0.object == nil } && openedWebViews.allSatisfy { $0.object == nil }
            }
            try await reportMemory("qa05-04", round: round, stage: "closedTo2", tabs: 2, live: live)
        }
        XCTAssertEqual(live().sessions, 2)
        XCTAssertEqual(live().webViews, 2)
    }

    // QA05-04 (C): 6 tab trống (đã có WKWebView, chưa tải) so với khi tải xong và sau khi đóng. Chạy riêng tiến trình.
    func testMemoryOfEmptyLoadedAndClosedTabs() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: true)
        let tabsA = try screen.tabs(.a)
        let tabsB = try screen.tabs(.b)
        await screen.load(TestPages.first, in: tabsA.current)
        await screen.load(TestPages.second, in: tabsB.current)
        let live = liveCounter()
        try await reportMemory("qa05-04c", round: 1, stage: "start", tabs: 2, live: live)
        var opened: [BrowserSession] = []
        for index in 0..<6 {
            opened.append((index.isMultiple(of: 2) ? tabsA : tabsB).newTab(in: .normal))
        }
        try await reportMemory("qa05-04c", round: 1, stage: "empty6", tabs: 8, live: live)
        for session in opened {
            await screen.load(session.id == .a ? TestPages.first : TestPages.second, in: session)
        }
        try await reportMemory("qa05-04c", round: 1, stage: "loaded6", tabs: 8, live: live)
        let weakSessions = opened.map { Weak($0) }
        let weakWebViews = opened.map { Weak($0.webView) }
        for session in opened { (session.id == .a ? tabsA : tabsB).close(session.tabID) }
        opened = []
        await perfWaitUntil(timeout: 15, "giải phóng 6 tab") {
            weakSessions.allSatisfy { $0.object == nil } && weakWebViews.allSatisfy { $0.object == nil }
        }
        try await reportMemory("qa05-04c", round: 1, stage: "closed", tabs: 2, live: live)
    }

    // QA05-06: thư viện 500 lịch sử, 100 dấu trang, 100 cặp (10 ghim).
    func testLibraryFixtureOperations() async throws {
        let screen = try await PerfScreen.make(for: self, servesTestPages: false, fixture: .qa05)
        let controller = screen.controller
        let library = controller.pairLibrary
        let profile = try screen.tabs(.a).library
        PerfProbe.reset()

        await sample("qa05-06.pair-list.open") {
            let list = PairListViewController(library: library, classifier: AddressClassifier(), navigator: controller)
            list.loadViewIfNeeded()
            list.view.frame = CGRect(x: 0, y: 0, width: 440, height: 900)
            list.view.layoutIfNeeded()
        }
        await sample("qa05-06.bookmark-list.open") {
            let list = BookmarkListViewController(pane: .a, library: profile, classifier: AddressClassifier(),
                                                  navigator: controller)
            list.loadViewIfNeeded()
            list.view.frame = CGRect(x: 0, y: 0, width: 440, height: 900)
            list.view.layoutIfNeeded()
        }
        await sample("qa05-06.history-list.open") {
            let list = HistoryListViewController(pane: .a, library: profile, navigator: controller)
            list.loadViewIfNeeded()
            list.view.frame = CGRect(x: 0, y: 0, width: 440, height: 900)
            list.view.layoutIfNeeded()
        }
        await sample("qa05-06.pair-search.doc-bao", runs: 20) {
            XCTAssertEqual(library.pairs.search("doc bao").count, 20)
        }
        await sample("qa05-06.history-search.thoi-tiet", runs: 20) {
            XCTAssertEqual(profile.history.search("thoi tiet").count, 100)
        }
        let target = try XCTUnwrap(library.pairs.items.last)
        var pinned = false
        try await sample("qa05-06.pair-pin-toggle") {
            pinned.toggle()
            _ = try await library.setPinned(pinned, id: target.id).get()
        }
        var edit = 0
        try await sample("qa05-06.pair-edit") {
            edit += 1
            let current = try XCTUnwrap(library.pair(id: target.id))
            let draft = PairDraft(name: "Cặp sửa \(edit)", urlA: current.urlA, urlB: current.urlB,
                                  first: current.first, firstFraction: current.firstFraction)
            _ = try await library.save(draft, editing: target.id).get()
        }
        let writesBeforeCancel = PerfProbe.snapshot()[.fileWrite, default: 0]
        await sample("qa05-06.pair-editor.cancel") {
            let editor = PairEditorViewController(
                library: library, classifier: AddressClassifier(), navigator: controller, purpose: .edit(target.id),
                values: .init(name: target.name, urlA: target.urlA.absoluteString, urlB: target.urlB.absoluteString,
                              layout: target.layout)
            )
            editor.loadViewIfNeeded()
            editor.view.frame = CGRect(x: 0, y: 0, width: 440, height: 900)
            editor.view.layoutIfNeeded()
        }
        XCTAssertEqual(PerfProbe.snapshot()[.fileWrite, default: 0], writesBeforeCancel, "Hủy không ghi gì")
        let removable = library.pairs.items.suffix(12).map(\.id)
        var index = 0
        try await sample("qa05-06.pair-delete") {
            _ = try await library.remove(id: removable[index]).get()
            index += 1
        }
        log(PerfCounts.capture().line("qa05-06.counts", [.webViewCreated, .fileWrite, .pairSort, .pairSearch]))
        XCTAssertEqual(PerfCounts.capture()[.webViewCreated], 0, "Danh sách không tạo WebView")
    }
}

private final class Weak<Object: AnyObject> {
    weak var object: Object?
    init(_ object: Object?) { self.object = object }
}
