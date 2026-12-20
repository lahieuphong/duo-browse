import UIKit

/// Ô nhập địa chỉ hoặc từ khóa: không tự sửa chữ, phím "Đi", biểu tượng bên trái.
final class AddressTextField: UITextField {
    private let iconView = UIImageView()

    init(identifier: String, accessibilityLabel label: String) {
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

        accessibilityIdentifier = identifier
        accessibilityLabel = label
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    func setSymbol(_ name: String) {
        iconView.image = UIImage(systemName: name)
    }

    override func leftViewRect(forBounds bounds: CGRect) -> CGRect {
        super.leftViewRect(forBounds: bounds).offsetBy(dx: 8, dy: 0)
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
