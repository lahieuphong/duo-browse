import UIKit

/// Thông báo gọn ở đầu vùng nội dung của đúng khung gặp sự cố.
/// Không phải lớp phủ khi đang tải: chỉ xuất hiện khi có lỗi hoặc điều hướng bị chặn.
final class IssueBannerView: UIView {
    var onAction: (@MainActor () -> Void)?
    var onClose: (@MainActor () -> Void)?

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let actionButton: UIButton
    private let closeButton: UIButton

    init(sessionID: SessionID) {
        var actionConfiguration = UIButton.Configuration.tinted()
        actionConfiguration.buttonSize = .small
        actionConfiguration.cornerStyle = .capsule
        actionButton = UIButton(configuration: actionConfiguration)

        var closeConfiguration = UIButton.Configuration.plain()
        closeConfiguration.image = UIImage(systemName: "xmark")
        closeConfiguration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
        closeConfiguration.baseForegroundColor = .secondaryLabel
        closeButton = UIButton(configuration: closeConfiguration)

        super.init(frame: .zero)
        backgroundColor = .secondarySystemBackground
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        layer.borderColor = UIColor.separator.cgColor
        accessibilityIdentifier = "banner.\(sessionID.rawValue)"

        iconView.tintColor = .systemOrange
        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
        iconView.setContentHuggingPriority(.required, for: .horizontal)

        titleLabel.font = .preferredFont(forTextStyle: .subheadline).bold()
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        titleLabel.accessibilityIdentifier = "banner.title.\(sessionID.rawValue)"

        messageLabel.font = .preferredFont(forTextStyle: .footnote)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.textColor = .secondaryLabel
        messageLabel.numberOfLines = 0

        actionButton.accessibilityIdentifier = "banner.action.\(sessionID.rawValue)"
        actionButton.addAction(UIAction { [weak self] _ in self?.onAction?() }, for: .primaryActionTriggered)

        closeButton.accessibilityIdentifier = "banner.close.\(sessionID.rawValue)"
        closeButton.accessibilityLabel = "Đóng thông báo"
        closeButton.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .primaryActionTriggered)

        let textStack = UIStackView(arrangedSubviews: [titleLabel, messageLabel, actionButton])
        textStack.axis = .vertical
        textStack.alignment = .leading
        textStack.spacing = 4
        textStack.setCustomSpacing(8, after: messageLabel)

        let row = UIStackView(arrangedSubviews: [iconView, textStack, closeButton])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.topAnchor.constraint(equalTo: titleLabel.topAnchor),
        ])
        // Khung đóng 44 pt không được kéo giãn cả thông báo.
        closeButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.layer.borderColor = UIColor.separator.cgColor
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    func configure(with issue: PageIssue) {
        iconView.image = UIImage(systemName: issue.symbolName) ?? UIImage(systemName: "exclamationmark.triangle")
        titleLabel.text = issue.title
        messageLabel.text = issue.message
        if let action = issue.action {
            actionButton.configuration?.title = action.title
            actionButton.isHidden = false
        } else {
            actionButton.isHidden = true
        }
    }
}

private extension UIFont {
    func bold() -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(.traitBold) else { return self }
        return UIFont(descriptor: descriptor, size: 0)
    }
}
