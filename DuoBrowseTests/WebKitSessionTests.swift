import WebKit
import XCTest
@testable import DuoBrowse

/// Test WebKit dùng kho dữ liệu thử nghiệm với UUID mới, tách khỏi hồ sơ người dùng,
/// và dọn sạch sau khi chạy.
final class WebKitSessionTests: XCTestCase {
    private static let cookieName = "duobrowse_session"
    private static let cookieDomain = "isolation.duobrowse.test"

    /// Đăng ký xóa hẳn kho thử nghiệm khi test kết thúc.
    private func removeStoresAfterTest(_ identifiers: UUID...) {
        addTeardownBlock { @MainActor in
            for identifier in identifiers {
                _ = await WebsiteDataCleaner.clear(profileID: identifier, attempts: 2)
            }
        }
    }

    @MainActor
    private func waitUntil(
        timeout: TimeInterval = 10, _ message: String,
        file: StaticString = #filePath, line: UInt = #line,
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

    private func makeCookie(value: String) throws -> HTTPCookie {
        try XCTUnwrap(HTTPCookie(properties: [
            .name: Self.cookieName,
            .value: value,
            .domain: Self.cookieDomain,
            .path: "/",
            .secure: "TRUE",
            .expires: Date().addingTimeInterval(3600),
        ]))
    }

    @MainActor
    private func cookieValues(in store: WKWebsiteDataStore) async -> [String] {
        await store.httpCookieStore.allCookies()
            .filter { $0.name == Self.cookieName && $0.domain.hasSuffix(Self.cookieDomain) }
            .map(\.value)
    }

    // MARK: Cookie cùng tên, domain, path ở hai kho

    @MainActor
    func testSameCookieIsIsolatedPerProfileAndClearingAKeepsB() async throws {
        let idA = UUID()
        let idB = UUID()
        removeStoresAfterTest(idA, idB)

        var storeA: WKWebsiteDataStore? = WKWebsiteDataStore(forIdentifier: idA)
        let storeB = WKWebsiteDataStore(forIdentifier: idB)
        XCTAssertEqual(storeA?.identifier, idA)
        XCTAssertTrue(storeA?.isPersistent == true)
        XCTAssertFalse(storeA === WKWebsiteDataStore.default())

        await storeA?.httpCookieStore.setCookie(try makeCookie(value: "gia-tri-A"))
        await storeB.httpCookieStore.setCookie(try makeCookie(value: "gia-tri-B"))

        let valuesA = await cookieValues(in: try XCTUnwrap(storeA))
        let valuesB = await cookieValues(in: storeB)
        XCTAssertEqual(valuesA, ["gia-tri-A"])
        XCTAssertEqual(valuesB, ["gia-tri-B"])

        // Dùng đúng đường xóa của app: thả mọi tham chiếu tới kho A rồi xóa.
        storeA = nil
        let outcome = await WebsiteDataCleaner.clear(profileID: idA)
        XCTContext.runActivity(named: "Kết quả xóa kho A: \(outcome)") { _ in }

        let reopenedA = WKWebsiteDataStore(forIdentifier: idA)
        let valuesAfterClearA = await cookieValues(in: reopenedA)
        let valuesAfterClearB = await cookieValues(in: storeB)
        XCTAssertEqual(valuesAfterClearA, [], "Cookie của A phải bị xóa")
        XCTAssertEqual(valuesAfterClearB, ["gia-tri-B"], "Xóa A không được chạm tới B")
    }

    @MainActor
    func testFactorySetsProfileStoreBeforeCreatingWebView() {
        let id = UUID()
        removeStoresAfterTest(id)
        let webView = WebViewFactory(profileID: id, servesTestPages: false).makeWebView(for: .b)
        let configuration = webView.configuration
        XCTAssertEqual(configuration.websiteDataStore.identifier, id)
        XCTAssertTrue(configuration.websiteDataStore.isPersistent)
        XCTAssertTrue(configuration.allowsInlineMediaPlayback)
        XCTAssertEqual(configuration.mediaTypesRequiringUserActionForPlayback, .audio)
        XCTAssertFalse(configuration.preferences.javaScriptCanOpenWindowsAutomatically)
        XCTAssertNil(configuration.urlSchemeHandler(forURLScheme: TestPages.scheme))
        XCTAssertEqual(webView.accessibilityIdentifier, "webView.B")
    }

    // MARK: Phiên duyệt với trang cục bộ (không cần Internet)

    @MainActor
    private func makeTestSession(_ id: SessionID = .a) -> BrowserSession {
        let profile = UUID()
        removeStoresAfterTest(profile)
        var classifier = AddressClassifier()
        classifier.internalSchemes = [TestPages.scheme]
        let session = BrowserSession(id: id, classifier: classifier,
                                     factory: WebViewFactory(profileID: profile, servesTestPages: true))
        attachToWindow(session.webView)
        return session
    }

    /// WebKit chỉ giữ tiến trình WebContent chạy ưu tiên khi web view nằm trong một window.
    @MainActor
    private func attachToWindow(_ webView: WKWebView?) {
        guard let webView else { return }
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.windows.first }
            .first
        XCTAssertNotNil(window, "App host phải có window để chạy test WebKit")
        webView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        window?.addSubview(webView)
        addTeardownBlock { @MainActor [weak webView] in webView?.removeFromSuperview() }
    }

    @MainActor
    func testSessionTracksNavigationHistoryAndClearsItWithData() async {
        let session = makeTestSession()
        XCTAssertTrue(session.state.showsStartPage)

        session.submitAddress(TestPages.first.absoluteString)
        await waitUntil("tải trang 1") {
            session.state.url == TestPages.first && !session.state.isLoading && !session.state.showsStartPage
        }
        XCTAssertFalse(session.state.canGoBack)

        session.open(TestPages.second)
        await waitUntil("tải trang 2") { session.state.url == TestPages.second && !session.state.isLoading }
        XCTAssertTrue(session.state.canGoBack)

        session.goBack()
        await waitUntil("quay lại trang 1") { session.state.url == TestPages.first && session.state.canGoForward }

        let oldWebView = session.webView
        await session.clearWebsiteData()
        XCTAssertNotNil(session.webView)
        XCTAssertFalse(session.webView === oldWebView, "Web view phải được tạo lại sau khi xóa dữ liệu")
        XCTAssertTrue(session.state.showsStartPage)
        XCTAssertFalse(session.state.canGoBack)
        XCTAssertFalse(session.state.canGoForward)
        XCTAssertNil(session.state.url)
        XCTAssertFalse(session.state.isClearingData)
    }

    @MainActor
    func testRetryAfterContentProcessTerminationReopensLastPage() async throws {
        let session = makeTestSession()
        session.open(TestPages.first)
        await waitUntil("tải trang 1") { session.state.url == TestPages.first && !session.state.isLoading }

        session.webViewWebContentProcessDidTerminate(try XCTUnwrap(session.webView))
        XCTAssertEqual(session.state.issue?.title, "Trang đã dừng")
        XCTAssertEqual(session.state.issue?.action, .retry(TestPages.first), "Thử lại phải mở lại địa chỉ cuối cùng")

        session.performIssueAction()
        await waitUntil("mở lại trang 1 sau khi tiến trình dừng") {
            session.state.issue == nil && session.state.url == TestPages.first && !session.state.isLoading
        }
    }

    @MainActor
    func testRejectedAddressKeepsDraftAndDoesNotLoad() {
        let session = makeTestSession()
        session.addressDraft = "javascript:alert(1)"
        let result = session.submitAddress("javascript:alert(1)")
        XCTAssertEqual(result, .rejected(.blockedScheme("javascript")))
        XCTAssertEqual(session.addressDraft, "javascript:alert(1)")
        XCTAssertEqual(session.state.issue?.title, "Địa chỉ bị chặn")
        XCTAssertNil(session.webView?.url)
        XCTAssertFalse(session.state.isLoading)
    }

    // MARK: Rò rỉ đối tượng

    @MainActor
    func testSessionAndWebViewAreReleased() async {
        weak var weakSession: BrowserSession?
        weak var weakWebView: WKWebView?
        do {
            let session = makeTestSession(.b)
            session.submitAddress(TestPages.first.absoluteString)
            await waitUntil("tải trang 1") { session.state.url == TestPages.first && !session.state.isLoading }
            weakSession = session
            weakWebView = session.webView
            session.webView?.removeFromSuperview()
        }
        await waitUntil("giải phóng phiên và web view") { weakSession == nil && weakWebView == nil }
        XCTAssertNil(weakSession, "BrowserSession bị giữ lại (retain cycle?)")
        XCTAssertNil(weakWebView, "WKWebView bị giữ lại sau khi phiên được giải phóng")
    }
}
