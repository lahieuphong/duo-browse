import UIKit

/// Đúng một hàng điều khiển gọn cho mỗi khung:
/// nhãn A/B, Quay lại, địa chỉ/tên miền, Tải lại/Dừng, Chia lại (khi phóng to), Thêm.
final class PaneHeaderView: UIView, UITextFieldDelegate {
    let sessionID: SessionID
    let addressField: AddressTextField
    let backButton: UIButton
    let reloadButton: UIButton
    let restoreButton: UIButton
    let moreButton: UIButton
    let cancelButton: UIButton

    var onBack: (@MainActor () -> Void)?
    var onReloadOrStop: (@MainActor () -> Void)?
    var onRestore: (@MainActor () -> Void)?
    /// Trả về `true` nếu địa chỉ được chấp nhận và ô nên đóng bàn phím.
    var onSubmit: (@MainActor (String) -> Bool)?
    /// Trả về nội dung ban đầu khi bắt đầu sửa: bản nháp nếu có, nếu không là URL đầy đủ.
    var onBeginEditing: (@MainActor () -> (text: String, isDraft: Bool))?
    var onDraftChange: (@MainActor (String?) -> Void)?
    var onCancelEditing: (@MainActor () -> Void)?
    var menuProvider: (@MainActor () -> [UIMenuElement])?

    /// Hiện nút Chia lại khi khung đang phóng to: luôn có lối quay về hai khung.
    var showsRestoreButton = false {
        didSet { updateEditingAppearance() }
    }

    private let badge = UILabel()
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let separator = UIView()
    private var isShowingStop = false
    private var lastState: BrowserState?

    init(sessionID: SessionID) {
        self.sessionID = sessionID
        let id = sessionID.rawValue
        addressField = AddressTextField(identifier: "address.\(id)", accessibilityLabel: "Địa chỉ khung \(id)")
        backButton = Self.makeIconButton(symbol: "chevron.backward", label: "Quay lại", identifier: "back.\(id)")
        reloadButton = Self.makeIconButton(symbol: "arrow.clockwise", label: "Tải lại", identifier: "reload.\(id)")
        restoreButton = Self.makeIconButton(symbol: "rectangle.split.1x2", label: "Chia lại hai khung",
                                            identifier: "restore.\(id)")
        moreButton = Self.makeIconButton(symbol: "ellipsis.circle", label: "Thêm thao tác cho khung \(id)",
                                         identifier: "more.\(id)")
        var cancelConfiguration = UIButton.Configuration.plain()
        cancelConfiguration.title = "Hủy"
        cancelButton = UIButton(configuration: cancelConfiguration)
        cancelButton.accessibilityIdentifier = "cancel.\(id)"
        super.init(frame: .zero)

        backgroundColor = .secondarySystemBackground
        // Giữ hàng điều khiển gọn ở cỡ chữ rất lớn; nội dung web vẫn theo cài đặt của trang.
        maximumContentSizeCategory = .accessibilityMedium

        badge.text = sessionID.label
        badge.font = .preferredFont(forTextStyle: .subheadline)
        badge.adjustsFontForContentSizeCategory = true
        badge.textAlignment = .center
        badge.textColor = .white
        badge.backgroundColor = Self.tint(for: sessionID)
        badge.layer.cornerRadius = 7
        badge.layer.cornerCurve = .continuous
        badge.clipsToBounds = true
        badge.accessibilityLabel = "Khung \(id)"
        badge.accessibilityIdentifier = "badge.\(id)"

        addressField.delegate = self
        addressField.addTarget(self, action: #selector(addressChanged), for: .editingChanged)
        addressField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addressField.setContentHuggingPriority(.defaultLow, for: .horizontal)

        backButton.addAction(UIAction { [weak self] _ in self?.onBack?() }, for: .primaryActionTriggered)
        reloadButton.addAction(UIAction { [weak self] _ in self?.onReloadOrStop?() }, for: .primaryActionTriggered)
        restoreButton.addAction(UIAction { [weak self] _ in self?.onRestore?() }, for: .primaryActionTriggered)
        cancelButton.addAction(UIAction { [weak self] _ in self?.cancelEditing() }, for: .primaryActionTriggered)

        moreButton.showsMenuAsPrimaryAction = true
        moreButton.preferredMenuElementOrder = .fixed
        moreButton.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] completion in
                completion(self?.menuProvider?() ?? [])
            },
        ])

        let stack = UIStackView(arrangedSubviews: [
            badge, backButton, addressField, reloadButton, restoreButton, moreButton, cancelButton,
        ])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 2
        stack.setCustomSpacing(6, after: badge)
        stack.setCustomSpacing(6, after: addressField)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        separator.backgroundColor = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(separator)

        progressView.progressTintColor = Self.tint(for: sessionID)
        progressView.trackTintColor = .clear
        progressView.isHidden = true
        progressView.isAccessibilityElement = false
        progressView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(progressView)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 26),
            badge.heightAnchor.constraint(equalTo: badge.widthAnchor),
            addressField.heightAnchor.constraint(equalTo: stack.heightAnchor, constant: -10),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),
            progressView.leadingAnchor.constraint(equalTo: leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: trailingAnchor),
            progressView.bottomAnchor.constraint(equalTo: bottomAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2),
        ])
        updateEditingAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    /// Chiều cao hàng điều khiển theo Dynamic Type (đã giới hạn để luôn là một hàng gọn).
    var preferredHeight: CGFloat {
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: 44, compatibleWith: traitCollection)
        return min(max(44, scaled.rounded(.up)), 60)
    }

    static func tint(for id: SessionID) -> UIColor {
        id == .a ? .systemBlue : .systemOrange
    }

    func render(_ state: BrowserState) {
        defer { lastState = state }
        backButton.isEnabled = state.canGoBack && !state.isClearingData
        moreButton.isEnabled = !state.isClearingData

        if state.isLoading != isShowingStop || lastState == nil {
            isShowingStop = state.isLoading
            reloadButton.configuration?.image = UIImage(systemName: state.isLoading ? "xmark" : "arrow.clockwise")
            reloadButton.accessibilityLabel = state.isLoading ? "Dừng tải" : "Tải lại"
        }
        reloadButton.isEnabled = !state.isClearingData && (state.isLoading || state.url != nil)

        if !addressField.isEditing, state.url != lastState?.url || lastState == nil {
            addressField.text = state.displayAddress
            addressField.setSymbol(state.isSecure ? "lock.fill" : "magnifyingglass")
        }

        progressView.isHidden = !state.isLoading
        if state.isLoading {
            let value = Float(max(0.05, state.progress))
            progressView.setProgress(value, animated: !UIAccessibility.isReduceMotionEnabled && value > progressView.progress)
        } else if progressView.progress != 0 {
            progressView.setProgress(0, animated: false)
        }
    }

    func cancelEditing() {
        onCancelEditing?()
        addressField.resignFirstResponder()
    }

    // MARK: UITextFieldDelegate

    func textFieldDidBeginEditing(_ textField: UITextField) {
        let initial = onBeginEditing?() ?? (text: "", isDraft: false)
        textField.text = initial.text
        updateEditingAppearance()
        if !initial.isDraft, !initial.text.isEmpty {
            // Hiện URL đầy đủ và chọn hết để gõ đè nhanh.
            Task { @MainActor [weak textField] in textField?.selectAll(nil) }
        }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        updateEditingAppearance()
        // Ngoài lúc sửa, ô chỉ hiện host thật của trang.
        textField.text = lastState?.displayAddress
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if onSubmit?(textField.text ?? "") == true {
            textField.resignFirstResponder()
        }
        return false
    }

    // MARK: Chi tiết

    @objc private func addressChanged() {
        let text = addressField.text ?? ""
        onDraftChange?(text.isEmpty ? nil : text)
    }

    private func updateEditingAppearance() {
        let editing = addressField.isEditing
        backButton.isHidden = editing
        reloadButton.isHidden = editing
        moreButton.isHidden = editing
        restoreButton.isHidden = editing || !showsRestoreButton
        cancelButton.isHidden = !editing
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
            button.widthAnchor.constraint(equalToConstant: 44),
            button.heightAnchor.constraint(equalToConstant: 44),
        ])
        return button
    }
}
