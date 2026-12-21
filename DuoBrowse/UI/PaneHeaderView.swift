import UIKit

/// Thanh công cụ dùng chung cho cả khung A và B, đúng một hàng:
/// nhãn A/B (kèm biểu tượng Riêng tư khi đang xem tab riêng tư), Quay lại, ô địa chỉ co giãn,
/// Tải lại/Dừng, Chia lại (khi phóng to), Các tab (số tab của nhóm đang xem), Thêm.
/// Khi sửa địa chỉ, các nút phụ tạm thu lại và hiện Hủy trong chính hàng đó.
/// Ngay dưới hàng là đường tiến độ 2 pt được dành sẵn, nên nội dung web không bị đẩy.
final class PaneHeaderView: UIView, UITextFieldDelegate {
    let sessionID: SessionID
    let addressField: AddressTextField
    let backButton: UIButton
    let reloadButton: UIButton
    let restoreButton: UIButton
    let tabsButton: UIButton
    let moreButton: UIButton
    let cancelButton: UIButton

    var onBack: (@MainActor () -> Void)?
    var onReloadOrStop: (@MainActor () -> Void)?
    var onRestore: (@MainActor () -> Void)?
    var onShowTabs: (@MainActor () -> Void)?
    /// Trả về `true` nếu địa chỉ được chấp nhận và ô nên đóng bàn phím.
    var onSubmit: (@MainActor (String) -> Bool)?
    /// Trả về nội dung ban đầu khi bắt đầu sửa: bản nháp nếu có, nếu không là URL đầy đủ.
    var onBeginEditing: (@MainActor () -> (text: String, isDraft: Bool))?
    var onDraftChange: (@MainActor (String?) -> Void)?
    var onCancelEditing: (@MainActor () -> Void)?
    var menuProvider: (@MainActor () -> [UIMenuElement])?

    /// Hiện nút Chia lại khi khung đang phóng to: luôn có lối quay về hai khung.
    var showsRestoreButton = false {
        didSet {
            guard showsRestoreButton != oldValue else { return }
            updateControlVisibility()
        }
    }

    /// Khi hàng quá hẹp, Quay lại nằm trong menu Thêm để ô địa chỉ còn đủ chỗ.
    private(set) var collapsesBackButton = false
    /// Hẹp hơn nữa thì Các tab cũng nằm trong menu Thêm.
    private(set) var collapsesTabsButton = false
    /// Khung đang xóa dữ liệu: mọi lệnh tạm khóa.
    private(set) var isLocked = false
    private(set) var isShowingPrivateTab = false

    private let badge = UILabel()
    private let privateIndicator = UIImageView(image: UIImage(systemName: "eye.slash.fill"))
    private let stack: UIStackView
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let separator = UIView()
    private let progressPresenter = LoadingProgressPresenter()
    private var rowHeightConstraint: NSLayoutConstraint?
    private var badgeSizeConstraint: NSLayoutConstraint?
    private var isShowingStop = false
    private var isActive = false
    private var lastState: BrowserState?

    init(sessionID: SessionID) {
        self.sessionID = sessionID
        let name = "khung \(sessionID.label)"
        addressField = AddressTextField(identifier: "address.\(sessionID.rawValue)", accessibilityLabel: "Địa chỉ, \(name)")
        backButton = Self.makeIconButton(symbol: "chevron.backward", label: "Quay lại, \(name)",
                                         identifier: "back.\(sessionID.rawValue)")
        reloadButton = Self.makeIconButton(symbol: "arrow.clockwise", label: "Tải lại, \(name)",
                                           identifier: "reload.\(sessionID.rawValue)")
        restoreButton = Self.makeIconButton(symbol: "rectangle.split.1x2", label: "Chia lại hai khung, \(name)",
                                            identifier: "restore.\(sessionID.rawValue)")
        tabsButton = Self.makeIconButton(symbol: "1.square", label: "Các tab, \(name)",
                                         identifier: "tabs.\(sessionID.rawValue)")
        moreButton = Self.makeIconButton(symbol: "ellipsis.circle", label: "Thêm thao tác, \(name)",
                                         identifier: "more.\(sessionID.rawValue)")
        var cancelConfiguration = UIButton.Configuration.plain()
        cancelConfiguration.title = "Hủy"
        cancelConfiguration.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: Design.Spacing.s, bottom: 0, trailing: Design.Spacing.s
        )
        cancelButton = UIButton(configuration: cancelConfiguration)
        cancelButton.accessibilityIdentifier = "cancel.\(sessionID.rawValue)"
        cancelButton.accessibilityLabel = "Hủy sửa địa chỉ, \(name)"
        stack = UIStackView()
        super.init(frame: .zero)

        backgroundColor = Design.Palette.toolbarBackground
        tintColor = Design.Palette.accent
        // Giữ hàng điều khiển là một hàng ở cỡ chữ rất lớn; nội dung web vẫn theo cài đặt của trang.
        maximumContentSizeCategory = .accessibilityMedium

        configureBadge()
        configurePrivateIndicator()
        configureAddressField()
        configureButtons()
        configureLayout()

        progressPresenter.onDisplay = { [weak self] display in self?.showProgress(display) }
        registerForTraitChanges([
            UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self,
        ]) { (self: Self, _) in
            self.updateMetrics()
            self.updateBadgeAppearance()
        }
        updateMetrics()
        updateBadgeAppearance()
        setTabs(count: 1, isPrivate: false)
        updateControlVisibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    // MARK: Kích thước

    /// Chiều cao hàng điều khiển theo Dynamic Type, đã giới hạn để luôn là một hàng.
    private var rowHeight: CGFloat {
        let scaled = UIFontMetrics(forTextStyle: .body)
            .scaledValue(for: Design.Metrics.toolbarRowHeight, compatibleWith: traitCollection)
        return min(max(Design.Metrics.toolbarRowHeight, scaled.rounded(.up)), Design.Metrics.toolbarRowMaximumHeight)
    }

    /// Chiều cao toàn bộ thanh công cụ: hàng điều khiển cộng đường tiến độ.
    var preferredHeight: CGFloat { rowHeight + Design.Metrics.progressHeight }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let collapsesBack = width > 0 && width < Design.Metrics.compactToolbarWidth
        let collapsesTabs = width > 0 && width < Design.Metrics.narrowToolbarWidth
        if collapsesBack != collapsesBackButton || collapsesTabs != collapsesTabsButton {
            collapsesBackButton = collapsesBack
            collapsesTabsButton = collapsesTabs
            updateControlVisibility()
        }
    }

    // MARK: Trạng thái

    /// Khung vừa nhận tương tác: nhãn chữ đậm trên nền nhấn. Khung còn lại: nhãn viền.
    func setActive(_ active: Bool, animated: Bool) {
        guard active != isActive else { return }
        isActive = active
        guard animated, window != nil else {
            updateBadgeAppearance()
            return
        }
        UIView.transition(with: badge, duration: Design.Duration.label, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.updateBadgeAppearance()
        }
    }

    /// Chuyển nhẹ nhãn A/B sau khi đổi chỗ để mắt theo kịp hồ sơ ở vị trí mới.
    func emphasizeBadge() {
        guard window != nil else { return }
        badge.layer.removeAllAnimations()
        if Motion.isReduced {
            // Không phóng to/nảy: chỉ mờ rồi hiện lại.
            badge.alpha = 0.35
            UIView.animate(withDuration: Design.Duration.resize, delay: 0, options: [.allowUserInteraction]) {
                self.badge.alpha = 1
            }
            return
        }
        badge.transform = CGAffineTransform(scaleX: 1.2, y: 1.2)
        UIView.animate(withDuration: Design.Duration.resize, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.badge.transform = .identity
        }
    }

    func render(_ state: BrowserState) {
        defer { lastState = state }
        backButton.isEnabled = state.canGoBack && !isLocked
        moreButton.isEnabled = !isLocked
        tabsButton.isEnabled = !isLocked
        addressField.isEnabled = !isLocked

        if state.isLoading != isShowingStop || lastState == nil {
            // Dừng phải dùng được ngay, không chờ đường tiến độ.
            isShowingStop = state.isLoading
            reloadButton.configuration?.image = UIImage(systemName: state.isLoading ? "xmark" : "arrow.clockwise")
            reloadButton.accessibilityLabel = (state.isLoading ? "Dừng tải, " : "Tải lại, ") + "khung \(sessionID.label)"
        }
        reloadButton.isEnabled = !isLocked && (state.isLoading || state.url != nil)

        if !addressField.isEditing, state.url != lastState?.url || lastState == nil {
            showDisplayAddress(of: state)
        }
        progressPresenter.update(isLoading: state.isLoading, progress: state.progress)
    }

    /// Chỉ tiến độ tải đổi: cập nhật đường tiến độ, không đụng tới nút, ô địa chỉ hay biểu tượng.
    func renderProgress(_ state: BrowserState) {
        lastState = state
        progressPresenter.update(isLoading: state.isLoading, progress: state.progress)
    }

    func cancelEditing() {
        onCancelEditing?()
        addressField.resignFirstResponder()
    }

    /// Khung chuyển sang tab khác: kết thúc sửa địa chỉ (bản nháp vẫn nằm trong tab cũ), hủy hẹn giờ
    /// tiến độ của tab cũ. Lần `render` kế tiếp vẽ lại toàn bộ theo tab mới.
    func prepareForTabSwitch() {
        if addressField.isFirstResponder { addressField.resignFirstResponder() }
        lastState = nil
        progressPresenter.reset()
    }

    /// Số tab của nhóm đang xem và nhóm đó có phải Riêng tư không.
    func setTabs(count: Int, isPrivate: Bool) {
        let base = count <= 50 ? "\(count).square" : "square.on.square"
        tabsButton.configuration?.image = UIImage(systemName: isPrivate ? base + ".fill" : base)
        tabsButton.accessibilityValue = "\(count) tab " + (isPrivate ? "riêng tư" : "thường")
        guard isPrivate != isShowingPrivateTab else { return }
        isShowingPrivateTab = isPrivate
        backgroundColor = isPrivate ? Design.Palette.privateToolbarBackground : Design.Palette.toolbarBackground
        badge.accessibilityLabel = isPrivate ? "Khung \(sessionID.label), riêng tư" : "Khung \(sessionID.label)"
        addressField.placeholder = isPrivate ? "Tìm kiếm hoặc nhập địa chỉ (riêng tư)" : "Tìm kiếm hoặc nhập địa chỉ"
        updateControlVisibility()
    }

    func setBookmarked(_ bookmarked: Bool) {
        addressField.setBookmarked(bookmarked)
    }

    /// Khóa mọi lệnh của khung trong lúc xóa dữ liệu.
    func setLocked(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        if locked, addressField.isFirstResponder { cancelEditing() }
        if let lastState { render(lastState) }
    }

    // MARK: UITextFieldDelegate

    func textFieldDidBeginEditing(_ textField: UITextField) {
        let initial = onBeginEditing?() ?? (text: "", isDraft: false)
        textField.text = initial.text
        updateControlVisibility()
        if !initial.isDraft, !initial.text.isEmpty {
            // Hiện URL đầy đủ và chọn hết để gõ đè nhanh.
            Task { @MainActor [weak textField] in textField?.selectAll(nil) }
        }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        updateControlVisibility()
        // Ngoài lúc sửa, ô chỉ hiện tên miền thật của trang hiện tại (kể cả khi trang đã chuyển hướng lúc đang sửa).
        if let lastState { showDisplayAddress(of: lastState) } else { textField.text = nil }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if onSubmit?(textField.text ?? "") == true {
            textField.resignFirstResponder()
        }
        return false
    }

    // MARK: Chi tiết

    private func configureBadge() {
        badge.text = sessionID.label
        badge.textAlignment = .center
        badge.layer.cornerRadius = 8
        badge.layer.cornerCurve = .continuous
        badge.clipsToBounds = true
        badge.isAccessibilityElement = true
        badge.accessibilityLabel = "Khung \(sessionID.label)"
        badge.accessibilityIdentifier = "badge.\(sessionID.rawValue)"
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    private func configurePrivateIndicator() {
        privateIndicator.tintColor = Design.Palette.privateAccent
        privateIndicator.contentMode = .scaleAspectFit
        privateIndicator.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
        privateIndicator.isAccessibilityElement = true
        privateIndicator.accessibilityLabel = "Tab riêng tư, khung \(sessionID.label)"
        privateIndicator.accessibilityIdentifier = "private.\(sessionID.rawValue)"
        privateIndicator.isHidden = true
        privateIndicator.setContentHuggingPriority(.required, for: .horizontal)
        privateIndicator.setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    private func configureAddressField() {
        addressField.delegate = self
        addressField.addTarget(self, action: #selector(addressChanged), for: .editingChanged)
        addressField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addressField.setContentHuggingPriority(.defaultLow, for: .horizontal)
    }

    private func configureButtons() {
        backButton.addAction(UIAction { [weak self] _ in self?.onBack?() }, for: .primaryActionTriggered)
        reloadButton.addAction(UIAction { [weak self] _ in self?.onReloadOrStop?() }, for: .primaryActionTriggered)
        restoreButton.addAction(UIAction { [weak self] _ in self?.onRestore?() }, for: .primaryActionTriggered)
        tabsButton.addAction(UIAction { [weak self] _ in self?.onShowTabs?() }, for: .primaryActionTriggered)
        cancelButton.addAction(UIAction { [weak self] _ in self?.cancelEditing() }, for: .primaryActionTriggered)
        // Không để chữ “Hủy” bị cắt khi chữ lớn: ô địa chỉ co lại trước.
        cancelButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        cancelButton.setContentHuggingPriority(.required, for: .horizontal)

        moreButton.showsMenuAsPrimaryAction = true
        moreButton.preferredMenuElementOrder = .fixed
        moreButton.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] completion in
                completion(self?.menuProvider?() ?? [])
            },
        ])
    }

    private func configureLayout() {
        for view in [badge, privateIndicator, backButton, addressField, reloadButton, restoreButton, tabsButton,
                     moreButton, cancelButton] {
            stack.addArrangedSubview(view)
        }
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 0
        stack.setCustomSpacing(Design.Spacing.xs, after: badge)
        stack.setCustomSpacing(Design.Spacing.xs, after: privateIndicator)
        stack.setCustomSpacing(Design.Spacing.xs, after: backButton)
        stack.setCustomSpacing(Design.Spacing.xs, after: addressField)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        separator.backgroundColor = Design.Palette.separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(separator)

        progressView.progressTintColor = Design.Palette.accent
        progressView.trackTintColor = .clear
        progressView.isHidden = true
        progressView.accessibilityIdentifier = "progress.\(sessionID.rawValue)"
        progressView.accessibilityLabel = "Tiến độ tải, khung \(sessionID.label)"
        progressView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(progressView)

        let rowHeight = stack.heightAnchor.constraint(equalToConstant: Design.Metrics.toolbarRowHeight)
        let badgeSize = badge.widthAnchor.constraint(equalToConstant: Design.Metrics.badgeSize)
        rowHeightConstraint = rowHeight
        badgeSizeConstraint = badgeSize
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Design.Spacing.s),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Design.Spacing.xs),
            stack.topAnchor.constraint(equalTo: topAnchor),
            rowHeight,
            badgeSize,
            badge.heightAnchor.constraint(equalTo: badge.widthAnchor),
            privateIndicator.widthAnchor.constraint(equalToConstant: 20),
            addressField.heightAnchor.constraint(equalToConstant: Design.Metrics.addressFieldHeight),
            cancelButton.heightAnchor.constraint(equalToConstant: Design.Metrics.touchTarget),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),
            progressView.leadingAnchor.constraint(equalTo: leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: trailingAnchor),
            progressView.bottomAnchor.constraint(equalTo: bottomAnchor),
            progressView.heightAnchor.constraint(equalToConstant: Design.Metrics.progressHeight),
        ])
    }

    private func updateMetrics() {
        rowHeightConstraint?.constant = rowHeight
        let scaledBadge = UIFontMetrics(forTextStyle: .subheadline)
            .scaledValue(for: Design.Metrics.badgeSize, compatibleWith: traitCollection)
        badgeSizeConstraint?.constant = min(max(Design.Metrics.badgeSize, scaledBadge.rounded()), 40)
    }

    private func updateBadgeAppearance() {
        let base = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traitCollection)
        if isActive {
            let bold = base.fontDescriptor.withSymbolicTraits(.traitBold) ?? base.fontDescriptor
            badge.font = UIFont(descriptor: bold, size: 0)
            badge.textColor = .white
            badge.backgroundColor = Design.Palette.accent
            badge.layer.borderWidth = 0
        } else {
            badge.font = base
            badge.textColor = .label
            badge.backgroundColor = .clear
            badge.layer.borderWidth = 1.5
            badge.layer.borderColor = Design.Palette.inactiveBadgeBorder.resolvedColor(with: traitCollection).cgColor
        }
        badge.accessibilityValue = isActive ? "đang chọn" : nil
    }

    private func updateControlVisibility() {
        let editing = addressField.isEditing
        let visibility: [(UIView, Bool)] = [
            (backButton, editing || collapsesBackButton),
            (reloadButton, editing),
            (moreButton, editing),
            (restoreButton, editing || !showsRestoreButton),
            (tabsButton, editing || collapsesTabsButton),
            (cancelButton, !editing),
            // Biểu tượng Riêng tư luôn hiện khi đang xem tab riêng tư, kể cả lúc sửa địa chỉ hay phóng to.
            (privateIndicator, !isShowingPrivateTab),
        ]
        // Chỉ gán khi thật sự đổi: UIStackView đếm các lần ẩn trong khối chuyển động (bàn phím, xoay),
        // gán lại cùng giá trị có thể để nút kẹt ẩn, ví dụ mất nút Chia lại khi phóng to.
        for (view, hidden) in visibility where view.isHidden != hidden {
            view.isHidden = hidden
        }
    }

    private func showProgress(_ display: LoadingProgressPresenter.Display) {
        guard display.isVisible else {
            progressView.isHidden = true
            progressView.setProgress(0, animated: false)
            return
        }
        if progressView.isHidden {
            progressView.setProgress(Float(display.progress), animated: false)
            progressView.alpha = 0
            progressView.isHidden = false
            UIView.animate(withDuration: Design.Duration.label, delay: 0, options: [.allowUserInteraction]) {
                self.progressView.alpha = 1
            }
        } else {
            progressView.setProgress(Float(display.progress), animated: display.animated && !Motion.isReduced)
        }
    }

    private func showDisplayAddress(of state: BrowserState) {
        addressField.text = state.displayAddress
        addressField.setSymbol(state.isSecure ? "lock.fill" : "magnifyingglass")
    }

    @objc private func addressChanged() {
        let text = addressField.text ?? ""
        onDraftChange?(text.isEmpty ? nil : text)
    }

    private static func makeIconButton(symbol: String, label: String, identifier: String) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
        configuration.contentInsets = .zero
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = label
        button.accessibilityIdentifier = identifier
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: Design.Metrics.touchTarget),
            button.heightAnchor.constraint(equalToConstant: Design.Metrics.touchTarget),
        ])
        return button
    }
}
