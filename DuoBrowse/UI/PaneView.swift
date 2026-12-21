import UIKit
import WebKit

@MainActor
protocol PaneViewDelegate: AnyObject {
    /// Người dùng vừa chạm vào khung này (web, trang bắt đầu hoặc thanh công cụ).
    func paneViewDidReceiveInteraction(_ pane: PaneView)
    func paneViewDidBeginEditing(_ pane: PaneView)
    func paneViewMenuElements(_ pane: PaneView) -> [UIMenuElement]
    func paneViewRequestsRestoreSplit(_ pane: PaneView)
    func paneViewRequestsTabList(_ pane: PaneView)
}

/// Container lâu dài của một khung (A hoặc B): thanh công cụ, web view của tab đang hiển thị,
/// trang bắt đầu và thông báo.
///
/// Container chỉ đổi khung khi kéo, xoay, đổi chỗ hay phóng to. Đổi tab chỉ gỡ web view cũ và gắn
/// web view của tab mới; không web view nào bị tạo lại hay tải lại vì bố cục hay vì đổi tab.
/// Web view của tab nền nằm ngoài cây giao diện nên không nhận chạm, focus hay VoiceOver.
final class PaneView: UIView {
    let paneID: SessionID
    /// Tab đang hiển thị. Nút bấm luôn tra tab này đúng lúc thao tác, không giữ tab cũ.
    private(set) var session: BrowserSession
    weak var delegate: (any PaneViewDelegate)?
    let header: PaneHeaderView

    private let contentView = UIView()
    let startPage: StartPageView
    private let banner: IssueBannerView
    private weak var hostedWebView: WKWebView?
    private var presentation: PanePresentation = .full
    private(set) var isLocked = false
    /// Trạng thái của tab đang hiển thị ở lần vẽ gần nhất; `nil` buộc vẽ lại toàn bộ (vừa đổi tab, khóa hay
    /// mở khóa). Gắn với tab đang hiển thị chứ không với URL: hai tab khác nhau có thể cùng một URL.
    private var renderedState: BrowserState?

    /// Những gì đổi so với lần vẽ trước của cùng tab.
    struct RenderChange {
        static let progressOnly = RenderChange(isProgressOnly: true, addressChanged: false, startPageChanged: false)

        /// Chỉ giá trị tiến độ đổi: chỉ đường tiến độ được cập nhật.
        var isProgressOnly: Bool
        var addressChanged: Bool
        /// Tab vừa rời hoặc quay về trang bắt đầu.
        var startPageChanged: Bool
    }

    init(paneID: SessionID, session: BrowserSession, shortcuts: [StartPageView.Shortcut]) {
        self.paneID = paneID
        self.session = session
        header = PaneHeaderView(sessionID: paneID)
        startPage = StartPageView(sessionID: paneID, shortcuts: shortcuts)
        banner = IssueBannerView(sessionID: paneID)
        super.init(frame: .zero)

        backgroundColor = Design.Palette.contentBackground
        clipsToBounds = true
        accessibilityIdentifier = "pane.\(paneID.rawValue)"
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
        startPage.setPrivate(session.isPrivate)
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
        PerfProbe.count(.paneLayout)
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
        #if DEBUG
        PerfProbe.count(.paneApply)
        if layout.presentation != .hidden, frame != layout.frame { PerfProbe.count(.paneFrameChange) }
        #endif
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

    /// Hiển thị một tab khác của khung: kết thúc sửa địa chỉ (bản nháp ở lại trong tab cũ), hủy hẹn giờ
    /// tiến độ cũ, gỡ web view cũ, gắn web view mới rồi vẽ lại thanh công cụ, thông báo và trang bắt đầu
    /// cùng một lượt. Không tải hay tải lại gì.
    func display(_ next: BrowserSession) {
        renderedState = nil
        guard next !== session || hostedWebView !== next.webView else {
            render()
            return
        }
        if let responder = UIResponder.currentFirstResponder() as? UIView, responder.isDescendant(of: self) {
            // Con trỏ trong trang hoặc ô địa chỉ của tab cũ không được ở lại trong web view sắp bị gỡ.
            responder.resignFirstResponder()
        }
        header.prepareForTabSwitch()
        session = next
        host(next.webView)
        startPage.setPrivate(next.isPrivate)
        render()
    }

    /// Khóa khung trong lúc xóa dữ liệu: gỡ web view, vô hiệu mọi lệnh.
    func setLocked(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        if locked { host(nil) }
        header.setLocked(locked)
        renderedState = nil
        render()
    }

    /// Gắn web view của tab đang hiển thị; web view cũ (nếu khác) được gỡ khỏi cây giao diện.
    private func host(_ webView: WKWebView?) {
        if let hostedWebView, hostedWebView !== webView {
            hostedWebView.removeFromSuperview()
        }
        hostedWebView = nil
        guard let webView else { return }
        if webView.superview !== contentView {
            webView.frame = contentView.bounds
            webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            contentView.insertSubview(webView, at: 0)
        }
        hostedWebView = webView
    }

    @discardableResult
    func render() -> RenderChange {
        let state = session.state
        let previous = renderedState
        renderedState = state
        if let previous, state.differsOnlyInProgress(from: previous) {
            PerfProbe.count(.progressRender)
            header.renderProgress(state)
            return .progressOnly
        }
        PerfProbe.count(.paneRender)
        header.render(state)
        let showsStartPage = state.showsStartPage || isLocked
        startPage.isHidden = !showsStartPage
        startPage.setEnabled(!isLocked)
        hostedWebView?.isHidden = showsStartPage
        if let issue = state.issue, !isLocked {
            banner.configure(with: issue)
            banner.isHidden = false
        } else {
            banner.isHidden = true
        }
        return RenderChange(
            isProgressOnly: false, addressChanged: previous == nil || previous?.url != state.url,
            startPageChanged: previous == nil || previous?.showsStartPage != state.showsStartPage
        )
    }

    /// Tab đang hiển thị, nếu khung không bị khóa. Mọi nút bấm tra tab tại thời điểm bấm.
    private var commandTarget: BrowserSession? {
        isLocked || session.isClosed ? nil : session
    }

    private func wireCallbacks() {
        header.onBack = { [weak self] in self?.commandTarget?.goBack() }
        header.onReloadOrStop = { [weak self] in self?.commandTarget?.reloadOrStop() }
        header.onRestore = { [weak self] in
            guard let self else { return }
            delegate?.paneViewRequestsRestoreSplit(self)
        }
        header.onShowTabs = { [weak self] in
            guard let self, !isLocked else { return }
            delegate?.paneViewRequestsTabList(self)
        }
        header.onSubmit = { [weak self] text in
            guard let session = self?.commandTarget else { return false }
            return session.submitAddress(text).destination != nil
        }
        header.onBeginEditing = { [weak self] in
            guard let self else { return ("", false) }
            delegate?.paneViewDidBeginEditing(self)
            if let draft = session.addressDraft { return (draft, true) }
            return (session.state.url?.absoluteString ?? "", false)
        }
        header.onDraftChange = { [weak self] draft in self?.commandTarget?.addressDraft = draft }
        header.onCancelEditing = { [weak self] in self?.commandTarget?.addressDraft = nil }
        header.menuProvider = { [weak self] in
            guard let self, !isLocked else { return [] }
            return delegate?.paneViewMenuElements(self) ?? []
        }

        startPage.onOpen = { [weak self] url in self?.commandTarget?.open(url) }
        banner.onAction = { [weak self] in self?.commandTarget?.performIssueAction() }
        banner.onClose = { [weak self] in self?.commandTarget?.dismissIssue() }
    }
}
