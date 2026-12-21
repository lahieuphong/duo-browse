import UIKit

/// Ô nhập địa chỉ hoặc từ khóa: không tự sửa chữ, phím "Đi", biểu tượng bên trái.
final class AddressTextField: UITextField {
    private let iconView = UIImageView()
    /// Ngôi sao bên phải khi trang hiện tại đã có trong dấu trang (ẩn lúc sửa địa chỉ).
    let bookmarkIndicator = UIImageView(image: UIImage(systemName: "star.fill"))
    private let baseAccessibilityLabel: String

    init(identifier: String, accessibilityLabel label: String) {
        baseAccessibilityLabel = label
        super.init(frame: .zero)
        borderStyle = .none
        backgroundColor = .tertiarySystemFill
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous
        font = .preferredFont(forTextStyle: .callout)
        adjustsFontForContentSizeCategory = true
        placeholder = "Tìm kiếm hoặc nhập địa chỉ"
        keyboardType = .webSearch
        returnKeyType = .go
        enablesReturnKeyAutomatically = true
        autocapitalizationType = .none
        autocorrectionType = .no
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        textContentType = .URL
        clearButtonMode = .whileEditing

        iconView.tintColor = .secondaryLabel
        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote)
        leftView = iconView
        leftViewMode = .always
        setSymbol("magnifyingglass")

        bookmarkIndicator.tintColor = .systemYellow
        bookmarkIndicator.contentMode = .scaleAspectFit
        bookmarkIndicator.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote)
        bookmarkIndicator.accessibilityIdentifier = identifier.replacingOccurrences(of: "address.", with: "bookmarked.")
        rightView = bookmarkIndicator
        rightViewMode = .never

        accessibilityIdentifier = identifier
        accessibilityLabel = label
    }

    /// Đánh dấu trang hiện tại đã được lưu; VoiceOver đọc kèm trong nhãn của ô địa chỉ.
    func setBookmarked(_ bookmarked: Bool) {
        rightViewMode = bookmarked ? .unlessEditing : .never
        accessibilityLabel = bookmarked ? baseAccessibilityLabel + ", đã lưu dấu trang" : baseAccessibilityLabel
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    func setSymbol(_ name: String) {
        iconView.image = UIImage(systemName: name)
    }

    override func leftViewRect(forBounds bounds: CGRect) -> CGRect {
        super.leftViewRect(forBounds: bounds).offsetBy(dx: 8, dy: 0)
    }

    override func rightViewRect(forBounds bounds: CGRect) -> CGRect {
        super.rightViewRect(forBounds: bounds).offsetBy(dx: -8, dy: 0)
    }

    override func textRect(forBounds bounds: CGRect) -> CGRect {
        super.textRect(forBounds: bounds).inset(by: UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 6))
    }

    override func editingRect(forBounds bounds: CGRect) -> CGRect {
        super.editingRect(forBounds: bounds).inset(by: UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 2))
    }

    override func placeholderRect(forBounds bounds: CGRect) -> CGRect {
        textRect(forBounds: bounds)
    }
}
