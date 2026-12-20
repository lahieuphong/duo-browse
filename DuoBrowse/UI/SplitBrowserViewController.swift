import UIKit
import WebKit

/// Màn hình hai khung. Sở hữu đúng hai phiên A và B cùng hai container lâu dài.
///
/// Kéo, xoay, đổi chỗ hay phóng to chỉ đổi frame của container (qua `SplitLayoutEngine`);
/// không tạo lại web view, không gọi load/reload từ bố cục.
/// Bàn phím được xử lý ở đúng một nơi: ràng buộc đáy của vùng chứa, đặt theo khung bàn phím
/// (gồm cả thanh phụ kiện biểu mẫu của WebKit) trong thông báo bàn phím. Bố cục tránh bàn phím
/// do engine tính riêng, tách khỏi tỉ lệ người dùng đã chọn và không bao giờ được lưu.
final class SplitBrowserViewController: UIViewController {
    private enum LayoutAnimation {
        case none
        /// Căn về 50/50.
        case snap
        /// Phóng to, chia lại, bàn phím đổi trường nhập.
        case resize

        var duration: TimeInterval {
            switch self {
            case .none: 0
            case .snap: Design.Duration.snap
            case .resize: Design.Duration.resize
            }
        }
    }

    private let settings: SettingsStore
    private let sessions: [SessionID: BrowserSession]
    private let shortcuts: [StartPageView.Shortcut]
    private let forcesDarkAppearance: Bool
    private var screenState: SplitScreenState
    private var lastPersistedLayout: LayoutSettings
    private var lastAppliedFirstFraction = SplitRatio.balanced
    /// Hồ sơ vừa nhận tương tác của người dùng. Tải nền hay chuyển hướng không đổi giá trị này.
    private var activeSessionID: SessionID = .a

    private let containerView = SplitContainerView()
    private let dividerView = DividerView()
    private var panes: [SessionID: PaneView] = [:]
    private var metrics = SplitLayoutMetrics()
    private var dragAnchorOffset: CGFloat = 0
    private var layoutAnimator: UIViewPropertyAnimator?
    /// Tăng mỗi khi có ý định bố cục mới; callback của chuyển động cũ không được ghi đè bố cục mới.
    private var layoutGeneration = 0
    private var keyboardHideIsPending = false
    /// Đáy vùng chứa: cách đáy màn hình một khoảng bằng phần bàn phím che, tối thiểu là safe area.
    private var containerBottom: NSLayoutConstraint?
    /// Khung bàn phím gần nhất (tọa độ màn hình) theo `keyboardFrameEndUserInfoKey`.
    private var keyboardFrameInScreen: CGRect?
    private let haptics = UIImpactFeedbackGenerator(style: .light)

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
        self.forcesDarkAppearance = environment.forcesDarkAppearance
        self.screenState = SplitScreenState(
            arrangement: SplitArrangement(first: saved.first, firstFraction: saved.firstFraction)
        )
        self.lastPersistedLayout = saved
        Motion.forcesReducedMotion = environment.forcesReducedMotion
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    // MARK: Vòng đời

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Design.Palette.toolbarBackground

        containerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(containerView)
        // Lớp duy nhất xử lý bàn phím. Không dùng `keyboardLayoutGuide`: sau khi xoay máy lúc bàn phím
        // đang mở, guide chỉ còn tính phần phím mà bỏ thanh phụ kiện (Xong, ∧ ∨) của WebKit, làm ô nhập
        // sát đáy bị che; khung trong thông báo bàn phím thì luôn gồm cả thanh đó.
        let bottom = containerView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        containerBottom = bottom
        NSLayoutConstraint.activate([
            containerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            containerView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            containerView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            bottom,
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
        updateActiveBadges(animated: false)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(keyboardWillChangeFrame),
                           name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardWillShow),
                           name: UIResponder.keyboardWillShowNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardDidShow),
                           name: UIResponder.keyboardDidShowNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardWillHide),
                           name: UIResponder.keyboardWillHideNotification, object: nil)
        center.addObserver(self, selector: #selector(appWillResignActive),
                           name: UIApplication.willResignActiveNotification, object: nil)

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.containerView.setNeedsLayout()
        }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateContainerBottom()
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        if forcesDarkAppearance { view.window?.overrideUserInterfaceStyle = .dark }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        // Kéo dở rồi xoay máy: kết thúc cử chỉ đúng cách, dọn nhãn tỉ lệ, hoàn tất chuyển động cũ.
        dividerView.cancelActivePan()
        layoutGeneration += 1
        settleLayoutAnimation()
        coordinator.animate(alongsideTransition: { [weak self] _ in
            self?.containerView.setNeedsLayout()
            self?.containerView.layoutIfNeeded()
        }, completion: { [weak self] _ in
            self?.finalizePaneVisibility()
        })
    }

    // MARK: Bố cục

    /// Trục dựa trên kích thước cửa sổ (view gốc), không phải vùng chứa đã bị bàn phím thu hẹp.
    private var currentAxis: SplitAxis { SplitAxis(windowSize: view.bounds.size) }

    /// Chiều dài vùng chứa theo trục chia khi không có bàn phím (đáy safe area).
    private func restingLength(for axis: SplitAxis, bounds: CGRect) -> CGFloat {
        guard axis == .vertical else { return bounds.width }
        return max(bounds.height, view.safeAreaLayoutGuide.layoutFrame.maxY - containerView.frame.minY)
    }

    private func layoutPanes(in bounds: CGRect) {
        let axis = currentAxis
        let headerHeight = panes[.a]?.headerHeight ?? metrics.headerHeight
        metrics.headerHeight = headerHeight
        // Thanh công cụ lớn theo Dynamic Type; phần web tối thiểu giữ nguyên (106 pt khi xem, 236 pt khi gõ).
        metrics.minimumPaneHeight = headerHeight + 106
        metrics.minimumTypingHeight = headerHeight + 236

        let arrangement = screenState.arrangement
        let result = SplitLayoutEngine.layout(SplitLayoutInput(
            bounds: bounds, axis: axis, arrangement: arrangement, keyboard: screenState.keyboard,
            metrics: metrics, restingLength: restingLength(for: axis, bounds: bounds)
        ))
        if let maximized = arrangement.maximized, let pane = panes[maximized] {
            // Khung phóng to nằm trên để che dần khung kia, không có hai trang chạy đè lên nhau.
            containerView.bringSubviewToFront(pane)
            containerView.bringSubviewToFront(dividerView)
        }
        for id in SessionID.allCases {
            panes[id]?.apply(result.layout(for: id, in: arrangement), isMaximized: arrangement.maximized == id)
        }
        if let dividerFrame = result.divider {
            dividerView.isHidden = false
            dividerView.axis = axis
            dividerView.frame = dividerFrame
            dividerView.grabOverhangBefore = result.first.presentation == .full ? Design.Metrics.dividerGrabOverhang : 0
        } else {
            dividerView.isHidden = true
        }
        lastAppliedFirstFraction = result.appliedFirstFraction
        updateDividerAccessibilityValue(axis: axis)
        if dividerView.isDragging {
            dividerView.showRatio(SplitRatio.label(firstFraction: lastAppliedFirstFraction))
        }
    }

    /// Áp dụng ý định bố cục mới. Chuyển động đang chạy dừng tại trạng thái đang hiển thị
    /// và trở thành điểm bắt đầu; với Reduce Motion, bố cục đổi ngay không trượt hay phóng.
    private func applyLayout(_ animation: LayoutAnimation) {
        layoutGeneration += 1
        let generation = layoutGeneration
        settleLayoutAnimation()
        containerView.setNeedsLayout()
        guard animation != .none, view.window != nil, !Motion.isReduced else {
            containerView.layoutIfNeeded()
            finalizePaneVisibility()
            return
        }
        let animator = UIViewPropertyAnimator(duration: animation.duration, curve: .easeInOut) { [weak self] in
            self?.containerView.layoutIfNeeded()
        }
        animator.addCompletion { [weak self] _ in
            guard let self, generation == self.layoutGeneration else { return }
            self.layoutAnimator = nil
            self.finalizePaneVisibility()
        }
        layoutAnimator = animator
        animator.startAnimation()
    }

    /// Dừng chuyển động bố cục đang chạy, giữ nguyên những gì đang hiển thị làm trạng thái thật.
    private func settleLayoutAnimation() {
        guard let animator = layoutAnimator else { return }
        layoutAnimator = nil
        guard animator.state == .active else { return }
        animator.stopAnimation(false)
        animator.finishAnimation(at: .current)
    }

    private func finalizePaneVisibility() {
        panes.values.forEach { $0.finalizeVisibility() }
    }

    private func persistLayoutIfNeeded() {
        let layout = screenState.persistedLayout
        guard layout != lastPersistedLayout else { return }
        settings.saveLayout(layout)
        lastPersistedLayout = layout
    }

    // MARK: Khung đang dùng

    private func setActive(_ id: SessionID) {
        guard id != activeSessionID else { return }
        activeSessionID = id
        updateActiveBadges(animated: true)
    }

    private func updateActiveBadges(animated: Bool) {
        for (id, pane) in panes {
            pane.header.setActive(id == activeSessionID, animated: animated)
        }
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
            // Chuyển động đang chạy dừng tại chỗ đang hiển thị và trở thành điểm bắt đầu.
            layoutGeneration += 1
            settleLayoutAnimation()
            screenState.beginDividerDrag()
            // Neo theo điểm ngón tay chạm xuống (trước ngưỡng nhận cử chỉ) so với tâm thanh chia,
            // để tay nắm giữ đúng vị trí tương đối dưới ngón tay suốt lượt kéo.
            let touchDown = dividerView.touchDownLocation.map { dividerView.convert($0, to: containerView) }
                ?? location
            let center = axis == .vertical ? dividerView.frame.midY : dividerView.frame.midX
            dragAnchorOffset = (axis == .vertical ? touchDown.y : touchDown.x) - center
            dividerView.setDragging(true)
            haptics.prepare()
            followFinger(to: position, axis: axis)
        case .changed:
            followFinger(to: position, axis: axis)
        case .ended:
            dividerView.setDragging(false)
            if screenState.endDividerDrag() {
                applyLayout(.snap)
                haptics.impactOccurred()
            }
            persistLayoutIfNeeded()
        case .cancelled, .failed:
            // Kéo bị hủy: trả lại bố cục trước khi kéo, không lưu.
            dividerView.setDragging(false)
            screenState.cancelDividerDrag()
            applyLayout(.snap)
        default:
            break
        }
    }

    /// Bám theo ngón tay: chỉ đổi frame, không chuyển động, không ghi UserDefaults.
    private func followFinger(to position: CGFloat, axis: SplitAxis) {
        let fraction = SplitLayoutEngine.firstFraction(
            forDividerCenter: position - dragAnchorOffset, in: containerView.bounds, axis: axis, metrics: metrics
        )
        screenState.dragDivider(toFirstFraction: fraction)
        containerView.setNeedsLayout()
        containerView.layoutIfNeeded()
    }

    private func stepDivider(by direction: Int) {
        let axis = currentAxis
        let length = axis == .vertical ? containerView.bounds.height : containerView.bounds.width
        let range = SplitLayoutEngine.allowedFirstFractionRange(
            usableLength: max(0, length - metrics.dividerThickness), axis: axis, metrics: metrics
        )
        let target = lastAppliedFirstFraction + Double(direction) * SplitRatio.accessibilityStep
        screenState.dragDivider(toFirstFraction: min(max(target, range.lowerBound), range.upperBound))
        applyLayout(.none)
        persistLayoutIfNeeded()
    }

    private func updateDividerAccessibilityValue(axis: SplitAxis) {
        let arrangement = screenState.arrangement
        let percent = SplitRatio.percentages(firstFraction: lastAppliedFirstFraction)
        let firstName = axis == .vertical ? "trên" : "trái"
        let secondName = axis == .vertical ? "dưới" : "phải"
        dividerView.accessibilityValue = "Khung \(firstName) \(arrangement.first.label) \(percent.first)%, "
            + "khung \(secondName) \(arrangement.second.label) \(percent.second)%"
    }

    @objc private func appWillResignActive() {
        // Chuyển nền hoặc mất focus giữa lúc kéo: hủy cử chỉ, dọn nhãn tỉ lệ.
        dividerView.cancelActivePan()
    }

    // MARK: Lệnh bố cục

    private func equalize() {
        let before = screenState.arrangement
        screenState.equalize()
        applyLayout(.snap)
        if screenState.arrangement != before { haptics.impactOccurred() }
        persistLayoutIfNeeded()
    }

    /// Đổi chỗ chỉ đổi vị trí hai phiên. Bố cục cập nhật gọn (không cho hai trang trượt đè nhau,
    /// không dùng ảnh chụp), nhãn A/B chuyển nhẹ để mắt theo kịp.
    private func swapPanes() {
        screenState.swapPositions()
        applyLayout(.none)
        panes.values.forEach { $0.header.emphasizeBadge() }
        persistLayoutIfNeeded()
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    private func toggleMaximize(_ id: SessionID) {
        let hiddenID = id.other
        if screenState.arrangement.maximized != id, focusedField()?.id == hiddenID {
            // Không để con trỏ nhập ở lại trong khung sắp bị ẩn.
            panes[hiddenID]?.endEditing(true)
        }
        screenState.toggleMaximize(id)
        applyLayout(.resize)
        UIAccessibility.post(notification: .layoutChanged, argument: panes[id])
    }

    // MARK: Bàn phím

    /// Phần đáy màn hình bị bàn phím (kể cả thanh phụ kiện) che, theo tọa độ của view gốc.
    private var keyboardOverlap: CGFloat {
        guard let frame = keyboardFrameInScreen, let window = view.window else { return 0 }
        let local = view.convert(frame, from: window.screen.coordinateSpace)
        // Khung cũ của hướng màn hình trước, hoặc bàn phím đã trượt khỏi màn hình: không che gì.
        guard local.intersects(view.bounds), local.maxY >= view.bounds.maxY - 1 else { return 0 }
        return max(0, view.bounds.maxY - local.minY)
    }

    private func updateContainerBottom() {
        let inset = max(view.safeAreaInsets.bottom, keyboardOverlap)
        guard let containerBottom, containerBottom.constant != -inset else { return }
        containerBottom.constant = -inset
    }

    /// Mọi lần bàn phím hiện, ẩn, đổi kích thước hay đổi thanh phụ kiện. Vùng chứa đổi đáy theo đúng
    /// thời lượng và đường cong của bàn phím; engine bố cục chạy trong cùng khối chuyển động đó.
    @objc private func keyboardWillChangeFrame(_ notification: Notification) {
        guard let info = notification.userInfo,
              let frame = info[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        keyboardFrameInScreen = frame
        if keyboardOverlap > 0 {
            keyboardHideIsPending = false
            updateKeyboardContext(isVisible: true, animated: false)
        }
        updateContainerBottom()
        let duration = info[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0
        guard duration > 0, view.window != nil else {
            view.layoutIfNeeded()
            return
        }
        let curve = info[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 7
        UIView.animate(
            withDuration: duration, delay: 0,
            options: [UIView.AnimationOptions(rawValue: curve << 16), .beginFromCurrentState, .allowUserInteraction]
        ) {
            self.view.layoutIfNeeded()
        }
    }

    @objc private func keyboardWillShow(_ notification: Notification) {
        keyboardHideIsPending = false
        updateKeyboardContext(isVisible: true, animated: false)
    }

    @objc private func keyboardDidShow(_ notification: Notification) {
        keyboardHideIsPending = false
        // Xác nhận lại trường đang nhập (ví dụ vừa chuyển từ ô nhập A sang ô nhập B).
        updateKeyboardContext(isVisible: true, animated: true)
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
        // Chờ một vòng: nếu con trỏ chỉ chuyển sang trường khác, bàn phím hiện lại ngay và
        // bố cục không nhảy về tỉ lệ cũ ở giữa chừng. Trong lúc đó, vùng chứa lớn dần theo bàn phím
        // và engine tự hội tụ về đúng bố cục người dùng đã chọn.
        keyboardHideIsPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.keyboardHideIsPending else { return }
            self.keyboardHideIsPending = false
            guard self.focusedField() == nil else { return }
            self.updateKeyboardContext(isVisible: false, animated: true)
        }
    }

    private func updateKeyboardContext(isVisible: Bool, animated: Bool) {
        var next = screenState
        if isVisible {
            let focus = focusedField()
            next.keyboardDidAppear(focused: focus?.id, field: focus?.field ?? .webContent)
            if let id = focus?.id { setActive(id) }
        } else {
            next.keyboardDidDisappear()
        }
        guard next != screenState else { return }
        screenState = next
        if animated {
            applyLayout(.resize)
        } else {
            containerView.setNeedsLayout()
        }
    }

    /// Khung và loại trường đang giữ con trỏ nhập, nếu có.
    private func focusedField() -> (id: SessionID, field: KeyboardContext.Field)? {
        guard let responder = UIResponder.currentFirstResponder() as? UIView else { return nil }
        for id in SessionID.allCases {
            guard let pane = panes[id], responder.isDescendant(of: pane) else { continue }
            return (id, responder.isDescendant(of: pane.header) ? .address : .webContent)
        }
        return nil
    }

    // MARK: Menu Thêm

    private func menuElements(for id: SessionID) -> [UIMenuElement] {
        guard let session = sessions[id], let pane = panes[id] else { return [] }
        let state = session.state
        let arrangement = screenState.arrangement
        let isMaximized = arrangement.maximized == id
        let isBalanced = arrangement.maximized == nil
            && abs(arrangement.fraction(of: id) - SplitRatio.balanced) < 0.001

        var navigation: [UIMenuElement] = []
        if pane.header.collapsesBackButton {
            // Hàng điều khiển hẹp: Quay lại chuyển vào đây.
            navigation.append(UIAction(
                title: "Quay lại", image: UIImage(systemName: "chevron.backward"),
                attributes: state.canGoBack ? [] : .disabled
            ) { [weak session] _ in session?.goBack() })
        }
        navigation.append(UIAction(
            title: "Tiến", image: UIImage(systemName: "chevron.forward"),
            attributes: state.canGoForward ? [] : .disabled
        ) { [weak session] _ in session?.goForward() })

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
        let share = UIAction(
            title: "Chia sẻ", image: UIImage(systemName: "square.and.arrow.up"),
            attributes: externalURL == nil ? .disabled : []
        ) { [weak self] _ in
            if let externalURL { self?.share(externalURL, from: id) }
        }
        let openExternally = UIAction(
            title: "Mở liên kết bên ngoài",
            subtitle: "Phiên đăng nhập bên ngoài có thể khác khung \(id.label)",
            image: UIImage(systemName: "safari"),
            attributes: externalURL == nil ? .disabled : []
        ) { [weak self] _ in
            if let externalURL { self?.openExternally(externalURL) }
        }

        // Lệnh xóa tách riêng ở cuối và gọi đúng tên hồ sơ, kể cả sau khi đổi chỗ.
        let clear = UIAction(
            title: "Xóa dữ liệu khung \(id.label)", image: UIImage(systemName: "trash"),
            attributes: state.isClearingData ? [.destructive, .disabled] : .destructive
        ) { [weak self] _ in self?.confirmClearData(for: id) }

        return [
            UIMenu(options: .displayInline, children: navigation),
            UIMenu(options: .displayInline, children: [maximize, swap, equalize]),
            UIMenu(options: .displayInline, children: [share, openExternally]),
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
    func paneViewDidReceiveInteraction(_ pane: PaneView) {
        setActive(pane.session.id)
    }

    func paneViewDidBeginEditing(_ pane: PaneView) {
        setActive(pane.session.id)
        // Khi bàn phím đã mở sẵn (chuyển từ khung kia sang), cập nhật trường đang nhập ngay.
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
