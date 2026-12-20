import UIKit

/// Trang bắt đầu gọn của một khung: ô nhập và lối tắt. Không kết nối mạng cho tới khi
/// người dùng chọn lối tắt hoặc bấm Đi.
final class StartPageView: UIView, UITextFieldDelegate {
    struct Shortcut: Sendable {
        let key: String
        let title: String
        let detail: String
        let symbol: String
        let url: URL
    }

    static func shortcuts(includingTestPages: Bool) -> [Shortcut] {
        var items = [
            Shortcut(key: "apple", title: "Apple Developer", detail: "developer.apple.com",
                     symbol: "hammer", url: URL(string: "https://developer.apple.com")!),
            Shortcut(key: "wikipedia", title: "Wikipedia tiếng Việt", detail: "vi.wikipedia.org",
                     symbol: "book", url: URL(string: "https://vi.wikipedia.org")!),
            Shortcut(key: "swift", title: "Swift.org", detail: "www.swift.org",
                     symbol: "swift", url: URL(string: "https://www.swift.org")!),
            Shortcut(key: "mdn", title: "MDN Web Docs", detail: "developer.mozilla.org",
                     symbol: "doc.text", url: URL(string: "https://developer.mozilla.org/vi/")!),
        ]
        #if DEBUG
        if includingTestPages {
            // Đặt lên đầu để UI test không phải cuộn.
            items.insert(contentsOf: [
                Shortcut(key: "test1", title: "Trang thử nghiệm 1", detail: "Cục bộ, không cần Internet",
                         symbol: "testtube.2", url: TestPages.first),
                Shortcut(key: "test2", title: "Trang thử nghiệm 2", detail: "Cục bộ, không cần Internet",
                         symbol: "testtube.2", url: TestPages.second),
            ], at: 0)
        }
        #endif
        return items
    }

    let field: AddressTextField
    var onSubmit: (@MainActor (String) -> Bool)?
    var onOpen: (@MainActor (URL) -> Void)?
    /// Trả về bản nháp hiện có của phiên khi ô bắt đầu nhập.
    var onBeginEditing: (@MainActor () -> String?)?
    var onDraftChange: (@MainActor (String?) -> Void)?

    private let scrollView = UIScrollView()
    private var shortcutButtons: [UIButton] = []

    init(sessionID: SessionID, shortcuts: [Shortcut]) {
        field = AddressTextField(identifier: "start.field.\(sessionID.rawValue)",
                                 accessibilityLabel: "Tìm kiếm hoặc nhập địa chỉ cho khung \(sessionID.label)")
        super.init(frame: .zero)
        backgroundColor = .systemBackground

        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .onDrag
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        let title = UILabel()
        title.text = "Khung \(sessionID.label)"
        title.font = .preferredFont(forTextStyle: .title2)
        title.adjustsFontForContentSizeCategory = true
        title.accessibilityTraits = .header

        let subtitle = UILabel()
        subtitle.text = "Hồ sơ riêng: cookie và đăng nhập không dùng chung với khung \(sessionID.other.label)."
        subtitle.font = .preferredFont(forTextStyle: .footnote)
        subtitle.adjustsFontForContentSizeCategory = true
        subtitle.textColor = .secondaryLabel
        subtitle.numberOfLines = 0

        field.delegate = self
        field.addTarget(self, action: #selector(fieldChanged), for: .editingChanged)

        let shortcutsLabel = UILabel()
        shortcutsLabel.text = "Lối tắt"
        shortcutsLabel.font = .preferredFont(forTextStyle: .headline)
        shortcutsLabel.adjustsFontForContentSizeCategory = true
        shortcutsLabel.accessibilityTraits = .header

        let stack = UIStackView(arrangedSubviews: [title, subtitle, field, shortcutsLabel])
        stack.axis = .vertical
        stack.spacing = 10
        stack.setCustomSpacing(4, after: title)
        stack.setCustomSpacing(18, after: field)

        for shortcut in shortcuts {
            let button = Self.makeButton(for: shortcut, sessionID: sessionID)
            button.addAction(UIAction { [weak self] _ in self?.onOpen?(shortcut.url) }, for: .primaryActionTriggered)
            stack.addArrangedSubview(button)
            shortcutButtons.append(button)
        }

        let footer = UILabel()
        footer.text = "Chỉ kết nối khi bạn chọn lối tắt hoặc bấm Đi."
        footer.font = .preferredFont(forTextStyle: .footnote)
        footer.adjustsFontForContentSizeCategory = true
        footer.textColor = .tertiaryLabel
        footer.numberOfLines = 0
        stack.addArrangedSubview(footer)

        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        let content = scrollView.contentLayoutGuide
        let frame = scrollView.frameLayoutGuide
        let preferredWidth = stack.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -32)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            stack.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            stack.widthAnchor.constraint(lessThanOrEqualTo: frame.widthAnchor, constant: -32),
            preferredWidth,
            field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    func setEnabled(_ enabled: Bool) {
        field.isEnabled = enabled
        shortcutButtons.forEach { $0.isEnabled = enabled }
    }

    private static func makeButton(for shortcut: Shortcut, sessionID: SessionID) -> UIButton {
        var configuration = UIButton.Configuration.gray()
        configuration.image = UIImage(systemName: shortcut.symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
        configuration.imagePadding = 12
        configuration.title = shortcut.title
        configuration.subtitle = shortcut.detail
        configuration.titleAlignment = .leading
        configuration.cornerStyle = .large
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
        let button = UIButton(configuration: configuration)
        button.contentHorizontalAlignment = .leading
        button.accessibilityIdentifier = "shortcut.\(shortcut.key).\(sessionID.rawValue)"
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return button
    }

    @objc private func fieldChanged() {
        let text = field.text ?? ""
        onDraftChange?(text.isEmpty ? nil : text)
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        if let draft = onBeginEditing?() { textField.text = draft }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if onSubmit?(textField.text ?? "") == true {
            textField.text = nil
            textField.resignFirstResponder()
        }
        return false
    }
}
