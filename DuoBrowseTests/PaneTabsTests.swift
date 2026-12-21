import WebKit
import XCTest
@testable import DuoBrowse

/// Ghi lại những gì `PaneTabs` gửi lên giao diện.
@MainActor
private final class RecordingTabsDelegate: PaneTabsDelegate {
    var currentTabChanges = 0
    var stateChanges: [TabID] = []
    var presented: [TabID] = []
    var externalOpens: [URL] = []
    var clearingStarted = 0
    var historyRetries = 0
    var acceptsPresentation = true

    func paneTabsDidChangeCurrentTab(_ tabs: PaneTabs) { currentTabChanges += 1 }

    func paneTabs(_ tabs: PaneTabs, currentTabDidChangeState session: BrowserSession) {
        stateChanges.append(session.tabID)
    }

    func paneTabsDidBeginClearingData(_ tabs: PaneTabs) { clearingStarted += 1 }

    func paneTabs(_ tabs: PaneTabs, present viewController: UIViewController, from session: BrowserSession) -> Bool {
        presented.append(session.tabID)
        return acceptsPresentation
    }

    func paneTabs(_ tabs: PaneTabs, openExternally url: URL, from session: BrowserSession) {
        externalOpens.append(url)
    }

    func paneTabsRequestsHistoryRetry(_ tabs: PaneTabs) { historyRetries += 1 }
}

private final class Weak<Object: AnyObject> {
    weak var object: Object?
    init(_ object: Object?) { self.object = object }
}

/// Tab của một khung với WebKit thật và trang cục bộ (không cần Internet). Mỗi test dùng UUID hồ sơ
/// và thư mục thư viện mới, dọn sạch khi kết thúc.
@MainActor
final class PaneTabsTests: XCTestCase {
    private static let cookieName = "duobrowse_tab"
    private static let cookieDomain = "tabs.duobrowse.test"

    private var root: URL!
    private var profiles: [UUID] = []
    private var delegates: [RecordingTabsDelegate] = []

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "DuoBrowseTests-tabs-\(UUID().uuidString)", directoryHint: .isDirectory)
        profiles = []
        delegates = []
    }

    override func tearDown() async throws {
        delegates = []
        try? FileManager.default.removeItem(at: root)
        for profile in profiles {
            _ = await WebsiteDataCleaner.clear(profileID: profile, attempts: 2)
        }
    }

    private func makeTabs(_ pane: SessionID = .a) async -> (PaneTabs, RecordingTabsDelegate) {
        let profile = UUID()
        profiles.append(profile)
        let library = ProfileLibrary(profileID: profile, rootDirectory: root)
        await library.load()
        var classifier = AddressClassifier()
        classifier.internalSchemes = [TestPages.scheme]
        let tabs = PaneTabs(pane: pane, profileID: profile, library: library, classifier: classifier,
                            factory: WebViewFactory(servesTestPages: true))
        let delegate = RecordingTabsDelegate()
        tabs.delegate = delegate
        delegates.append(delegate)
        return (tabs, delegate)
    }

    /// WebKit chỉ chạy trang ở mức ưu tiên bình thường khi web view nằm trong một window. Việc gắn
    /// vào window ở đây không đổi tab nào là tab đang hiển thị của `PaneTabs`.
    private func attach(_ session: BrowserSession) {
        guard let webView = session.webView else { return }
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first
        webView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        window?.addSubview(webView)
        addTeardownBlock { @MainActor [weak webView] in webView?.removeFromSuperview() }
    }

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

    private func load(_ url: URL, in session: BrowserSession) async {
        attach(session)
        session.open(url)
        await waitUntil("tải \(url.path())") { session.state.url == url && !session.state.isLoading }
    }

    /// Mã `DOC-P…` đổi mỗi lần trang được tải mới: giữ nguyên nghĩa là không tải lại.
    private func documentCode(_ session: BrowserSession) async throws -> String? {
        let webView = try XCTUnwrap(session.webView)
        return try await webView.evaluateJavaScript("document.getElementById('code').textContent") as? String
    }

    private func makeCookie(_ value: String) throws -> HTTPCookie {
        try XCTUnwrap(HTTPCookie(properties: [
            .name: Self.cookieName, .value: value, .domain: Self.cookieDomain, .path: "/", .secure: "TRUE",
            .expires: Date().addingTimeInterval(3600),
        ]))
    }

    private func cookieValues(_ store: WKWebsiteDataStore) async -> [String] {
        await store.httpCookieStore.allCookies()
            .filter { $0.name == Self.cookieName && $0.domain.hasSuffix(Self.cookieDomain) }
            .map(\.value)
    }

    // MARK: Tab và chuyển tab

    func testEachPaneStartsWithOneBlankNormalTabWithoutLoading() async {
        let (tabs, _) = await makeTabs()
        XCTAssertEqual(tabs.count(in: .normal), 1)
        XCTAssertEqual(tabs.count(in: .private), 0)
        XCTAssertTrue(tabs.current.state.showsStartPage)
        XCTAssertNil(tabs.current.webView?.url, "Tab trống không gửi yêu cầu mạng")
        XCTAssertFalse(tabs.current.state.isLoading)
        XCTAssertEqual(tabs.current.webView?.configuration.websiteDataStore.identifier, tabs.profileID)
    }

    func testSwitchingTabsKeepsEachPageBackForwardAndDraftWithoutReloading() async throws {
        let (tabs, delegate) = await makeTabs()
        let first = tabs.current
        await load(TestPages.first, in: first)
        await load(TestPages.second, in: first)
        let firstCode = try await documentCode(first)
        let firstWebView = first.webView

        let second = tabs.newTab(in: .normal)
        XCTAssertTrue(tabs.current === second)
        XCTAssertTrue(second.state.showsStartPage)
        await load(TestPages.first, in: second)
        second.addressDraft = "nhap-tab-2"
        XCTAssertFalse(second.state.canGoBack, "Quay lại/Tiến riêng từng tab")

        let changesBefore = delegate.currentTabChanges
        tabs.select(first.tabID)
        XCTAssertEqual(delegate.currentTabChanges, changesBefore + 1)
        XCTAssertTrue(tabs.current === first)
        XCTAssertTrue(first.webView === firstWebView, "Không tạo lại web view khi đổi tab")
        XCTAssertEqual(first.state.url, TestPages.second)
        XCTAssertTrue(first.state.canGoBack)
        let codeAfterSwitch = try await documentCode(first)
        XCTAssertEqual(codeAfterSwitch, firstCode, "Đổi tab không tải lại trang")

        tabs.select(second.tabID)
        XCTAssertEqual(second.addressDraft, "nhap-tab-2", "Bản nháp ở lại trong RAM của đúng tab")
    }

    func testBackgroundTabCallbacksNeverReachTheUI() async throws {
        let (tabs, delegate) = await makeTabs()
        let background = tabs.current
        attach(background)
        background.open(TestPages.slow)
        await waitUntil("bắt đầu tải chậm") { background.state.isLoading }

        let foreground = tabs.newTab(in: .normal)
        await load(TestPages.first, in: foreground)
        delegate.stateChanges = []
        await waitUntil(timeout: 15, "tab nền tải xong") {
            background.state.url == TestPages.slow && !background.state.isLoading
        }
        XCTAssertFalse(delegate.stateChanges.contains(background.tabID), "Tab nền không vẽ lên giao diện")
        XCTAssertTrue(tabs.current === foreground)
        XCTAssertEqual(foreground.state.url, TestPages.first)

        // Hộp thoại của tab nền: không trình bày, trả kết quả mặc định đúng một lần.
        let webView = try XCTUnwrap(background.webView)
        let answer = try await webView.evaluateJavaScript("confirm('Tab nền?')") as? Bool
        XCTAssertEqual(answer, false)
        XCTAssertTrue(delegate.presented.isEmpty)
        XCTAssertEqual(background.pendingDialogCount, 0)

        // Mở bên ngoài từ tab nền bị bỏ qua.
        tabs.browserSession(background, openExternally: try XCTUnwrap(URL(string: "https://duobrowse.test/")))
        XCTAssertTrue(delegate.externalOpens.isEmpty)
    }

    func testClosingATabWithAnOpenDialogFinishesItOnce() async throws {
        let (tabs, delegate) = await makeTabs()
        let session = tabs.current
        await load(TestPages.first, in: session)
        let other = tabs.newTab(in: .normal)
        tabs.select(session.tabID)

        let webView = try XCTUnwrap(session.webView)
        let answer = Task { @MainActor in try await webView.evaluateJavaScript("confirm('Đóng tab?')") as? Bool }
        await waitUntil("hộp thoại hiện ở tab đang xem") { session.pendingDialogCount == 1 }
        XCTAssertEqual(delegate.presented, [session.tabID])

        tabs.close(session.tabID)
        XCTAssertEqual(session.pendingDialogCount, 0)
        let result = try await answer.value
        XCTAssertEqual(result, false, "Đóng tab trả Hủy cho trang đúng một lần")
        XCTAssertTrue(tabs.current === other, "Đóng tab đang xem chọn tab kế bên")
        XCTAssertTrue(session.isClosed)
    }

    func testClosingABackgroundTabWhileItLoadsKeepsTheSelection() async {
        let (tabs, delegate) = await makeTabs()
        let loading = tabs.current
        attach(loading)
        loading.open(TestPages.slow)
        let current = tabs.newTab(in: .normal)
        let changes = delegate.currentTabChanges
        tabs.close(loading.tabID)
        XCTAssertTrue(loading.isClosed)
        XCTAssertNil(loading.webView)
        XCTAssertTrue(tabs.current === current)
        XCTAssertEqual(delegate.currentTabChanges, changes, "Đóng tab nền không đổi tab đang xem")
    }

    func testClosingTheLastPrivateTabReturnsToThePreviousNormalTab() async {
        let (tabs, _) = await makeTabs()
        let normal = tabs.current
        _ = tabs.newTab(in: .normal)
        tabs.select(normal.tabID)
        let privateTab = tabs.newTab(in: .private)
        XCTAssertTrue(privateTab.isPrivate)
        XCTAssertEqual(tabs.currentGroup, .private)
        tabs.close(privateTab.tabID)
        XCTAssertFalse(tabs.hasPrivateSession)
        XCTAssertNil(tabs.privateDataStoreIfOpen)
        XCTAssertTrue(tabs.current === normal)
        XCTAssertFalse(tabs.show(.private), "Nhóm riêng tư trống")
    }

    func testContentProcessTerminationIsReportedInTheRightTabOnly() async throws {
        let (tabs, delegate) = await makeTabs()
        let background = tabs.current
        await load(TestPages.first, in: background)
        let foreground = tabs.newTab(in: .normal)
        delegate.stateChanges = []

        background.webViewWebContentProcessDidTerminate(try XCTUnwrap(background.webView))
        XCTAssertEqual(background.state.issue?.action, .retry(TestPages.first))
        XCTAssertNil(foreground.state.issue)
        XCTAssertFalse(delegate.stateChanges.contains(background.tabID))

        tabs.releaseAuxiliaryResources()
        XCTAssertEqual(tabs.count(in: .normal), 2, "Cảnh báo bộ nhớ không đóng tab")
    }

    func testHistoryRetryNoticeOffersRetryOnlyFromTheCurrentTab() async {
        let (tabs, delegate) = await makeTabs()
        let background = tabs.current
        let foreground = tabs.newTab(in: .normal)
        for session in [background, foreground] { session.show(.historyNotCleared(pane: .a)) }
        XCTAssertEqual(foreground.state.issue?.action, .retryClearingHistory, "Thông báo luôn có nút Thử lại")

        background.performIssueAction()
        XCTAssertEqual(delegate.historyRetries, 0, "Tab nền không kích hoạt thử lại")
        foreground.performIssueAction()
        XCTAssertEqual(delegate.historyRetries, 1)
        XCTAssertNil(foreground.state.issue, "Bấm Thử lại thì thông báo cũ được gỡ")
    }

    // MARK: QA03-03: bốn kho dữ liệu

    func testPrivateTabsShareOneStorePerPaneAndAllFourStoresStayIsolated() async throws {
        let (tabsA, _) = await makeTabs(.a)
        let (tabsB, _) = await makeTabs(.b)
        let privateA1 = tabsA.newTab(in: .private)
        let privateA2 = tabsA.newTab(in: .private)
        let privateB = tabsB.newTab(in: .private)

        let storeA = WKWebsiteDataStore(forIdentifier: tabsA.profileID)
        let storeB = WKWebsiteDataStore(forIdentifier: tabsB.profileID)
        let oldPrivateStoreA = try XCTUnwrap(privateA1.webView?.configuration.websiteDataStore)
        let privateStoreB = try XCTUnwrap(privateB.webView?.configuration.websiteDataStore)
        XCTAssertTrue(privateA2.webView?.configuration.websiteDataStore === oldPrivateStoreA, "Chung kho trong nhóm")
        XCTAssertTrue(tabsA.privateDataStoreIfOpen === oldPrivateStoreA)
        XCTAssertFalse(oldPrivateStoreA === privateStoreB)
        XCTAssertFalse(oldPrivateStoreA.isPersistent)
        XCTAssertFalse(privateStoreB.isPersistent)

        // Cùng tên, domain, path ở cả bốn kho.
        await storeA.httpCookieStore.setCookie(try makeCookie("thuong-A"))
        await storeB.httpCookieStore.setCookie(try makeCookie("thuong-B"))
        await oldPrivateStoreA.httpCookieStore.setCookie(try makeCookie("rieng-A"))
        await privateStoreB.httpCookieStore.setCookie(try makeCookie("rieng-B"))

        let sharedInGroup = await cookieValues(try XCTUnwrap(privateA2.webView?.configuration.websiteDataStore))
        XCTAssertEqual(sharedInGroup, ["rieng-A"], "Tab riêng tư thứ hai thấy cookie của tab thứ nhất")
        let normalA = await cookieValues(storeA)
        let normalB = await cookieValues(storeB)
        let privateBValues = await cookieValues(privateStoreB)
        XCTAssertEqual(normalA, ["thuong-A"])
        XCTAssertEqual(normalB, ["thuong-B"])
        XCTAssertEqual(privateBValues, ["rieng-B"])

        // Đóng tab riêng tư cuối cùng của A rồi mở lại: phiên mới, không còn cookie cũ.
        tabsA.close(privateA1.tabID)
        XCTAssertNotNil(tabsA.privateDataStoreIfOpen, "Còn một tab riêng tư thì phiên vẫn còn")
        tabsA.close(privateA2.tabID)
        XCTAssertNil(tabsA.privateDataStoreIfOpen)
        let reopened = tabsA.newTab(in: .private)
        let newPrivateStoreA = try XCTUnwrap(reopened.webView?.configuration.websiteDataStore)
        XCTAssertFalse(newPrivateStoreA === oldPrivateStoreA)
        let reopenedValues = await cookieValues(newPrivateStoreA)
        XCTAssertEqual(reopenedValues, [], "Cookie riêng tư cũ của A đã mất")

        let normalAAfter = await cookieValues(storeA)
        let normalBAfter = await cookieValues(storeB)
        let privateBAfter = await cookieValues(privateStoreB)
        XCTAssertEqual(normalAAfter, ["thuong-A"])
        XCTAssertEqual(normalBAfter, ["thuong-B"])
        XCTAssertEqual(privateBAfter, ["rieng-B"])
    }

    // MARK: QA03-07: xóa dữ liệu khung A

    func testClearingPaneAClosesEveryTabKeepsBookmarksAndLeavesPaneBUntouched() async throws {
        let (tabsA, delegateA) = await makeTabs(.a)
        let (tabsB, delegateB) = await makeTabs(.b)
        let libraryA = tabsA.library

        let a1 = tabsA.current
        await load(TestPages.first, in: a1)
        let a2 = tabsA.newTab(in: .normal)
        attach(a2)
        a2.open(TestPages.slow)
        await waitUntil("A2 đang tải") { a2.state.isLoading }
        let a3 = tabsA.newTab(in: .private)
        await load(TestPages.second, in: a3)
        let page = try XCTUnwrap(URL(string: "https://duobrowse.test/bai?id=1"))
        XCTAssertNotNil(libraryA.saveBookmark(title: "Giữ lại", url: page))
        libraryA.setHistoryRecording(true)
        a1.simulateCompletedNavigation(CompletedNavigation(
            url: page, title: "Bài", statusCode: 200, isFormSubmission: false, historyToken: libraryA.historyToken
        ))
        XCTAssertEqual(libraryA.history.entries.count, 1)
        await WKWebsiteDataStore(forIdentifier: tabsA.profileID).httpCookieStore.setCookie(try makeCookie("A"))

        let b1 = tabsB.current
        await load(TestPages.first, in: b1)
        b1.addressDraft = "nhap-B"
        let codeB = try await documentCode(b1)
        let storeB = WKWebsiteDataStore(forIdentifier: tabsB.profileID)
        await storeB.httpCookieStore.setCookie(try makeCookie("B"))
        let changesB = delegateB.currentTabChanges

        let result = await tabsA.clearAllData()
        XCTAssertEqual(result?.historyCleared, true)
        XCTAssertEqual(delegateA.clearingStarted, 1)
        XCTAssertFalse(tabsA.isClearingData)
        XCTAssertEqual(tabsA.count(in: .normal), 1)
        XCTAssertEqual(tabsA.count(in: .private), 0)
        XCTAssertNil(tabsA.privateDataStoreIfOpen)
        XCTAssertTrue(tabsA.current.state.showsStartPage)
        XCTAssertNil(tabsA.current.webView?.url)
        XCTAssertTrue(a1.isClosed && a2.isClosed && a3.isClosed)
        XCTAssertEqual(libraryA.bookmarks.items.map(\.title), ["Giữ lại"], "Dấu trang được giữ")
        XCTAssertTrue(libraryA.history.entries.isEmpty)
        let cookiesA = await cookieValues(WKWebsiteDataStore(forIdentifier: tabsA.profileID))
        XCTAssertEqual(cookiesA, [])

        XCTAssertTrue(tabsB.current === b1)
        XCTAssertEqual(delegateB.currentTabChanges, changesB)
        XCTAssertEqual(b1.addressDraft, "nhap-B")
        XCTAssertEqual(b1.state.url, TestPages.first)
        let codeBAfter = try await documentCode(b1)
        XCTAssertEqual(codeBAfter, codeB, "Trang của B không bị tải lại")
        let cookiesB = await cookieValues(storeB)
        XCTAssertEqual(cookiesB, ["B"])
    }

    // MARK: QA03-08: giải phóng sau 20 vòng

    func testTwentyOpenSwitchCloseCyclesReleaseSessionsAndWebViews() async throws {
        let (tabs, delegate) = await makeTabs()
        let home = tabs.current
        var sessions: [Weak<BrowserSession>] = []
        var webViews: [Weak<WKWebView>] = []
        for cycle in 0..<20 {
            let session = tabs.newTab(in: cycle.isMultiple(of: 2) ? .normal : .private)
            sessions.append(Weak(session))
            webViews.append(Weak(session.webView))
            if cycle.isMultiple(of: 5) {
                await load(TestPages.first, in: session)
            }
            tabs.select(home.tabID)
            tabs.select(session.tabID)
            switch cycle {
            case 7:
                // Đóng khi trang còn đang tải (trang chậm giữ yêu cầu 3 giây).
                attach(session)
                session.open(TestPages.slow)
                await waitUntil("tab đang tải trang chậm") { session.state.isLoading }
                tabs.close(session.tabID)
            case 12:
                // Đóng khi trang đang mở hộp xác nhận: hộp thoại kết thúc đúng một lần với Hủy.
                await load(TestPages.first, in: session)
                let webView = try XCTUnwrap(session.webView)
                let answer = Task { @MainActor in try await webView.evaluateJavaScript("confirm('Đóng tab?')") as? Bool }
                await waitUntil("hộp thoại hiện") { session.pendingDialogCount == 1 }
                XCTAssertEqual(delegate.presented.last, session.tabID)
                tabs.close(session.tabID)
                let result = try await answer.value
                XCTAssertEqual(result, false)
            default:
                tabs.close(session.tabID)
            }
            session.webView?.removeFromSuperview()
        }
        XCTAssertEqual(tabs.collection.allTabs, [home.tabID])
        XCTAssertNil(tabs.privateDataStoreIfOpen)
        await waitUntil("giải phóng 20 tab") {
            sessions.allSatisfy { $0.object == nil } && webViews.allSatisfy { $0.object == nil }
        }
    }

    // MARK: Cặp website (04)

    private let mapping = PairAddressMapping(mapsTestPages: true)

    private func pairAddress(_ page: URL) throws -> URL {
        try XCTUnwrap(TestPages.pairAddress(forPage: page))
    }

    func testConfirmedAddressFollowsSuccessfulLoadsSameDocumentChangesAndClearsOnFailure() async throws {
        let (tabs, _) = await makeTabs()
        let session = tabs.current
        XCTAssertNil(session.confirmedURL)
        XCTAssertTrue(session.isCleanStart)

        await load(TestPages.first, in: session)
        XCTAssertEqual(session.confirmedURL, TestPages.first)
        XCTAssertFalse(session.isCleanStart)
        XCTAssertEqual(tabs.pairSnapshot(mapping: mapping).current.confirmedURL, try pairAddress(TestPages.first))

        // Đổi fragment trong cùng tài liệu: đi theo địa chỉ mới, không giữ địa chỉ cũ.
        let webView = try XCTUnwrap(session.webView)
        _ = try await webView.evaluateJavaScript("location.hash = 'muc-3'; 1")
        await waitUntil("đổi fragment") { session.confirmedURL?.fragment() == "muc-3" }
        XCTAssertEqual(session.confirmedURL?.path(), "/page1")
        _ = try await webView.evaluateJavaScript("history.pushState(null, '', '/page1-moi'); 1")
        await waitUntil("pushState") { session.confirmedURL?.path() == "/page1-moi" }

        // Tải lỗi: không còn trang xác nhận, không lấy lại địa chỉ cũ.
        session.open(TestPages.failing)
        await waitUntil("tải lỗi") { session.state.issue != nil && !session.state.isLoading }
        XCTAssertNil(session.confirmedURL)
        XCTAssertEqual(tabs.pairSnapshot(mapping: mapping).current.phase, .unconfirmed)
    }

    func testOpeningAPairStepReusesACleanTabKeepsADraftedTabAndNeverReloadsTheSamePage() async throws {
        let (tabs, _) = await makeTabs()
        let pairID = UUID()
        let target = try pairAddress(TestPages.first)
        let clean = tabs.current
        attach(clean)

        var step = PairOpenPlanner.step(toward: target, pairID: pairID, in: tabs.pairSnapshot(mapping: mapping))
        XCTAssertEqual(step, .load(clean.tabID, target))
        tabs.performPairStep(step, pairID: pairID, mapping: mapping)
        await waitUntil("tải trang của cặp") { clean.confirmedURL == TestPages.first }
        XCTAssertEqual(tabs.count(in: .normal), 1, "Tab trống sạch được dùng lại")
        let code = try await documentCode(clean)

        // Mở lại đúng cặp khi trang đã hiển thị: giữ nguyên, không tải lại.
        step = PairOpenPlanner.step(toward: target, pairID: pairID, in: tabs.pairSnapshot(mapping: mapping))
        XCTAssertEqual(step, .keep(clean.tabID))
        tabs.performPairStep(step, pairID: pairID, mapping: mapping)
        let codeAfter = try await documentCode(clean)
        XCTAssertEqual(codeAfter, code)

        // Tab đang gõ dở ở trang khác: mở tab thường mới, giữ nguyên tab cũ và bản nháp.
        await load(TestPages.second, in: clean)
        clean.addressDraft = "dang go do"
        step = PairOpenPlanner.step(toward: target, pairID: pairID, in: tabs.pairSnapshot(mapping: mapping))
        XCTAssertEqual(step, .newTab(target))
        tabs.performPairStep(step, pairID: pairID, mapping: mapping)
        XCTAssertEqual(tabs.count(in: .normal), 2)
        XCTAssertEqual(clean.addressDraft, "dang go do")
        XCTAssertEqual(clean.state.url, TestPages.second)
        let opened = tabs.current
        XCTAssertFalse(opened === clean)
        attach(opened)
        await waitUntil("tab mới tải xong") { opened.confirmedURL == TestPages.first }

        // Chọn lại tab cũ của cặp khi đang xem tab khác: chỉ chọn, không tải lại, không thêm tab.
        tabs.select(clean.tabID)
        let openedCode = try await documentCode(opened)
        step = PairOpenPlanner.step(toward: target, pairID: pairID, in: tabs.pairSnapshot(mapping: mapping))
        XCTAssertEqual(step, .select(opened.tabID))
        tabs.performPairStep(step, pairID: pairID, mapping: mapping)
        XCTAssertTrue(tabs.current === opened)
        XCTAssertEqual(tabs.count(in: .normal), 2)
        let openedCodeAfter = try await documentCode(opened)
        XCTAssertEqual(openedCodeAfter, openedCode)
    }

    func testAFailedPairPageIsRetriedOnlyInItsOwnTabAndUserNavigationEndsTheLanding() async throws {
        let (tabs, _) = await makeTabs()
        let pairID = UUID()
        let failing = try pairAddress(TestPages.failing)
        let session = tabs.current
        attach(session)
        tabs.performPairStep(.load(session.tabID, failing), pairID: pairID, mapping: mapping)
        await waitUntil("trang của cặp lỗi") { session.pairLanding?.status == .failed }
        XCTAssertNotNil(session.state.issue, "Lỗi hiện ngay trong tab đó")
        XCTAssertEqual(PairOpenPlanner.step(toward: failing, pairID: pairID, in: tabs.pairSnapshot(mapping: mapping)),
                       .load(session.tabID, failing))

        // Đang gõ dở địa chỉ trong tab lỗi: giữ chữ đang gõ, mở tab mới.
        session.addressDraft = "dia chi dang go"
        XCTAssertEqual(PairOpenPlanner.step(toward: failing, pairID: pairID, in: tabs.pairSnapshot(mapping: mapping)),
                       .newTab(failing))
        session.addressDraft = nil

        // Người dùng tự đi trang khác: tab không còn thuộc cặp.
        await load(TestPages.second, in: session)
        XCTAssertNil(session.pairLanding)
        XCTAssertEqual(PairOpenPlanner.step(toward: failing, pairID: pairID, in: tabs.pairSnapshot(mapping: mapping)),
                       .newTab(failing))
    }

    func testAProcessCrashMarksThePairFailedOnlyWhileTheTabStillShowsItsPage() async throws {
        let (tabs, _) = await makeTabs()
        let pairID = UUID()
        let target = try pairAddress(TestPages.first)
        func landed(_ session: BrowserSession) -> Bool {
            if case .landed = session.pairLanding?.status { true } else { false }
        }

        // Tiến trình dừng khi vẫn ở trang của cặp: lượt mở lỗi, chỉ tải lại chính tab đó.
        let onPage = tabs.current
        attach(onPage)
        tabs.performPairStep(.load(onPage.tabID, target), pairID: pairID, mapping: mapping)
        await waitUntil("tải trang của cặp") { landed(onPage) }
        onPage.webViewWebContentProcessDidTerminate(try XCTUnwrap(onPage.webView))
        XCTAssertEqual(onPage.pairLanding?.status, .failed)
        XCTAssertEqual(PairOpenPlanner.step(toward: target, pairID: pairID, in: tabs.pairSnapshot(mapping: mapping)),
                       .load(onPage.tabID, target))

        // Đã rời trang của cặp trong cùng tài liệu rồi tiến trình mới dừng: tab không còn thuộc cặp.
        let left = tabs.newTab(in: .normal)
        attach(left)
        tabs.performPairStep(.load(left.tabID, target), pairID: pairID, mapping: mapping)
        await waitUntil("tải trang của cặp ở tab mới") { landed(left) }
        _ = try await XCTUnwrap(left.webView).evaluateJavaScript("location.hash = 'muc-2'; 1")
        await waitUntil("đổi fragment") { left.confirmedURL?.fragment() == "muc-2" }
        left.webViewWebContentProcessDidTerminate(try XCTUnwrap(left.webView))
        XCTAssertNil(left.pairLanding)
        XCTAssertEqual(PairOpenPlanner.step(toward: target, pairID: pairID, in: tabs.pairSnapshot(mapping: mapping)),
                       .newTab(target))
    }

    func testABlockedPairAddressIsReportedInTheTabWithoutLoading() async throws {
        let (tabs, _) = await makeTabs()
        let session = tabs.current
        // Địa chỉ không qua được AddressClassifier: báo ngay trong tab, không tải.
        let blocked = try XCTUnwrap(URL(string: "javascript:alert(1)"))
        session.open(blocked, forPair: UUID(), requested: blocked)
        XCTAssertNotNil(session.state.issue)
        XCTAssertNil(session.pairLanding)
        XCTAssertFalse(session.state.isLoading)
    }
}
