import UIKit
import WebKit

@MainActor
protocol PaneViewDelegate: AnyObject {
    /// Người dùng vừa chạm vào khung này (web, trang bắt đầu hoặc thanh công cụ).
    func paneViewDidReceiveInteraction(_ pane: PaneView)
    func paneViewDidBeginEditing(_ pane: PaneView)
    func paneViewMenuElements(_ pane: PaneView) -> [UIMenuElement]
    func paneViewRequestsRestoreSplit(_ pane: PaneView)
}

/// Container lâu dài của một phiên: thanh công cụ, web view, trang bắt đầu và thông báo.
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

        backgroundColor = Design.Palette.contentBackground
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
            banner.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Design.Spacing.s),
            banner.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Design.Spacing.s),
            banner.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Design.Spacing.s),
        ])

        wireCallbacks()
        host(session.webView)
        render()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    var headerHeight: CGFloat { header.preferredHeight }

    /// Một ngón tay vừa chạm vào khung này (trang web, trang bắt đầu hay thanh công cụ): báo để
    /// đổi khung đang dùng. Chỉ quan sát lượt dò chạm, không có bộ nhận dạng cử chỉ hay lớp phủ nào,
    /// nên chạm đầu tiên vẫn đi thẳng tới liên kết, ô nhập hoặc nút.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        if view != nil, event?.type == .touches {
            // Cập nhật sau lượt phân phối chạm hiện tại; gọi nhiều lần vẫn cho cùng kết quả.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                delegate?.paneViewDidReceiveInteraction(self)
            }
        }
        return view
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let headerHeight = headerHeight
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        // Ở dạng thu gọn, vùng nội dung giữ nguyên kích thước cũ (bị cắt và ẩn) để trang
        // trong khung này không phải dàn lại hay mất vị trí đọc.
        if presentation == .full {
            contentView.frame = CGRect(x: 0, y: headerHeight, width: bounds.width,
                                       height: max(0, bounds.height - headerHeight))
        }
    }

    /// Áp dụng kết quả của engine bố cục. Chỉ đổi frame, độ trong và quyền tương tác; không tải gì.
    /// Có thể chạy trong một khối chuyển động: frame và độ trong sẽ chuyển mượt.
    func apply(_ layout: PaneLayout, isMaximized: Bool) {
        let wasHidden = presentation == .hidden
        presentation = layout.presentation
        header.showsRestoreButton = isMaximized
        switch layout.presentation {
        case .hidden:
            // Ra khỏi vùng chạm và thứ tự đọc ngay. Giữ frame cũ để trang không phải dàn lại.
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
            alpha = 0
        case .compact, .full:
            if wasHidden {
                // Hiện lại đúng chỗ mới thay vì bay ra từ vị trí cũ.
                UIView.performWithoutAnimation {
                    isHidden = false
                    frame = layout.frame
                    layoutIfNeeded()
                }
            } else {
                isHidden = false
                frame = layout.frame
            }
            isUserInteractionEnabled = true
            accessibilityElementsHidden = false
            alpha = 1
            contentView.isHidden = layout.presentation == .compact
        }
        setNeedsLayout()
    }

    /// Gọi khi chuyển động bố cục đã xong: khung đang ẩn được gỡ hẳn khỏi hiển thị.
    func finalizeVisibility() {
        isHidden = presentation == .hidden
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

        startPage.onOpen = { [weak session] url in session?.open(url) }
        banner.onAction = { [weak session] in session?.performIssueAction() }
        banner.onClose = { [weak session] in session?.dismissIssue() }
    }
}
