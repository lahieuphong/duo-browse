import UIKit
import WebKit

/// Màn hình hai khung. Sở hữu đúng hai khung A và B (mỗi khung một `PaneTabs` với các tab của nó)
/// cùng hai container lâu dài.
///
/// Kéo, xoay, đổi chỗ, phóng to, đổi tab hay mở danh sách tab chỉ đổi frame hoặc đổi web view
/// được gắn; không tạo lại web view, không gọi load/reload.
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
    private let tabs: [SessionID: PaneTabs]
    private let libraries: [SessionID: ProfileLibrary]
    /// Cặp website của đúng bộ hồ sơ A/B (một tệp chung, không ghi vào từng hồ sơ).
    private let pairs: PairLibrary
    private let pairMapping: PairAddressMapping
    private var pairRequests = PairOpenRequests()
    private let classifier: AddressClassifier
    private let shortcuts: [StartPageView.Shortcut]
    private let forcesDarkAppearance: Bool
    private var screenState: SplitScreenState
    private var lastPersistedLayout: LayoutSettings
    private var lastAppliedFirstFraction = SplitRatio.balanced
    /// Bố cục đang hiển thị, để bước kéo không đổi frame hay phần trăm nào không phải dàn lại hai khung.
    private var appliedLayout: SplitLayoutResult?
    /// Tối đa ba cặp ghim đầu, chỉ tính lại khi danh sách cặp đổi (không theo nhịp tiến độ tải hay đổi tab).
    private var pinnedPairsCache: [WebsitePair]?
    /// Trục đã dùng cho mô tả vị trí trong cặp ghim của trang bắt đầu.
    private var startPagePairsAxis: SplitAxis?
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
    /// Lớp che nội dung riêng tư khi app rời trạng thái hoạt động (ảnh trong trình chuyển app).
    private var privacyCover: UIView?

    init(environment: AppEnvironment) {
        let settings = SettingsStore(defaults: environment.defaults)
        let profiles = settings.profileIDs()
        let classifier = environment.addressClassifier
        let factory = WebViewFactory(servesTestPages: environment.servesTestPages)
        var tabs: [SessionID: PaneTabs] = [:]
        var libraries: [SessionID: ProfileLibrary] = [:]
        for id in SessionID.allCases {
            let library = ProfileLibrary(profileID: profiles[id], rootDirectory: environment.libraryDirectory)
            libraries[id] = library
            tabs[id] = PaneTabs(pane: id, profileID: profiles[id], library: library, classifier: classifier,
                                factory: factory)
        }
        let saved = settings.loadLayout()
        self.settings = settings
        self.tabs = tabs
        self.libraries = libraries
        pairs = PairLibrary(profiles: profiles, rootDirectory: environment.libraryDirectory)
        pairMapping = PairAddressMapping(mapsTestPages: environment.servesTestPages)
        self.classifier = classifier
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
            guard let paneTabs = tabs[id] else { continue }
            let pane = PaneView(paneID: id, session: paneTabs.current, shortcuts: shortcuts)
            pane.delegate = self
            paneTabs.delegate = self
            pane.startPage.onShowPairs = { [weak self] in self?.presentPairs(from: id) }
            pane.startPage.onOpenPair = { [weak self] pairID in self?.openPair(pairID) }
            containerView.addSubview(pane)
            panes[id] = pane
            updateTabIndicators(for: id)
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
        center.addObserver(self, selector: #selector(appDidBecomeActive),
                           name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(tabsDidChange(_:)), name: PaneTabs.didChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(libraryDidChange(_:)),
                           name: ProfileLibrary.didChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(pairsDidChange), name: PairLibrary.didChangeNotification,
                           object: pairs)
        // Đọc dấu trang, lịch sử và cặp website ngoài main thread; trước khi đọc xong, không ghi gì.
        // Không tự mở cặp nào khi khởi động.
        Task { [libraries, pairs] in
            for id in SessionID.allCases { await libraries[id]?.load() }
            await pairs.load()
        }
        updateStartPagePairs()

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

    private func layoutInput(in bounds: CGRect) -> SplitLayoutInput {
        let axis = currentAxis
        let headerHeight = panes[.a]?.headerHeight ?? metrics.headerHeight
        metrics.headerHeight = headerHeight
        // Thanh công cụ lớn theo Dynamic Type; phần web tối thiểu giữ nguyên (106 pt khi xem, 236 pt khi gõ).
        metrics.minimumPaneHeight = headerHeight + 106
        metrics.minimumTypingHeight = headerHeight + 236
        return SplitLayoutInput(
            bounds: bounds, axis: axis, arrangement: screenState.arrangement, keyboard: screenState.keyboard,
            metrics: metrics, restingLength: restingLength(for: axis, bounds: bounds)
        )
    }

    private func layoutPanes(in bounds: CGRect) {
        PerfProbe.count(.layoutPass)
        let signpost = PerfProbe.signposter.beginInterval("LayoutPass")
        defer { PerfProbe.signposter.endInterval("LayoutPass", signpost) }
        let input = layoutInput(in: bounds)
        let axis = input.axis
        let arrangement = input.arrangement
        let result = SplitLayoutEngine.layout(input)
        appliedLayout = result
        if axis != startPagePairsAxis {
            // Xoay máy: mô tả vị trí trong cặp ghim (trên/dưới ↔ trái/phải) theo trục mới.
            UIView.performWithoutAnimation { updateStartPagePairs() }
        }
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
        // Khung dừng ở vị trí giữa chừng, khác bố cục đích đã tính: bước kéo kế tiếp phải dàn lại.
        appliedLayout = nil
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
        followDrag(toFirstFraction: fraction)
    }

    private func followDrag(toFirstFraction fraction: Double) {
        let signpost = PerfProbe.signposter.beginInterval("DividerFollow")
        defer { PerfProbe.signposter.endInterval("DividerFollow", signpost) }
        screenState.dragDivider(toFirstFraction: fraction)
        // Bước kéo dưới một điểm hoặc vượt giới hạn 25–75% cho đúng bố cục đang hiển thị (độ dài làm tròn tới điểm,
        // tỉ lệ suy ra từ độ dài): không dàn lại hai khung, chỉ giữ nhãn tỉ lệ đúng ngay từ lúc chạm.
        if let appliedLayout, !containerView.layer.needsLayout(),
           SplitLayoutEngine.layout(layoutInput(in: containerView.bounds)) == appliedLayout {
            dividerView.showRatio(SplitRatio.label(firstFraction: lastAppliedFirstFraction))
            return
        }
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
        PerfProbe.count(.dividerAccessibilityUpdate)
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
        showPrivacyCoverIfNeeded()
    }

    @objc private func appDidBecomeActive() {
        privacyCover?.removeFromSuperview()
        privacyCover = nil
    }

    /// Có tab riêng tư ở bất kỳ khung nào: che toàn bộ cửa sổ (kể cả danh sách tab và ô địa chỉ đang mở)
    /// trước khi hệ thống chụp ảnh cho trình chuyển app.
    private func showPrivacyCoverIfNeeded() {
        guard privacyCover == nil, tabs.values.contains(where: \.hasPrivateSession), let window = view.window
        else { return }
        let cover = PrivacyCoverView(frame: window.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(cover)
        cover.layoutIfNeeded()
        privacyCover = cover
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Chỉ giải phóng phần phụ; không đóng tab nào, nhất là tab đang gõ. WebKit tự thu hồi tiến trình
        // của tab nền khi cần, và tab bị dừng sẽ báo Thử lại ngay trong tab đó.
        tabs.values.forEach { $0.releaseAuxiliaryResources() }
        pinnedPairsCache = nil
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
        updateStartPagePairs()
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
        updateStartPagePairs()
        UIAccessibility.post(notification: .layoutChanged, argument: panes[id])
    }

    // MARK: Bàn phím

    /// Phần đáy màn hình bị bàn phím (kể cả thanh phụ kiện) che, theo tọa độ của view gốc.
    private var keyboardOverlap: CGFloat { overlap(ofKeyboardFrame: keyboardFrameInScreen) }

    private func overlap(ofKeyboardFrame frame: CGRect?) -> CGFloat {
        guard let frame, let window = view.window else { return 0 }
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
        // Bàn phím của một màn hình đang trình bày (ví dụ ô tìm dấu trang): màn hình đó tự tránh bàn phím,
        // vùng chứa hai khung không bù thêm lần nữa. Bàn phím ẩn đi thì luôn được ghi nhận.
        if keyboardBelongsToPresentedScreen, overlap(ofKeyboardFrame: frame) > 0 { return }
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

    /// Có màn hình đang trình bày và con trỏ nhập không nằm trong hai khung.
    private var keyboardBelongsToPresentedScreen: Bool {
        presentedViewController != nil && focusedField() == nil
    }

    @objc private func keyboardWillShow(_ notification: Notification) {
        guard !keyboardBelongsToPresentedScreen else { return }
        keyboardHideIsPending = false
        updateKeyboardContext(isVisible: true, animated: false)
    }

    @objc private func keyboardDidShow(_ notification: Notification) {
        guard !keyboardBelongsToPresentedScreen else { return }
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

    // MARK: Tab và chỉ báo

    /// Tab đã ghim lúc mở menu/hộp thoại, chỉ khi nó vẫn là tab đang hiển thị của đúng khung đó.
    private func pinnedSession(_ id: SessionID, _ tabID: TabID) -> BrowserSession? {
        guard let paneTabs = tabs[id], !paneTabs.isClearingData, let session = paneTabs.session(for: tabID),
              session === paneTabs.current, !session.isClosed
        else { return nil }
        return session
    }

    private func updateTabIndicators(for id: SessionID) {
        PerfProbe.count(.tabIndicatorUpdate)
        guard let paneTabs = tabs[id], let header = panes[id]?.header else { return }
        let group = paneTabs.currentGroup
        header.setTabs(count: paneTabs.count(in: group), isPrivate: group == .private)
        updateBookmarkIndicator(for: id)
    }

    private func updateBookmarkIndicator(for id: SessionID) {
        guard let session = tabs[id]?.current, let library = libraries[id] else { return }
        let bookmarked = !session.isPrivate && library.bookmarks.bookmark(for: session.state.url) != nil
        panes[id]?.header.setBookmarked(bookmarked)
    }

    @objc private func tabsDidChange(_ notification: Notification) {
        guard let paneTabs = notification.object as? PaneTabs, tabs[paneTabs.pane] === paneTabs else { return }
        updateTabIndicators(for: paneTabs.pane)
        updateStartPagePairs()
        closePairScreensIfUnavailable()
    }

    @objc private func pairsDidChange() {
        pinnedPairsCache = nil
        updateStartPagePairs()
    }

    @objc private func libraryDidChange(_ notification: Notification) {
        guard let library = notification.object as? ProfileLibrary,
              let id = SessionID.allCases.first(where: { libraries[$0] === library })
        else { return }
        updateBookmarkIndicator(for: id)
    }

    // MARK: Màn hình phụ

    /// `opensLarge`: biểu mẫu nhiều phần (trình sửa cặp) mở cao hết cỡ, như khi mở từ danh sách cặp; nửa màn
    /// hình trên iPhone SE chỉ thấy được hai ô.
    private func presentSheet(_ root: UIViewController, showsToolbar: Bool = false, opensLarge: Bool = false,
                              from source: UIView?) {
        guard presentedViewController == nil, view.window != nil else { return }
        // Kết thúc nhập trong hai khung (bản nháp vẫn được giữ) để chỉ còn một lớp tránh bàn phím.
        view.endEditing(true)
        let navigation = UINavigationController(rootViewController: root)
        navigation.isToolbarHidden = !showsToolbar
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = opensLarge ? [.large()] : [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        navigation.popoverPresentationController?.sourceView = source
        present(navigation, animated: true)
    }

    private func presentTabList(for id: SessionID) {
        guard let paneTabs = tabs[id], !paneTabs.isClearingData else { return }
        setActive(id)
        presentSheet(TabListViewController(tabs: paneTabs), showsToolbar: true, from: panes[id]?.header.tabsButton)
    }

    private func presentBookmarks(for id: SessionID, tabID: TabID) {
        guard let session = pinnedSession(id, tabID), !session.isPrivate, let library = libraries[id] else { return }
        let list = BookmarkListViewController(pane: id, library: library, classifier: classifier, navigator: self)
        presentSheet(list, from: panes[id]?.header.moreButton)
    }

    private func presentHistory(for id: SessionID, tabID: TabID) {
        guard let session = pinnedSession(id, tabID), !session.isPrivate, let library = libraries[id] else { return }
        presentSheet(HistoryListViewController(pane: id, library: library, navigator: self), showsToolbar: true,
                     from: panes[id]?.header.moreButton)
    }

    /// Thêm hoặc sửa dấu trang cho trang của tab thường đang xem. Trang không lưu được (không phải
    /// HTTPS, trang nội bộ, có dấu hiệu chứa mã đăng nhập) thì không điền sẵn cả địa chỉ lẫn tiêu đề.
    private func presentBookmarkEditor(for id: SessionID, tabID: TabID) {
        guard let session = pinnedSession(id, tabID), !session.isPrivate, let library = libraries[id] else { return }
        let url = session.state.showsStartPage ? nil : session.state.url
        let storable = url.flatMap { URLSafetyPolicy.isStorable($0) ? $0 : nil }
        let existing = library.bookmarks.bookmark(for: storable)
        let editor = BookmarkEditorViewController(
            pane: id, library: library, classifier: classifier, editing: existing,
            suggestedTitle: existing?.title ?? storable.flatMap { _ in URLSafetyPolicy.cleanedTitle(session.state.title) },
            suggestedURL: existing?.url ?? storable,
            note: url != nil && storable == nil ? "Trang đang xem không lưu được nên không được điền sẵn." : nil
        )
        presentSheet(editor, from: panes[id]?.header.moreButton)
    }

    // MARK: Menu Thêm

    private func menuElements(for id: SessionID) -> [UIMenuElement] {
        guard let paneTabs = tabs[id], let pane = panes[id], let library = libraries[id], !paneTabs.isClearingData
        else { return [] }
        let session = paneTabs.current
        let tabID = session.tabID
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
            ) { [weak self] _ in self?.pinnedSession(id, tabID)?.goBack() })
        }
        navigation.append(UIAction(
            title: "Tiến", image: UIImage(systemName: "chevron.forward"),
            attributes: state.canGoForward ? [] : .disabled
        ) { [weak self] _ in self?.pinnedSession(id, tabID)?.goForward() })
        if pane.header.collapsesTabsButton {
            let count = paneTabs.count(in: paneTabs.currentGroup)
            navigation.append(UIAction(
                title: "Các tab (\(count))", image: UIImage(systemName: "square.on.square")
            ) { [weak self] _ in self?.presentTabList(for: id) })
        }

        var groups = [UIMenu(options: .displayInline, children: navigation)]

        if !session.isPrivate {
            // Tab riêng tư không tạo/sửa dấu trang và không hiện thư viện của hồ sơ thường.
            let isBookmarked = library.bookmarks.bookmark(for: state.url) != nil
            let bookmark = UIAction(
                title: isBookmarked ? "Sửa dấu trang" : "Thêm dấu trang",
                image: UIImage(systemName: isBookmarked ? "star.fill" : "star"),
                attributes: library.bookmarksHealth.allowsWriting ? [] : .disabled
            ) { [weak self] _ in self?.presentBookmarkEditor(for: id, tabID: tabID) }
            let bookmarks = UIAction(title: "Dấu trang", image: UIImage(systemName: "book")) { [weak self] _ in
                self?.presentBookmarks(for: id, tabID: tabID)
            }
            let history = UIAction(title: "Lịch sử", image: UIImage(systemName: "clock")) { [weak self] _ in
                self?.presentHistory(for: id, tabID: tabID)
            }
            groups.append(UIMenu(options: .displayInline, children: [bookmark, bookmarks, history] + pairMenuElements(from: id)))
        }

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
        groups.append(UIMenu(options: .displayInline, children: [maximize, swap, equalize]))

        let externalURL = state.externalURL
        let share = UIAction(
            title: "Chia sẻ", image: UIImage(systemName: "square.and.arrow.up"),
            attributes: externalURL == nil ? .disabled : []
        ) { [weak self] _ in
            if let externalURL { self?.share(externalURL, from: id, tabID: tabID) }
        }
        let openExternally = UIAction(
            title: "Mở liên kết bên ngoài",
            subtitle: session.isPrivate
                ? "Liên kết sẽ rời chế độ riêng tư"
                : "Phiên đăng nhập bên ngoài có thể khác khung \(id.label)",
            image: UIImage(systemName: "safari"),
            attributes: externalURL == nil ? .disabled : []
        ) { [weak self] _ in
            if let externalURL { self?.openExternally(externalURL, from: id, tabID: tabID) }
        }
        groups.append(UIMenu(options: .displayInline, children: [share, openExternally]))

        // Nhóm cuối: thông tin quyền riêng tư (ở cả tab thường lẫn riêng tư), rồi lệnh xóa luôn nằm cuối cùng
        // và gọi đúng tên hồ sơ, kể cả sau khi đổi chỗ.
        let privacy = UIAction(title: "Quyền riêng tư", image: UIImage(systemName: "hand.raised")) { [weak self] _ in
            self?.presentPrivacyInfo(for: id)
        }
        let clear = UIAction(
            title: "Xóa dữ liệu khung \(id.label)", image: UIImage(systemName: "trash"), attributes: .destructive
        ) { [weak self] _ in self?.confirmClearData(for: id) }
        groups.append(UIMenu(options: .displayInline, children: [privacy, clear]))
        return groups
    }

    /// Chỉ đọc nội dung có sẵn trong app: không tải trang, không ghi lịch sử.
    private func presentPrivacyInfo(for id: SessionID) {
        presentSheet(PrivacyInfoViewController(), from: panes[id]?.header.moreButton)
    }

    /// Liên kết từ tab riêng tư chỉ rời app sau khi người dùng xác nhận rõ ràng.
    private func confirmLeavingPrivateMode(
        from id: SessionID, tabID: TabID, action: String, then perform: @escaping @MainActor () -> Void
    ) {
        guard let session = pinnedSession(id, tabID) else { return }
        guard session.isPrivate else {
            perform()
            return
        }
        let alert = UIAlertController(
            title: "Liên kết sẽ rời chế độ riêng tư",
            message: "Ứng dụng hoặc trang nhận liên kết không dùng kho dữ liệu tạm của tab riêng tư khung \(id.label) "
                + "và có thể lưu lại liên kết.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        alert.addAction(UIAlertAction(title: action, style: .default) { [weak self] _ in
            guard self?.pinnedSession(id, tabID) != nil else { return }
            perform()
        })
        present(alert, animated: true)
    }

    private func openExternally(_ url: URL, from id: SessionID, tabID: TabID) {
        guard url.scheme?.lowercased() == "https" else { return }
        confirmLeavingPrivateMode(from: id, tabID: tabID, action: "Mở bên ngoài") {
            UIApplication.shared.open(url)
        }
    }

    private func share(_ url: URL, from id: SessionID, tabID: TabID) {
        confirmLeavingPrivateMode(from: id, tabID: tabID, action: "Chia sẻ") { [weak self] in
            guard let self, presentedViewController == nil else { return }
            view.endEditing(true)
            let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            controller.popoverPresentationController?.sourceView = panes[id]?.header.moreButton
            present(controller, animated: true)
        }
    }

    // MARK: Cặp website

    /// Lý do không dùng cặp lúc này. Một khung đang xem tab riêng tư (kể cả khi bị ẩn vì khung kia phóng to)
    /// thì ẩn mọi lệnh và hàng ghim của cặp ở cả hai khung; tab riêng tư nằm nền không ngăn.
    private var pairContextIssue: String? {
        for id in SessionID.allCases {
            guard let paneTabs = tabs[id] else { return "Khung \(id.label) chưa sẵn sàng." }
            if paneTabs.isClearingData { return "Khung \(id.label) đang xóa dữ liệu." }
            if paneTabs.currentGroup == .private { return "Khung \(id.label) đang ở tab riêng tư." }
            if paneTabs.profileID != pairs.profiles[id] { return "Hồ sơ của hai khung đã thay đổi." }
        }
        return nil
    }

    private var pairControllers: [SessionID: any PairPaneControlling] {
        tabs.mapValues { $0 as any PairPaneControlling }
    }

    private func pairMenuElements(from id: SessionID) -> [UIMenuElement] {
        guard pairContextIssue == nil else { return [] }
        let list = UIAction(title: "Cặp website", image: UIImage(systemName: "rectangle.split.1x2")) { [weak self] _ in
            self?.presentPairs(from: id)
        }
        let problems = pairCaptureStatus().problemMessages
        let subtitle: String? = problems.isEmpty ? nil : problems.joined(separator: " ")
        let saveCurrent = UIAction(
            title: "Lưu cặp hiện tại", subtitle: subtitle, image: UIImage(systemName: "square.and.arrow.down.on.square"),
            attributes: subtitle == nil && pairs.health.allowsWriting ? [] : .disabled
        ) { [weak self] _ in self?.presentPairEditorForCurrentPages(from: id) }
        return [list, saveCurrent]
    }

    private func presentPairs(from id: SessionID) {
        guard pairContextIssue == nil else { return }
        setActive(id)
        presentSheet(PairListViewController(library: pairs, classifier: classifier, navigator: self),
                     from: panes[id]?.header.moreButton)
    }

    /// Trình sửa nhận hai địa chỉ và bố cục tại đúng thời điểm này; trang có đổi sau đó cũng không tự cập nhật.
    private func presentPairEditorForCurrentPages(from id: SessionID) {
        guard pairContextIssue == nil else { return }
        let capture = capturePair()
        guard case .ready(let urls) = capture.urls, let urlA = urls[.a], let urlB = urls[.b] else { return }
        setActive(id)
        let editor = PairEditorViewController(
            library: pairs, classifier: classifier, navigator: self, purpose: .saveCurrent,
            values: .init(name: "", urlA: urlA.absoluteString, urlB: urlB.absoluteString, layout: capture.layout)
        )
        presentSheet(editor, opensLarge: true, from: panes[id]?.header.moreButton)
    }

    /// Bảng cặp đang mở mà bối cảnh không còn cho phép (ví dụ vừa chuyển sang tab riêng tư): đóng ngay để
    /// không lộ tên hay địa chỉ.
    private func closePairScreensIfUnavailable() {
        guard pairContextIssue != nil, let navigation = presentedViewController as? UINavigationController,
              navigation.viewControllers.first is PairListViewController
                || navigation.viewControllers.first is PairEditorViewController
        else { return }
        pairRequests.cancel()
        dismiss(animated: true)
    }

    private func finishOpeningPair(_ ticket: PairOpenRequests.Ticket) {
        guard pairRequests.claim(ticket) else { return }
        let signpost = PerfProbe.signposter.beginInterval("OpenPair")
        defer { PerfProbe.signposter.endInterval("OpenPair", signpost) }
        // Kiểm tra lại toàn bộ ngay trước khi áp dụng và áp dụng liền, không có khoảng chờ bất đồng bộ.
        switch PairOpener.open(ticket.pairID, library: pairs, panes: pairControllers, mapping: pairMapping) {
        case .success(let plan):
            applyPairLayout(plan.layout)
            if let pair = pairs.pair(id: plan.pairID) {
                UIAccessibility.post(notification: .announcement,
                                     argument: "Đã mở cặp \(pair.name): " + pair.placementDescription(axis: currentAxis))
            }
        case .failure(let rejection):
            let alert = UIAlertController(title: "Chưa mở cặp", message: rejection.message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            presentOnTop(alert)
        }
    }

    /// Áp dụng thứ tự và tỉ lệ của cặp đúng một lần: kết thúc lượt kéo, thoát phóng to, giữ hướng máy.
    /// Kéo lại thanh chia sau đó không sửa cặp đã lưu.
    private func applyPairLayout(_ layout: LayoutSettings) {
        dividerView.cancelActivePan()
        let wasMaximized = screenState.arrangement.maximized != nil
        screenState.apply(layout)
        applyLayout(wasMaximized ? .resize : .snap)
        persistLayoutIfNeeded()
        updateStartPagePairs()
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    /// Lối vào cặp trên trang bắt đầu. Khi cả hai khung ở trang bắt đầu, cặp ghim chỉ hiện một lần ở khung
    /// đầu tiên đang thấy; khung kia chỉ có lối vào danh sách.
    private func updateStartPagePairs() {
        PerfProbe.count(.startPagePairsUpdate)
        let available = pairContextIssue == nil
        let axis = currentAxis
        startPagePairsAxis = axis
        if available, pinnedPairsCache == nil {
            pinnedPairsCache = Array(pairs.pairs.pinned.prefix(3))
        }
        let pinned = available ? (pinnedPairsCache ?? []).map { pair in
            StartPageView.PinnedPair(
                id: pair.id, name: pair.name, hosts: "A · \(pair.host(of: .a))  B · \(pair.host(of: .b))",
                placement: pair.placementDescription(axis: axis)
            )
        } : []
        let arrangement = screenState.arrangement
        let visible = arrangement.maximized.map { [$0] } ?? [arrangement.first, arrangement.second]
        let host = visible.first { tabs[$0]?.current.state.showsStartPage == true }
        PerfProbe.count(.startPagePairsApplied)
        for id in SessionID.allCases {
            panes[id]?.startPage.setPairs(available: available, pinned: pinned, showsPinned: id == host)
        }
    }

    // MARK: Xóa dữ liệu khung

    private func confirmClearData(for id: SessionID) {
        guard let paneTabs = tabs[id], !paneTabs.isClearingData else { return }
        let label = id.label
        let alert = UIAlertController(
            title: "Xóa dữ liệu khung \(label)?",
            message: "Mọi tab thường và riêng tư của khung \(label) sẽ đóng. Cookie, dữ liệu đăng nhập, bộ nhớ đệm "
                + "và danh sách lịch sử của khung \(label) sẽ bị xóa. Dấu trang, cặp website đã lưu và khung "
                + "\(id.other.label) được giữ nguyên.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        alert.addAction(UIAlertAction(title: "Xóa dữ liệu khung \(label)", style: .destructive) { [weak self] _ in
            Task { await self?.clearData(for: id) }
        })
        present(alert, animated: true)
    }

    /// Xóa ở cấp khung rồi báo đúng kết quả trong tab trống mới của khung đó.
    func clearData(for id: SessionID) async {
        guard let paneTabs = tabs[id], let result = await paneTabs.clearAllData() else { return }
        reportClearResult(result.historyCleared, for: id)
    }

    private func reportClearResult(_ historyCleared: Bool, for id: SessionID) {
        guard let paneTabs = tabs[id] else { return }
        if historyCleared {
            paneTabs.current.show(.dataCleared(pane: id))
            UIAccessibility.post(notification: .announcement, argument: "Đã xóa dữ liệu khung \(id.label)")
            return
        }
        // Thông báo trong tab có nút Thử lại, nên vẫn thử lại được khi đang có màn hình khác mở.
        paneTabs.current.show(.historyNotCleared(pane: id))
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(
            title: "Chưa xóa xong dữ liệu khung \(id.label)",
            message: "Đã đóng mọi tab và xóa dữ liệu website của khung \(id.label), nhưng chưa xóa được danh sách "
                + "lịch sử trên máy. Thử xóa lịch sử lại?",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Để sau", style: .cancel))
        alert.addAction(UIAlertAction(title: "Thử lại", style: .default) { [weak self] _ in
            self?.retryClearingHistory(for: id)
        })
        present(alert, animated: true)
    }

    private func retryClearingHistory(for id: SessionID) {
        guard let library = libraries[id] else { return }
        Task { [weak self] in
            let cleared = await library.clearHistory()
            self?.reportClearResult(cleared, for: id)
        }
    }

    #if DEBUG
    // MARK: Kiểm thử

    /// Chỉ để unit test truy cập các tab của một khung.
    func paneTabs(for id: SessionID) -> PaneTabs? { tabs[id] }

    /// Chỉ để unit test truy cập danh sách cặp website và bố cục đang dùng.
    var pairLibrary: PairLibrary { pairs }
    var currentArrangement: SplitArrangement { screenState.arrangement }
    var currentLayout: LayoutSettings { screenState.persistedLayout }
    func toggleMaximizeForTesting(_ id: SessionID) { toggleMaximize(id) }
    func swapForTesting() { swapPanes() }

    /// Kiểm thử hiệu năng: lượt kéo thanh chia đi đúng đường của cử chỉ kéo (bắt đầu, bám theo ngón tay
    /// từng sự kiện, thả) nhưng không cần sự kiện chạm thật.
    func beginDividerDragForTesting() {
        layoutGeneration += 1
        settleLayoutAnimation()
        screenState.beginDividerDrag()
        dividerView.setDragging(true)
    }

    func dragDividerForTesting(toFirstFraction fraction: Double) {
        followDrag(toFirstFraction: fraction)
    }

    func endDividerDragForTesting() {
        dividerView.setDragging(false)
        if screenState.endDividerDrag() { applyLayout(.snap) }
        persistLayoutIfNeeded()
    }

    /// Cả lượt kéo trong một lần chạy đồng bộ (không trả vòng lặp chính giữa các bước).
    func simulateDividerDrag(throughFirstFractions fractions: [Double]) {
        beginDividerDragForTesting()
        fractions.forEach(dragDividerForTesting(toFirstFraction:))
        endDividerDragForTesting()
    }
    #endif
}

// MARK: - PaneViewDelegate

extension SplitBrowserViewController: PaneViewDelegate {
    func paneViewDidReceiveInteraction(_ pane: PaneView) {
        setActive(pane.paneID)
    }

    func paneViewDidBeginEditing(_ pane: PaneView) {
        setActive(pane.paneID)
        // Khi bàn phím đã mở sẵn (chuyển từ khung kia sang), cập nhật trường đang nhập ngay.
        guard screenState.keyboard != nil else { return }
        updateKeyboardContext(isVisible: true, animated: true)
    }

    func paneViewMenuElements(_ pane: PaneView) -> [UIMenuElement] {
        menuElements(for: pane.paneID)
    }

    func paneViewRequestsRestoreSplit(_ pane: PaneView) {
        guard screenState.arrangement.maximized != nil else { return }
        toggleMaximize(pane.paneID)
    }

    func paneViewRequestsTabList(_ pane: PaneView) {
        presentTabList(for: pane.paneID)
    }
}

// MARK: - PaneTabsDelegate

extension SplitBrowserViewController: PaneTabsDelegate {
    func paneTabsDidChangeCurrentTab(_ tabs: PaneTabs) {
        guard let pane = panes[tabs.pane] else { return }
        let signpost = PerfProbe.signposter.beginInterval("TabSwitch")
        defer { PerfProbe.signposter.endInterval("TabSwitch", signpost) }
        pane.setLocked(tabs.isClearingData)
        pane.display(tabs.current)
        updateTabIndicators(for: tabs.pane)
        updateStartPagePairs()
    }

    func paneTabs(_ tabs: PaneTabs, currentTabDidChangeState session: BrowserSession) {
        PerfProbe.count(.currentTabStateDelivered)
        let signpost = PerfProbe.signposter.beginInterval("StateUpdate")
        defer { PerfProbe.signposter.endInterval("StateUpdate", signpost) }
        // Chỉ tiến độ đổi: chỉ đường tiến độ được cập nhật. Dấu trang chỉ tra lại khi địa chỉ đổi; cặp ghim
        // của trang bắt đầu chỉ xét lại khi tab rời hoặc quay về trang bắt đầu.
        guard let change = panes[tabs.pane]?.render(), !change.isProgressOnly else { return }
        if change.addressChanged { updateBookmarkIndicator(for: tabs.pane) }
        if change.startPageChanged { updateStartPagePairs() }
    }

    func paneTabsDidBeginClearingData(_ tabs: PaneTabs) {
        panes[tabs.pane]?.setLocked(true)
    }

    func paneTabs(_ tabs: PaneTabs, present viewController: UIViewController, from session: BrowserSession) -> Bool {
        // Không trình bày khi màn hình khác đang mở hoặc nội dung riêng tư đang được che.
        guard view.window != nil, presentedViewController == nil, privacyCover == nil else { return false }
        present(viewController, animated: true)
        return true
    }

    func paneTabs(_ tabs: PaneTabs, openExternally url: URL, from session: BrowserSession) {
        openExternally(url, from: tabs.pane, tabID: session.tabID)
    }

    func paneTabsRequestsHistoryRetry(_ tabs: PaneTabs) {
        retryClearingHistory(for: tabs.pane)
    }
}

// MARK: - LibraryNavigator

extension SplitBrowserViewController: LibraryNavigator {
    /// Mở từ dấu trang/lịch sử trong tab hiện tại hoặc tab thường mới của đúng khung và hồ sơ đó.
    /// Địa chỉ được kiểm tra lại (kể cả khi đọc từ đĩa) rồi vẫn đi qua `AddressClassifier` khi tải.
    func openFromLibrary(_ url: URL, inNewTab: Bool, pane: SessionID, profileID: UUID) {
        guard let paneTabs = tabs[pane], paneTabs.profileID == profileID, !paneTabs.isClearingData,
              URLSafetyPolicy.isStorable(url)
        else { return }
        let target = inNewTab || paneTabs.current.isPrivate ? paneTabs.newTab(in: .normal) : paneTabs.current
        target.open(url)
    }
}

// MARK: - PairNavigator

extension SplitBrowserViewController: PairNavigator {
    func pairContextProblem() -> String? { pairContextIssue }

    func pairCaptureStatus() -> PairCapture.Outcome {
        PairCapture.capture(PairOpener.snapshots(pairControllers, mapping: pairMapping))
    }

    func capturePair() -> (urls: PairCapture.Outcome, layout: LayoutSettings) {
        // Đang kéo thanh chia: hủy lượt kéo theo cơ chế sẵn có để lấy bố cục đã chốt, không lấy vị trí dở.
        if screenState.isDraggingDivider { dividerView.cancelActivePan() }
        return (pairCaptureStatus(), screenState.persistedLayout)
    }

    func bookmarks(for id: SessionID) -> [Bookmark] {
        guard pairContextIssue == nil else { return [] }
        return libraries[id]?.bookmarks.items ?? []
    }

    /// Chạm lặp cùng một cặp khi lệnh trước còn chờ được gộp. Bảng đang mở được đóng trước; lệnh chỉ được
    /// áp dụng nếu vẫn là lệnh mới nhất khi bảng đã đóng.
    func openPair(_ id: UUID) {
        guard pairContextIssue == nil, let ticket = pairRequests.begin(id) else { return }
        guard let presented = presentedViewController else {
            finishOpeningPair(ticket)
            return
        }
        if presented.isBeingDismissed, let coordinator = presented.transitionCoordinator {
            // Bảng đang tự đóng: chờ đóng xong rồi mới kiểm tra lại và áp dụng. Vuốt đóng bị hủy (bảng ở lại)
            // thì bỏ lệnh, không mở cặp phía sau bảng.
            coordinator.animate(alongsideTransition: nil) { [weak self] context in
                guard let self else { return }
                if context.isCancelled {
                    if pairRequests.pending == ticket { pairRequests.cancel() }
                } else {
                    finishOpeningPair(ticket)
                }
            }
            return
        }
        dismiss(animated: true) { [weak self] in self?.finishOpeningPair(ticket) }
    }
}

// MARK: - Lớp che riêng tư

/// Che toàn bộ cửa sổ khi app rời trạng thái hoạt động mà còn tab riêng tư.
final class PrivacyCoverView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground
        accessibilityIdentifier = "privacyCover"
        accessibilityViewIsModal = true

        let icon = UIImageView(image: UIImage(systemName: "eye.slash.fill"))
        icon.tintColor = Design.Palette.privateAccent
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .largeTitle)
        let label = UILabel()
        label.text = "DuoBrowse đang che nội dung riêng tư"
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.textAlignment = .center
        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Design.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 32),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }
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
