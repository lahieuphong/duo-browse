import os
import UIKit
import WebKit

@MainActor
protocol BrowserSessionDelegate: AnyObject {
    func browserSessionDidChangeState(_ session: BrowserSession)
    /// Phiên vừa gắn một web view mới (lúc tạo hoặc sau khi xóa dữ liệu).
    func browserSession(_ session: BrowserSession, didInstall webView: WKWebView)
    /// Trả về `false` nếu không trình bày được lúc này; phiên sẽ tự hoàn tất callback của WebKit.
    func browserSession(_ session: BrowserSession, present viewController: UIViewController) -> Bool
    /// Người dùng chủ động chọn mở một địa chỉ HTTPS bên ngoài app.
    func browserSession(_ session: BrowserSession, openExternally url: URL)
}

/// Một phiên duyệt độc lập.
///
/// Mỗi phiên sở hữu một WKWebView, một WKWebViewConfiguration, một kho dữ liệu theo UUID,
/// delegate điều hướng/UI và trạng thái riêng (địa chỉ, bản nháp, tiến độ, lỗi, lịch sử).
/// Phiên không biết mình đang ở trên hay dưới; vị trí do `SplitArrangement` quyết định.
@MainActor
final class BrowserSession: NSObject {
    let id: SessionID
    var profileID: UUID { factory.profileID }
    weak var delegate: (any BrowserSessionDelegate)?

    /// `nil` chỉ trong lúc đang xóa dữ liệu hồ sơ.
    private(set) var webView: WKWebView?

    private(set) var state = BrowserState() {
        didSet {
            guard state != oldValue else { return }
            delegate?.browserSessionDidChangeState(self)
        }
    }

    /// Bản nháp ô địa chỉ. Chỉ nằm trong bộ nhớ và không bị điều hướng hay redirect ghi đè.
    var addressDraft: String?

    private let classifier: AddressClassifier
    private let factory: WebViewFactory
    private var observations: [NSKeyValueObservation] = []
    /// Điều hướng khung chính đang chờ có phải gửi biểu mẫu POST không.
    private var pendingNavigationIsFormSubmission = false
    /// Trang hiện tại có phải kết quả của POST không (để Tải lại không gửi lại biểu mẫu).
    private var currentPageCameFromForm = false

    private static let logger = Logger(subsystem: "io.github.lahieuphong.DuoBrowse", category: "session")

    init(id: SessionID, classifier: AddressClassifier, factory: WebViewFactory) {
        self.id = id
        self.classifier = classifier
        self.factory = factory
        super.init()
        install(factory.makeWebView(for: id))
    }

    // MARK: Lệnh của người dùng

    /// Xử lý nội dung ô địa chỉ sau khi người dùng bấm Đi.
    @discardableResult
    func submitAddress(_ text: String) -> AddressResolution {
        let resolution = classifier.resolve(text)
        switch resolution {
        case .website(let url), .search(let url):
            addressDraft = nil
            load(url)
        case .rejected(let reason):
            state.issue = .rejected(reason)
        case .empty:
            break
        }
        return resolution
    }

    /// Mở một địa chỉ do app cung cấp (lối tắt, Thử lại, Thử HTTPS).
    func open(_ url: URL) {
        switch classifier.evaluateWebNavigation(to: url) {
        case .allow:
            addressDraft = nil
            load(url)
        case .block(let reason):
            state.issue = .rejected(reason)
        }
    }

    func goBack() {
        guard let webView, webView.canGoBack else { return }
        state.issue = nil
        webView.goBack()
    }

    func goForward() {
        guard let webView, webView.canGoForward else { return }
        state.issue = nil
        webView.goForward()
    }

    func reloadOrStop() {
        guard let webView else { return }
        if webView.isLoading {
            // Người dùng chủ động dừng: lỗi "đã hủy" sau đó sẽ không được báo.
            webView.stopLoading()
        } else {
            reload()
        }
    }

    func performIssueAction() {
        guard let action = state.issue?.action else { return }
        switch action {
        case .retry(let url), .openSecureAlternative(let url):
            open(url)
        case .openExternally(let url):
            state.issue = nil
            delegate?.browserSession(self, openExternally: url)
        }
    }

    func dismissIssue() {
        state.issue = nil
    }

    /// Xóa toàn bộ dữ liệu website của riêng hồ sơ này rồi tạo lại web view (lịch sử trống).
    func clearWebsiteData() async {
        guard !state.isClearingData else { return }
        addressDraft = nil
        pendingNavigationIsFormSubmission = false
        currentPageCameFromForm = false
        var cleared = BrowserState()
        cleared.isClearingData = true
        state = cleared

        // Dừng trang và gỡ hẳn web view cũ để không còn script nào tạo lại cookie trong lúc xóa.
        retireWebView()
        let outcome = await WebsiteDataCleaner.clear(profileID: profileID)
        Self.logger.info("Khung \(self.id.rawValue, privacy: .public): đã xóa dữ liệu hồ sơ (\(String(describing: outcome), privacy: .public))")

        install(factory.makeWebView(for: id))
        state.isClearingData = false
    }

    // MARK: Chi tiết

    private func load(_ url: URL) {
        guard let webView else { return }
        state.issue = nil
        webView.load(URLRequest(url: url))
    }

    private func reload() {
        guard let webView, let url = webView.url else {
            state.issue = nil
            return
        }
        state.issue = nil
        if currentPageCameFromForm {
            // Không tự gửi lại biểu mẫu POST: tải lại địa chỉ bằng GET.
            load(url)
        } else {
            webView.reload()
        }
    }

    private func install(_ webView: WKWebView) {
        webView.navigationDelegate = self
        webView.uiDelegate = self
        self.webView = webView
        observeState(of: webView)
        syncFromWebView()
        delegate?.browserSession(self, didInstall: webView)
    }

    private func retireWebView() {
        guard let webView else { return }
        observations.forEach { $0.invalidate() }
        observations = []
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
        self.webView = nil
    }

    private func observeState(of webView: WKWebView) {
        func observer<Value>(_ keyPath: KeyPath<WKWebView, Value>) -> NSKeyValueObservation {
            webView.observe(keyPath, options: []) { [weak self] _, _ in
                // WebKit gửi các thay đổi này trên main thread.
                MainActor.assumeIsolated { self?.syncFromWebView() }
            }
        }
        observations = [
            observer(\.url), observer(\.title), observer(\.canGoBack), observer(\.canGoForward),
            observer(\.isLoading), observer(\.estimatedProgress),
        ]
    }

    private func syncFromWebView() {
        guard let webView else { return }
        var next = state
        next.url = webView.url
        next.title = webView.title
        next.canGoBack = webView.canGoBack
        next.canGoForward = webView.canGoForward
        next.isLoading = webView.isLoading
        next.progress = webView.estimatedProgress
        state = next
    }

    private func handleNavigationFailure(_ error: any Error, in webView: WKWebView) {
        guard webView === self.webView,
              let issue = PageIssue.navigationFailure(error, wasFormSubmission: pendingNavigationIsFormSubmission)
        else { return }
        let nsError = error as NSError
        // Chỉ ghi miền và mã lỗi; không ghi URL hay nội dung trang.
        Self.logger.notice("Khung \(self.id.rawValue, privacy: .public): tải thất bại \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)")
        state.issue = issue
    }

    private func dialogTitle(for frame: WKFrameInfo) -> String {
        let host = frame.securityOrigin.host
        return host.isEmpty ? "Khung \(id.label)" : "Khung \(id.label) • \(host)"
    }

    private func presentDialog(_ alert: UIAlertController, otherwise fallback: () -> Void) {
        if delegate?.browserSession(self, present: alert) != true { fallback() }
    }

    private static func httpsURL(_ url: URL?) -> URL? {
        url?.scheme?.lowercased() == "https" ? url : nil
    }
}

// MARK: - WKNavigationDelegate

extension BrowserSession: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard webView === self.webView else {
            decisionHandler(.cancel)
            return
        }
        if navigationAction.shouldPerformDownload {
            decisionHandler(.cancel)
            state.issue = .unsupportedContent(externalURL: Self.httpsURL(navigationAction.request.url))
            return
        }
        guard let targetFrame = navigationAction.targetFrame else {
            // Yêu cầu mở cửa sổ mới: quyết định đúng một lần trong createWebViewWith.
            decisionHandler(.allow)
            return
        }
        guard targetFrame.isMainFrame else {
            // Khung con và tài nguyên con do WebKit và ATS kiểm soát.
            decisionHandler(.allow)
            return
        }
        switch classifier.evaluateWebNavigation(to: navigationAction.request.url) {
        case .allow:
            pendingNavigationIsFormSubmission = navigationAction.request.httpMethod?.uppercased() == "POST"
            decisionHandler(.allow)
        case .block(let reason):
            decisionHandler(.cancel)
            Self.logger.notice("Khung \(self.id.rawValue, privacy: .public): đã chặn một điều hướng khung chính")
            state.issue = .rejected(reason)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.isForMainFrame, !navigationResponse.canShowMIMEType {
            // Chưa có trình quản lý tải xuống.
            decisionHandler(.cancel)
            state.issue = .unsupportedContent(externalURL: Self.httpsURL(navigationResponse.response.url))
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        state.issue = nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        currentPageCameFromForm = pendingNavigationIsFormSubmission
        state.showsStartPage = false
        state.issue = nil
        syncFromWebView()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        syncFromWebView()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        handleNavigationFailure(error, in: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        handleNavigationFailure(error, in: webView)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        // Không tự tải lại để tránh vòng lặp; người dùng bấm Thử lại ở đúng khung này.
        Self.logger.error("Khung \(self.id.rawValue, privacy: .public): tiến trình WebContent đã dừng")
        state.issue = .processTerminated(lastURL: webView.url ?? state.url)
        syncFromWebView()
    }
}

// MARK: - WKUIDelegate

extension BrowserSession: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard webView === self.webView else { return nil }
        let url = navigationAction.request.url
        let isAllowed = classifier.evaluateWebNavigation(to: url) == .allow
        if navigationAction.navigationType == .linkActivated, isAllowed {
            // Liên kết target=_blank người dùng bấm: mở đúng một lần ngay trong khung nguồn.
            webView.load(navigationAction.request)
        } else {
            // Cửa sổ bật lên (thường là đăng nhập): chặn, để người dùng chủ động mở bên ngoài.
            state.issue = .popupBlocked(externalURL: isAllowed ? Self.httpsURL(url) : nil)
        }
        return nil
    }

    // Các hộp thoại JavaScript dùng biến thể async để chữ ký khớp chắc chắn với WebKit;
    // hành động mặc định (OK/Hủy) luôn được trả về đúng một lần, kể cả khi không trình bày được.

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo
    ) async {
        let alert = UIAlertController(title: dialogTitle(for: frame), message: message, preferredStyle: .alert)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in continuation.resume() })
            presentDialog(alert) { continuation.resume() }
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo
    ) async -> Bool {
        let alert = UIAlertController(title: dialogTitle(for: frame), message: message, preferredStyle: .alert)
        return await withCheckedContinuation { continuation in
            alert.addAction(UIAlertAction(title: "Hủy", style: .cancel) { _ in continuation.resume(returning: false) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in continuation.resume(returning: true) })
            presentDialog(alert) { continuation.resume(returning: false) }
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo
    ) async -> String? {
        let alert = UIAlertController(title: dialogTitle(for: frame), message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        return await withCheckedContinuation { continuation in
            alert.addAction(UIAlertAction(title: "Hủy", style: .cancel) { _ in continuation.resume(returning: nil) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
                continuation.resume(returning: alert?.textFields?.first?.text ?? "")
            })
            presentDialog(alert) { continuation.resume(returning: nil) }
        }
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        // App không khai báo quyền camera/micro và không cấp quyền thay người dùng.
        decisionHandler(.deny)
    }
}
