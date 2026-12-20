import UIKit
import WebKit

/// Màn hình hai khung. Sở hữu đúng hai phiên A và B cùng hai container lâu dài.
///
/// Kéo, xoay, đổi chỗ hay phóng to chỉ đổi frame của container (qua `SplitLayoutEngine`);
/// không tạo lại web view, không gọi load/reload từ bố cục.
/// Bàn phím được xử lý ở đúng một nơi: đáy vùng chứa bám `keyboardLayoutGuide`.
final class SplitBrowserViewController: UIViewController {
    private let settings: SettingsStore
    private let sessions: [SessionID: BrowserSession]
    private let shortcuts: [StartPageView.Shortcut]
    private var screenState: SplitScreenState
    private var lastPersistedLayout: LayoutSettings
    private var lastAppliedFirstFraction = SplitRatio.balanced

    private let containerView = SplitContainerView()
    private let dividerView = DividerView()
    private var panes: [SessionID: PaneView] = [:]
    private var metrics = SplitLayoutMetrics()
    private var dragAnchorOffset: CGFloat = 0

    init(environment: AppEnvironment) {
        let settings = SettingsStore(defaults: environment.defaults)
        let profiles = settings.profileIDs()
        let classifier = environment.addressClassifier
        var sessions: [SessionID: BrowserSession] = [:]
        for id in SessionID.allCases {
            let factory = WebViewFactory(profileID: profiles[id], servesTestPages: environment.servesTestPages)
            sessions[id] = BrowserSession(id: id, classifier: classifier, factory: factory)
        }
        let saved = settings.loadLayout()
        self.settings = settings
        self.sessions = sessions
        self.shortcuts = StartPageView.shortcuts(includingTestPages: environment.servesTestPages)
        self.screenState = SplitScreenState(
            arrangement: SplitArrangement(first: saved.first, firstFraction: saved.firstFraction)
        )
        self.lastPersistedLayout = saved
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    // MARK: Vòng đời

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .secondarySystemBackground

        containerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(containerView)
        NSLayoutConstraint.activate([
            containerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            containerView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            containerView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            // Lớp duy nhất xử lý bàn phím: khi bàn phím ẩn, guide trùng đáy safe area
            // (trên home indicator); khi hiện, vùng chứa kết thúc ở mép trên bàn phím.
            containerView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])

        for id in SessionID.allCases {
            guard let session = sessions[id] else { continue }
            let pane = PaneView(session: session, shortcuts: shortcuts)
            pane.delegate = self
            session.delegate = self
            containerView.addSubview(pane)
            panes[id] = pane
        }
        // Thanh chia nằm trên cùng để vùng chạm quanh tay nắm được ưu tiên.
        containerView.addSubview(dividerView)
        containerView.onLayout = { [weak self] bounds in self?.layoutPanes(in: bounds) }
        configureDivider()

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(keyboardWillShow),
                           name: UIResponder.keyboardWillShowNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardDidShow),
                           name: UIResponder.keyboardDidShowNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardWillHide),
                           name: UIResponder.keyboardWillHideNotification, object: nil)

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.containerView.setNeedsLayout()
        }
    }

    // MARK: Bố cục

    /// Trục dựa trên kích thước cửa sổ (view gốc), không phải vùng chứa đã bị bàn phím thu hẹp.
    private var currentAxis: SplitAxis { SplitAxis(windowSize: view.bounds.size) }

    private func layoutPanes(in bounds: CGRect) {
        let axis = currentAxis
        let headerHeight = panes[.a]?.headerHeight ?? 44
        metrics.headerHeight = headerHeight
        metrics.minimumPaneHeight = headerHeight + 106
        metrics.minimumTypingHeight = headerHeight + 236

        let arrangement = screenState.arrangement
        let result = SplitLayoutEngine.layout(SplitLayoutInput(
            bounds: bounds, axis: axis, arrangement: arrangement, keyboard: screenState.keyboard, metrics: metrics
        ))
        for id in SessionID.allCases {
            panes[id]?.apply(result.layout(for: id, in: arrangement), isMaximized: arrangement.maximized == id)
        }
        if let dividerFrame = result.divider {
            dividerView.isHidden = false
            dividerView.axis = axis
            dividerView.frame = dividerFrame
        } else {
            dividerView.isHidden = true
        }
        lastAppliedFirstFraction = result.appliedFirstFraction
        updateDividerAccessibilityValue(axis: axis)
    }

    private func animateLayoutChange() {
        containerView.setNeedsLayout()
        guard view.window != nil, !UIAccessibility.isReduceMotionEnabled else {
            containerView.layoutIfNeeded()
            return
        }
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
            self.containerView.layoutIfNeeded()
        }
    }

    private func persistLayoutIfNeeded() {
        let layout = screenState.persistedLayout
        guard layout != lastPersistedLayout else { return }
        settings.saveLayout(layout)
        lastPersistedLayout = layout
    }

    // MARK: Thanh chia

    private func configureDivider() {
        dividerView.onPan = { [weak self] gesture in self?.handleDividerPan(gesture) }
        dividerView.onDoubleTap = { [weak self] in self?.equalize() }
        dividerView.onAccessibilityStep = { [weak self] direction in self?.stepDivider(by: direction) }
        dividerView.onAccessibilitySwap = { [weak self] in self?.swapPanes() }
    }

    private func handleDividerPan(_ gesture: UIPanGestureRecognizer) {
        let axis = currentAxis
        let location = gesture.location(in: containerView)
        let position = axis == .vertical ? location.y : location.x
        switch gesture.state {
        case .began:
            let center = axis == .vertical ? dividerView.frame.midY : dividerView.frame.midX
            dragAnchorOffset = position - center
            dividerView.isDragging = true
        case .changed:
            let fraction = SplitLayoutEngine.firstFraction(
                forDividerCenter: position - dragAnchorOffset, in: containerView.bounds, axis: axis, metrics: metrics
            )
            screenState.dragDivider(toFirstFraction: fraction)
            // Chỉ đổi frame; không ghi UserDefaults trong lúc kéo.
            containerView.setNeedsLayout()
            containerView.layoutIfNeeded()
        case .ended, .cancelled, .failed:
            dividerView.isDragging = false
            persistLayoutIfNeeded()
        default:
            break
        }
    }

    private func stepDivider(by direction: Int) {
        let axis = currentAxis
        let length = axis == .vertical ? containerView.bounds.height : containerView.bounds.width
        let range = SplitLayoutEngine.allowedFirstFractionRange(
            usableLength: max(0, length - metrics.dividerThickness), axis: axis, metrics: metrics
        )
        let target = lastAppliedFirstFraction + Double(direction) * SplitRatio.accessibilityStep
        screenState.dragDivider(toFirstFraction: min(max(target, range.lowerBound), range.upperBound))
        containerView.setNeedsLayout()
        containerView.layoutIfNeeded()
        persistLayoutIfNeeded()
    }

    private func updateDividerAccessibilityValue(axis: SplitAxis) {
        let arrangement = screenState.arrangement
        let firstPercent = Int((lastAppliedFirstFraction * 100).rounded())
        let firstName = axis == .vertical ? "trên" : "trái"
        let secondName = axis == .vertical ? "dưới" : "phải"
        dividerView.accessibilityValue = "Khung \(firstName) \(arrangement.first.label) \(firstPercent)%, "
            + "khung \(secondName) \(arrangement.second.label) \(100 - firstPercent)%"
    }

    // MARK: Lệnh bố cục

    private func equalize() {
        screenState.equalize()
        animateLayoutChange()
        persistLayoutIfNeeded()
    }

    private func swapPanes() {
        screenState.swapPositions()
        animateLayoutChange()
        persistLayoutIfNeeded()
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    private func toggleMaximize(_ id: SessionID) {
        let hiddenID = id.other
        if screenState.arrangement.maximized != id, focusedSessionID() == hiddenID {
            // Không để con trỏ nhập ở lại trong khung sắp bị ẩn.
            panes[hiddenID]?.endEditing(true)
        }
        screenState.toggleMaximize(id)
        animateLayoutChange()
        UIAccessibility.post(notification: .layoutChanged, argument: panes[id])
    }

    // MARK: Bàn phím

    @objc private func keyboardWillShow(_ notification: Notification) {
        updateKeyboardContext(isVisible: true, animated: false)
    }

    @objc private func keyboardDidShow(_ notification: Notification) {
        // Xác nhận lại khung đang gõ (ví dụ chuyển từ ô nhập ở A sang ô nhập ở B).
        updateKeyboardContext(isVisible: true, animated: true)
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
        updateKeyboardContext(isVisible: false, animated: false)
    }

    private func updateKeyboardContext(isVisible: Bool, animated: Bool) {
        var next = screenState
        if isVisible {
            next.keyboardDidAppear(focused: focusedSessionID())
        } else {
            next.keyboardDidDisappear()
        }
        guard next != screenState else { return }
        screenState = next
        if animated {
            animateLayoutChange()
        } else {
            // Bố cục sẽ chạy trong cùng hoạt ảnh bàn phím của keyboardLayoutGuide.
            containerView.setNeedsLayout()
        }
    }

    private func focusedSessionID() -> SessionID? {
        guard let responder = UIResponder.currentFirstResponder() as? UIView else { return nil }
        return SessionID.allCases.first { id in
            panes[id].map { responder.isDescendant(of: $0) } ?? false
        }
    }

    // MARK: Menu Thêm

    private func menuElements(for id: SessionID) -> [UIMenuElement] {
        guard let session = sessions[id] else { return [] }
        let state = session.state
        let arrangement = screenState.arrangement
        let isMaximized = arrangement.maximized == id
        let isBalanced = arrangement.maximized == nil
            && abs(arrangement.fraction(of: id) - SplitRatio.balanced) < 0.001

        let forward = UIAction(
            title: "Tiến", image: UIImage(systemName: "chevron.forward"),
            attributes: state.canGoForward ? [] : .disabled
        ) { [weak session] _ in session?.goForward() }

        let maximize = UIAction(
            title: isMaximized ? "Chia lại" : "Phóng to",
            image: UIImage(systemName: isMaximized
                ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
        ) { [weak self] _ in self?.toggleMaximize(id) }

        let swap = UIAction(
            title: "Đổi chỗ",
            image: UIImage(systemName: currentAxis == .vertical ? "arrow.up.arrow.down" : "arrow.left.arrow.right")
        ) { [weak self] _ in self?.swapPanes() }

        let equalize = UIAction(
            title: "Chia đều", image: UIImage(systemName: "equal.square"),
            attributes: isBalanced ? .disabled : []
        ) { [weak self] _ in self?.equalize() }

        let externalURL = state.externalURL
        let openExternally = UIAction(
            title: "Mở liên kết bên ngoài",
            subtitle: "Phiên đăng nhập bên ngoài có thể khác khung \(id.label)",
            image: UIImage(systemName: "safari"),
            attributes: externalURL == nil ? .disabled : []
        ) { [weak self] _ in
            if let externalURL { self?.openExternally(externalURL) }
        }

        let share = UIAction(
            title: "Chia sẻ", image: UIImage(systemName: "square.and.arrow.up"),
            attributes: externalURL == nil ? .disabled : []
        ) { [weak self] _ in
            if let externalURL { self?.share(externalURL, from: id) }
        }

        let clear = UIAction(
            title: "Xóa dữ liệu khung \(id.label)…", image: UIImage(systemName: "trash"),
            attributes: state.isClearingData ? [.destructive, .disabled] : .destructive
        ) { [weak self] _ in self?.confirmClearData(for: id) }

        return [
            forward,
            UIMenu(options: .displayInline, children: [maximize, swap, equalize]),
            UIMenu(options: .displayInline, children: [openExternally, share]),
            UIMenu(options: .displayInline, children: [clear]),
        ]
    }

    private func openExternally(_ url: URL) {
        guard url.scheme?.lowercased() == "https" else { return }
        UIApplication.shared.open(url)
    }

    private func share(_ url: URL, from id: SessionID) {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = panes[id]?.header.moreButton
        present(controller, animated: true)
    }

    private func confirmClearData(for id: SessionID) {
        guard let session = sessions[id], !session.state.isClearingData else { return }
        let alert = UIAlertController(
            title: "Xóa dữ liệu khung \(id.label)?",
            message: "Cookie, dữ liệu đăng nhập, bộ nhớ đệm và lịch sử quay lại của khung \(id.label) "
                + "sẽ bị xóa. Khung \(id.other.label) không bị ảnh hưởng.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        alert.addAction(UIAlertAction(title: "Xóa dữ liệu khung \(id.label)", style: .destructive) { [weak session] _ in
            Task { await session?.clearWebsiteData() }
        })
        present(alert, animated: true)
    }
}

// MARK: - PaneViewDelegate

extension SplitBrowserViewController: PaneViewDelegate {
    func paneViewDidBeginEditing(_ pane: PaneView) {
        // Khi bàn phím đã mở sẵn (chuyển từ khung kia sang), cập nhật khung đang gõ ngay.
        guard screenState.keyboard != nil else { return }
        updateKeyboardContext(isVisible: true, animated: true)
    }

    func paneViewMenuElements(_ pane: PaneView) -> [UIMenuElement] {
        menuElements(for: pane.session.id)
    }

    func paneViewRequestsRestoreSplit(_ pane: PaneView) {
        guard screenState.arrangement.maximized != nil else { return }
        toggleMaximize(pane.session.id)
    }
}

// MARK: - BrowserSessionDelegate

extension SplitBrowserViewController: BrowserSessionDelegate {
    func browserSessionDidChangeState(_ session: BrowserSession) {
        panes[session.id]?.render()
    }

    func browserSession(_ session: BrowserSession, didInstall webView: WKWebView) {
        panes[session.id]?.host(webView)
        panes[session.id]?.render()
    }

    func browserSession(_ session: BrowserSession, present viewController: UIViewController) -> Bool {
        guard view.window != nil, presentedViewController == nil else { return false }
        present(viewController, animated: true)
        return true
    }

    func browserSession(_ session: BrowserSession, openExternally url: URL) {
        openExternally(url)
    }
}

// MARK: - Hỗ trợ

/// Vùng chứa hai khung; mỗi lượt bố cục gọi về controller để tính frame.
final class SplitContainerView: UIView {
    var onLayout: (@MainActor (CGRect) -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?(bounds)
    }
}

extension UIResponder {
    private static weak var capturedFirstResponder: UIResponder?

    /// First responder hiện tại, lấy bằng API công khai `sendAction(_:to:from:for:)` với target `nil`.
    static func currentFirstResponder() -> UIResponder? {
        capturedFirstResponder = nil
        UIApplication.shared.sendAction(#selector(duo_captureFirstResponder(_:)), to: nil, from: nil, for: nil)
        return capturedFirstResponder
    }

    @objc private func duo_captureFirstResponder(_ sender: Any?) {
        UIResponder.capturedFirstResponder = self
    }
}
