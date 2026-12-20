import UIKit
import WebKit

@MainActor
protocol PaneViewDelegate: AnyObject {
    func paneViewDidBeginEditing(_ pane: PaneView)
    func paneViewMenuElements(_ pane: PaneView) -> [UIMenuElement]
    func paneViewRequestsRestoreSplit(_ pane: PaneView)
}

/// Container lâu dài của một phiên: hàng điều khiển, web view, trang bắt đầu và thông báo.
///
/// Container chỉ đổi khung khi kéo, xoay, đổi chỗ hay phóng to; web view bên trong luôn là
/// web view của đúng phiên này và không bao giờ bị tạo lại hay tải lại vì bố cục.
final class PaneView: UIView {
    let session: BrowserSession
    weak var delegate: (any PaneViewDelegate)?
    let header: PaneHeaderView

    private let contentView = UIView()
    private let startPage: StartPageView
    private let banner: IssueBannerView
    private weak var hostedWebView: WKWebView?
    private var presentation: PanePresentation = .full

    init(session: BrowserSession, shortcuts: [StartPageView.Shortcut]) {
        self.session = session
        header = PaneHeaderView(sessionID: session.id)
        startPage = StartPageView(sessionID: session.id, shortcuts: shortcuts)
        banner = IssueBannerView(sessionID: session.id)
        super.init(frame: .zero)

        backgroundColor = .systemBackground
        clipsToBounds = true
        accessibilityIdentifier = "pane.\(session.id.rawValue)"
        shouldGroupAccessibilityChildren = true

        contentView.clipsToBounds = true
        addSubview(contentView)
        addSubview(header)

        startPage.frame = contentView.bounds
        startPage.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(startPage)

        banner.translatesAutoresizingMaskIntoConstraints = false
        banner.isHidden = true
        contentView.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            banner.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            banner.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
        ])

        wireCallbacks()
        host(session.webView)
        render()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    var headerHeight: CGFloat { header.preferredHeight }

    override func layoutSubviews() {
        super.layoutSubviews()
        let headerHeight = headerHeight
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        // Ở dạng thu gọn, vùng nội dung giữ nguyên kích thước cũ (bị cắt và ẩn) để trang
        // trong khung kia không phải dàn lại hay đổi vị trí đọc.
        if presentation == .full {
            contentView.frame = CGRect(x: 0, y: headerHeight, width: bounds.width,
                                       height: max(0, bounds.height - headerHeight))
        }
    }

    /// Áp dụng kết quả của engine bố cục. Chỉ đổi frame/ẩn hiện, không tải gì.
    func apply(_ layout: PaneLayout, isMaximized: Bool) {
        presentation = layout.presentation
        header.showsRestoreButton = isMaximized
        switch layout.presentation {
        case .hidden:
            // Giữ khung cũ khi bị ẩn để web view không phải đổi kích thước.
            isHidden = true
        case .compact:
            isHidden = false
            contentView.isHidden = true
            frame = layout.frame
        case .full:
            isHidden = false
            contentView.isHidden = false
            frame = layout.frame
        }
        setNeedsLayout()
    }

    /// Gắn web view hiện tại của phiên (lúc tạo hoặc sau khi xóa dữ liệu).
    func host(_ webView: WKWebView?) {
        if let hostedWebView, hostedWebView !== webView {
            hostedWebView.removeFromSuperview()
        }
        guard let webView, webView.superview !== contentView else { return }
        webView.frame = contentView.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.insertSubview(webView, at: 0)
        hostedWebView = webView
    }

    func render() {
        let state = session.state
        header.render(state)
        startPage.isHidden = !state.showsStartPage
        startPage.setEnabled(!state.isClearingData)
        hostedWebView?.isHidden = state.showsStartPage
        if let issue = state.issue {
            banner.configure(with: issue)
            banner.isHidden = false
        } else {
            banner.isHidden = true
        }
    }

    private func wireCallbacks() {
        let session = session
        header.onBack = { [weak session] in session?.goBack() }
        header.onReloadOrStop = { [weak session] in session?.reloadOrStop() }
        header.onRestore = { [weak self] in
            guard let self else { return }
            delegate?.paneViewRequestsRestoreSplit(self)
        }
        header.onSubmit = { [weak session] text in
            guard let session else { return false }
            return session.submitAddress(text).destination != nil
        }
        header.onBeginEditing = { [weak self, weak session] in
            if let self { delegate?.paneViewDidBeginEditing(self) }
            if let draft = session?.addressDraft { return (draft, true) }
            return (session?.state.url?.absoluteString ?? "", false)
        }
        header.onDraftChange = { [weak session] draft in session?.addressDraft = draft }
        header.onCancelEditing = { [weak session] in session?.addressDraft = nil }
        header.menuProvider = { [weak self] in
            guard let self else { return [] }
            return delegate?.paneViewMenuElements(self) ?? []
        }

        startPage.onSubmit = { [weak session] text in
            guard let session else { return false }
            return session.submitAddress(text).destination != nil
        }
        startPage.onOpen = { [weak session] url in session?.open(url) }
        startPage.onBeginEditing = { [weak self, weak session] in
            if let self { delegate?.paneViewDidBeginEditing(self) }
            return session?.addressDraft
        }
        startPage.onDraftChange = { [weak session] draft in session?.addressDraft = draft }

        banner.onAction = { [weak session] in session?.performIssueAction() }
        banner.onClose = { [weak session] in session?.dismissIssue() }
    }
}
