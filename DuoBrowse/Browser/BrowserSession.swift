import os
import UIKit
import WebKit

@MainActor
protocol BrowserSessionDelegate: AnyObject {
    func browserSessionDidChangeState(_ session: BrowserSession)
    /// Trả về `false` nếu không trình bày được lúc này (ví dụ tab đang ở nền); phiên sẽ tự hoàn tất
    /// callback của WebKit bằng hành động mặc định.
    func browserSession(_ session: BrowserSession, present viewController: UIViewController) -> Bool
    /// Người dùng chủ động chọn mở một địa chỉ HTTPS bên ngoài app.
    func browserSession(_ session: BrowserSession, openExternally url: URL)
    /// Người dùng bấm Thử lại trên thông báo “chưa xóa xong lịch sử” của tab.
    func browserSessionRequestsHistoryRetry(_ session: BrowserSession)
}

/// Một tab duyệt web.
///
/// Mỗi tab sở hữu một WKWebView (cùng cấu hình và kho dữ liệu được truyền vào trước khi tạo),
/// delegate điều hướng/UI và trạng thái riêng: địa chỉ, tiêu đề, bản nháp, tiến độ, lỗi, Quay lại/Tiến.
/// `id` là khung (A/B) chứa tab; tab không biết khung đang ở trên hay dưới.
@MainActor
final class BrowserSession: NSObject {
    /// Khung chứa tab này.
    let id: SessionID
    let tabID: TabID
    let isPrivate: Bool
    weak var delegate: (any BrowserSessionDelegate)?

    /// `nil` sau khi tab đã đóng.
    private(set) var webView: WKWebView?
    private(set) var isClosed = false

    private(set) var state = BrowserState() {
        didSet {
            guard state != oldValue else { return }
            #if DEBUG
            PerfProbe.count(.stateChange)
            if state.differsOnlyInProgress(from: oldValue) { PerfProbe.count(.progressOnlyChange) }
            #endif
            delegate?.browserSessionDidChangeState(self)
        }
    }

    /// Bản nháp ô địa chỉ. Chỉ nằm trong bộ nhớ và không bị điều hướng hay redirect ghi đè.
    var addressDraft: String?

    /// Địa chỉ của tài liệu đang hiển thị đã tải thành công (chỉ trong RAM): URL cuối sau redirect của
    /// lượt tải khung chính hoàn tất, không phải POST, mã HTTP 2xx/3xx. Đi theo đổi fragment hay
    /// `history.pushState` trong cùng tài liệu; bị bỏ khi bắt đầu tải tài liệu khác, khi tải lỗi hoặc khi
    /// tiến trình web dừng. Không dựa vào lịch sử.
    private(set) var confirmedURL: URL?

    /// Lượt mở do một cặp website khởi tạo trong tab này (chỉ trong RAM).
    struct PairLanding: Equatable, Sendable {
        enum Status: Equatable, Sendable {
            case loading
            /// Đã tải xong tại địa chỉ này (sau redirect).
            case landed(URL)
            case failed
        }

        let pairID: UUID
        /// Địa chỉ đã lưu trong cặp (trước khi ánh xạ trang thử, trước redirect).
        let requested: URL
        var status: Status
    }

    private(set) var pairLanding: PairLanding?
    private var pairNavigation: ObjectIdentifier?
    /// Lượt điều hướng khung chính bắt đầu gần nhất: lỗi muộn của lượt cũ hơn không xóa xác nhận của lượt mới.
    private var latestNavigation: ObjectIdentifier?

    /// Tab trống sạch: trang bắt đầu, không bản nháp, không đang tải, không lỗi, không có Quay lại.
    /// Thông báo “Đã xóa dữ liệu khung” trong tab trống mới không phải lỗi nên tab đó vẫn dùng lại được.
    var isCleanStart: Bool {
        guard let webView else { return false }
        let issueAllowsReuse = state.issue == nil || state.issue == .dataCleared(pane: id)
        return state.showsStartPage && (addressDraft ?? "").isEmpty && !webView.isLoading && webView.url == nil
            && issueAllowsReuse && !webView.canGoBack
    }

    private let classifier: AddressClassifier
    /// Chỉ tab thường có nơi ghi lịch sử; tab riêng tư luôn là `nil`.
    private weak var historyRecorder: (any HistoryRecording)?
    private var observations: [NSKeyValueObservation] = []
    private var tracker = NavigationTracker<ObjectIdentifier>()
    /// Điều hướng khung chính đang chờ có phải gửi biểu mẫu POST không.
    private var pendingNavigationIsFormSubmission = false
    /// Trang hiện tại có phải kết quả của POST không (để Tải lại không gửi lại biểu mẫu).
    private var currentPageCameFromForm = false
    /// Hộp thoại JavaScript đang hiện: đóng tab thì đóng hộp thoại và trả kết quả mặc định đúng một lần.
    private var activeDialogs: [ObjectIdentifier: (alert: UIAlertController, cancel: () -> Void)] = [:]

    private static let logger = Logger(subsystem: "io.github.lahieuphong.DuoBrowse", category: "session")
    /// Khóa cho điều hướng không có đối tượng `WKNavigation` (WebKit có thể truyền `nil`).
    private static let missingNavigation = ObjectIdentifier(BrowserSession.self)

    init(
        id: SessionID, tabID: TabID = TabID(), isPrivate: Bool = false,
        classifier: AddressClassifier, factory: WebViewFactory, dataStore: WKWebsiteDataStore,
        historyRecorder: (any HistoryRecording)? = nil
    ) {
        self.id = id
        self.tabID = tabID
        self.isPrivate = isPrivate
        self.classifier = classifier
        self.historyRecorder = isPrivate ? nil : historyRecorder
        super.init()
        let webView = factory.makeWebView(for: id, dataStore: dataStore)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        self.webView = webView
        observeState(of: webView)
        syncFromWebView()
        PerfProbe.count(.sessionCreated)
    }

    deinit {
        PerfProbe.count(.sessionDeinit)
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

    /// Mở một địa chỉ do app cung cấp (lối tắt, dấu trang, lịch sử, Thử lại, Thử HTTPS).
    /// Luôn đi qua `AddressClassifier`, kể cả địa chỉ đọc từ đĩa.
    func open(_ url: URL) {
        switch classifier.evaluateWebNavigation(to: url) {
        case .allow:
            addressDraft = nil
            load(url)
        case .block(let reason):
            state.issue = .rejected(reason)
        }
    }

    /// Mở địa chỉ của một cặp website. `requested` là địa chỉ đã lưu; `url` là địa chỉ thật sẽ tải
    /// (chỉ khác ở UI test, nơi địa chỉ HTTPS giả được ánh xạ sang trang thử cục bộ).
    func open(_ url: URL, forPair pairID: UUID, requested: URL) {
        guard classifier.evaluateWebNavigation(to: url) == .allow else {
            open(url)  // Báo đúng lý do bị chặn ngay trong tab.
            return
        }
        addressDraft = nil
        guard let navigation = load(url) else { return }
        pairLanding = PairLanding(pairID: pairID, requested: requested, status: .loading)
        pairNavigation = ObjectIdentifier(navigation)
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
        case .retryClearingHistory:
            state.issue = nil
            delegate?.browserSessionRequestsHistoryRetry(self)
        }
    }

    func dismissIssue() {
        state.issue = nil
    }

    /// Hiện một thông báo (không phải lỗi tải) trong tab, ví dụ kết quả xóa dữ liệu.
    func show(_ notice: PageIssue) {
        guard !isClosed else { return }
        state.issue = notice
    }

    /// Đóng tab: dừng tải, đóng hộp thoại đang chờ (trả kết quả mặc định), gỡ observer, delegate
    /// và mọi tham chiếu tới web view. Không tải lại gì sau đó.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        PerfProbe.count(.sessionClosed)
        let dialogs = activeDialogs.values
        activeDialogs = [:]
        for dialog in dialogs {
            dialog.alert.presentingViewController?.dismiss(animated: false)
            dialog.cancel()
        }
        tracker.reset()
        historyRecorder = nil
        addressDraft = nil
        confirmedURL = nil
        pairLanding = nil
        pairNavigation = nil
        latestNavigation = nil
        if let webView {
            observations.forEach { $0.invalidate() }
            observations = []
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.removeFromSuperview()
        }
        webView = nil
        delegate = nil
    }

    // MARK: Chi tiết

    @discardableResult
    private func load(_ url: URL) -> WKNavigation? {
        guard let webView else { return nil }
        state.issue = nil
        PerfProbe.count(.loadRequested)
        return webView.load(URLRequest(url: url))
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
            PerfProbe.count(.reloadRequested)
            webView.reload()
        }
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
        PerfProbe.count(.kvoSync)
        var next = state
        next.url = webView.url
        next.title = webView.title
        next.canGoBack = webView.canGoBack
        next.canGoForward = webView.canGoForward
        next.isLoading = webView.isLoading
        next.progress = webView.estimatedProgress
        followSameDocumentChange(in: webView)
        state = next
    }

    /// Đổi fragment hoặc `history.pushState` không có lượt tải mới: tài liệu vẫn là tài liệu đã xác nhận,
    /// địa chỉ mới (cùng scheme, host, cổng) thay thế. Mọi thay đổi khác làm mất xác nhận.
    private func followSameDocumentChange(in webView: WKWebView) {
        guard let confirmed = confirmedURL, let current = webView.url, current != confirmed else { return }
        let sameOrigin = current.scheme?.lowercased() == confirmed.scheme?.lowercased()
            && current.host()?.lowercased() == confirmed.host()?.lowercased() && current.port == confirmed.port
        confirmedURL = !webView.isLoading && sameOrigin ? current : nil
    }

    /// Ghi nhận kết quả của một lượt điều hướng khung chính đã kết thúc (thành công hay không).
    private func settleNavigation(_ key: ObjectIdentifier, completed: CompletedNavigation?) {
        let succeeded = completed.map { navigation in
            !navigation.isFormSubmission && navigation.statusCode.map { (200..<400).contains($0) } ?? true
        } ?? false
        if key == latestNavigation {
            latestNavigation = nil
            confirmedURL = succeeded ? completed?.url : nil
        }
        guard key == pairNavigation else { return }
        pairNavigation = nil
        pairLanding?.status = confirmedURL.map(PairLanding.Status.landed) ?? .failed
    }

    private func handleNavigationFailure(_ error: any Error, navigation: WKNavigation?, in webView: WKWebView) {
        guard webView === self.webView else { return }
        let key = Self.key(navigation)
        tracker.failed(key)
        settleNavigation(key, completed: nil)
        guard let issue = PageIssue.navigationFailure(error, wasFormSubmission: pendingNavigationIsFormSubmission)
        else { return }
        let nsError = error as NSError
        // Chỉ ghi miền và mã lỗi; không ghi URL hay nội dung trang.
        Self.logger.notice("Khung \(self.id.rawValue, privacy: .public): tải thất bại \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)")
        state.issue = issue
    }

    private func dialogTitle(for frame: WKFrameInfo) -> String {
        let host = frame.securityOrigin.host
        let pane = isPrivate ? "Khung \(id.label) • Riêng tư" : "Khung \(id.label)"
        return host.isEmpty ? pane : "\(pane) • \(host)"
    }

    /// Trình bày hộp thoại; nếu không được (tab nền, tab đã đóng, đang có màn hình khác) thì `cancel`
    /// chạy ngay. Đóng tab khi hộp thoại đang hiện cũng gọi `cancel`. `Once` bảo đảm đúng một lần.
    private func presentDialog(_ alert: UIAlertController, cancel: @escaping () -> Void) {
        guard !isClosed, delegate?.browserSession(self, present: alert) == true else {
            cancel()
            return
        }
        let key = ObjectIdentifier(alert)
        activeDialogs[key] = (alert, cancel)
    }

    private func dialogFinished(_ alert: UIAlertController) {
        activeDialogs[ObjectIdentifier(alert)] = nil
    }

    private static func key(_ navigation: WKNavigation?) -> ObjectIdentifier {
        navigation.map(ObjectIdentifier.init) ?? missingNavigation
    }

    private static func httpsURL(_ url: URL?) -> URL? {
        url?.scheme?.lowercased() == "https" ? url : nil
    }
}

/// Chạy một khối đúng một lần (kết thúc continuation của WebKit).
@MainActor
private final class Once {
    private var done = false

    func run(_ body: () -> Void) {
        guard !done else { return }
        done = true
        body()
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
            let isForm = navigationAction.request.httpMethod?.uppercased() == "POST"
            pendingNavigationIsFormSubmission = isForm
            tracker.decided(isFormSubmission: isForm, historyToken: historyRecorder?.historyToken ?? -1)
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
        guard webView === self.webView else {
            decisionHandler(.cancel)
            return
        }
        if navigationResponse.isForMainFrame, !navigationResponse.canShowMIMEType {
            // Chưa có trình quản lý tải xuống.
            decisionHandler(.cancel)
            state.issue = .unsupportedContent(externalURL: Self.httpsURL(navigationResponse.response.url))
            return
        }
        if navigationResponse.isForMainFrame {
            tracker.received(statusCode: (navigationResponse.response as? HTTPURLResponse)?.statusCode)
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        let key = Self.key(navigation)
        tracker.started(key)
        latestNavigation = key
        // Tài liệu khác đang được tải: địa chỉ cũ không còn là trang đã xác nhận.
        confirmedURL = nil
        if pairLanding != nil, key != pairNavigation {
            // Một điều hướng khác (người dùng bấm liên kết, gõ địa chỉ, Quay lại) đã thay lượt mở của cặp.
            pairLanding = nil
            pairNavigation = nil
        }
        state.issue = nil
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        tracker.redirected(Self.key(navigation))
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
        // Ghi lịch sử theo sự kiện hoàn tất của đúng lượt tải này, không theo từng thay đổi KVO.
        let key = Self.key(navigation)
        let completed = tracker.finished(key, url: webView.url, title: webView.title)
        if let completed { historyRecorder?.record(completed) }
        settleNavigation(key, completed: completed)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        handleNavigationFailure(error, navigation: navigation, in: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        handleNavigationFailure(error, navigation: navigation, in: webView)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        // Không tự tải lại để tránh vòng lặp; người dùng bấm Thử lại ở đúng tab này.
        Self.logger.error("Khung \(self.id.rawValue, privacy: .public): tiến trình WebContent đã dừng")
        tracker.reset()
        // Chỉ coi là lượt mở cặp bị lỗi khi tab vẫn ở trang của cặp; đã rời trang thì tab không còn thuộc cặp.
        if let status = pairLanding?.status {
            let stillOnPairPage = if case .landed(let url) = status { url == confirmedURL } else { true }
            if stillOnPairPage { pairLanding?.status = .failed } else { pairLanding = nil }
        }
        confirmedURL = nil
        pairNavigation = nil
        latestNavigation = nil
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
            // Liên kết target=_blank người dùng bấm: mở đúng một lần ngay trong tab nguồn.
            PerfProbe.count(.loadRequested)
            webView.load(navigationAction.request)
        } else {
            // Cửa sổ bật lên (thường là đăng nhập): chặn, để người dùng chủ động mở bên ngoài.
            state.issue = .popupBlocked(externalURL: isAllowed ? Self.httpsURL(url) : nil)
        }
        return nil
    }

    // Các hộp thoại JavaScript dùng biến thể async để chữ ký khớp chắc chắn với WebKit;
    // hành động mặc định (OK/Hủy) luôn được trả về đúng một lần, kể cả khi không trình bày được
    // hoặc khi tab bị đóng lúc hộp thoại đang hiện.

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo
    ) async {
        guard webView === self.webView else { return }
        let alert = UIAlertController(title: dialogTitle(for: frame), message: message, preferredStyle: .alert)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = Once()
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self, weak alert] _ in
                if let alert { self?.dialogFinished(alert) }
                once.run { continuation.resume() }
            })
            presentDialog(alert) { once.run { continuation.resume() } }
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo
    ) async -> Bool {
        guard webView === self.webView else { return false }
        let alert = UIAlertController(title: dialogTitle(for: frame), message: message, preferredStyle: .alert)
        return await withCheckedContinuation { continuation in
            let once = Once()
            alert.addAction(UIAlertAction(title: "Hủy", style: .cancel) { [weak self, weak alert] _ in
                if let alert { self?.dialogFinished(alert) }
                once.run { continuation.resume(returning: false) }
            })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self, weak alert] _ in
                if let alert { self?.dialogFinished(alert) }
                once.run { continuation.resume(returning: true) }
            })
            presentDialog(alert) { once.run { continuation.resume(returning: false) } }
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo
    ) async -> String? {
        guard webView === self.webView else { return nil }
        let alert = UIAlertController(title: dialogTitle(for: frame), message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        return await withCheckedContinuation { continuation in
            let once = Once()
            alert.addAction(UIAlertAction(title: "Hủy", style: .cancel) { [weak self, weak alert] _ in
                if let alert { self?.dialogFinished(alert) }
                once.run { continuation.resume(returning: nil) }
            })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self, weak alert] _ in
                let text = alert?.textFields?.first?.text ?? ""
                if let alert { self?.dialogFinished(alert) }
                once.run { continuation.resume(returning: text) }
            })
            presentDialog(alert) { once.run { continuation.resume(returning: nil) } }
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

// MARK: - Kiểm thử

#if DEBUG
extension BrowserSession {
    /// Chỉ cho unit test: đưa một lượt điều hướng hoàn tất tổng hợp vào đúng đường ghi lịch sử của tab.
    func simulateCompletedNavigation(_ navigation: CompletedNavigation) {
        historyRecorder?.record(navigation)
    }

    /// Chỉ cho unit test: số hộp thoại JavaScript đang chờ trả lời.
    var pendingDialogCount: Int { activeDialogs.count }

    /// Chỉ cho kiểm thử hiệu năng: đổi trạng thái hiển thị như một thông báo KVO của WebKit (ví dụ chỉ đổi
    /// tiến độ), đi đúng đường gửi trạng thái tới khung và controller.
    func injectStateForTesting(_ change: (inout BrowserState) -> Void) {
        var next = state
        change(&next)
        state = next
    }
}
#endif
