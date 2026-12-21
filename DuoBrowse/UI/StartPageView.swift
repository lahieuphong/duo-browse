import UIKit

/// Trang bắt đầu gọn của một khung: chỉ có lối tắt, căn ngay dưới thanh địa chỉ.
///
/// Ô nhập duy nhất của khung là thanh địa chỉ ở hàng điều khiển (không lặp hai ô tìm kiếm).
/// Không kết nối mạng, không lấy gợi ý hay favicon cho tới khi người dùng chọn lối tắt hoặc bấm Đi.
final class StartPageView: UIView {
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

    var onOpen: (@MainActor (URL) -> Void)?

    private let scrollView = UIScrollView()
    private var shortcutButtons: [UIButton] = []
    private let note = UILabel()
    private let sessionID: SessionID

    init(sessionID: SessionID, shortcuts: [Shortcut]) {
        self.sessionID = sessionID
        super.init(frame: .zero)
        backgroundColor = Design.Palette.contentBackground
        accessibilityIdentifier = "start.\(sessionID.rawValue)"

        scrollView.alwaysBounceVertical = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = Design.Spacing.s
        for shortcut in shortcuts {
            let button = Self.makeButton(for: shortcut, sessionID: sessionID)
            button.addAction(UIAction { [weak self] _ in self?.onOpen?(shortcut.url) }, for: .primaryActionTriggered)
            stack.addArrangedSubview(button)
            shortcutButtons.append(button)
        }

        // Ghi chú ở cuối: khi khung thấp, lối tắt được ưu tiên hiển thị trước.
        note.accessibilityIdentifier = "start.note.\(sessionID.rawValue)"
        note.font = .preferredFont(forTextStyle: .footnote)
        note.adjustsFontForContentSizeCategory = true
        note.textColor = .secondaryLabel
        note.numberOfLines = 0
        stack.addArrangedSubview(note)
        stack.setCustomSpacing(Design.Spacing.m, after: shortcutButtons.last ?? note)
        setPrivate(false)

        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        let content = scrollView.contentLayoutGuide
        let frame = scrollView.frameLayoutGuide
        let preferredWidth = stack.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -2 * Design.Spacing.l)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: Design.Spacing.m),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -Design.Spacing.l),
            stack.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            stack.widthAnchor.constraint(lessThanOrEqualTo: frame.widthAnchor, constant: -2 * Design.Spacing.l),
            preferredWidth,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    func setEnabled(_ enabled: Bool) {
        shortcutButtons.forEach { $0.isEnabled = enabled }
    }

    /// Ghi chú cuối trang theo loại tab. Không hứa hẹn ẩn danh.
    func setPrivate(_ isPrivate: Bool) {
        let label = sessionID.label
        note.text = isPrivate
            ? "Tab riêng tư của khung \(label): cookie và dữ liệu trang chỉ nằm trong bộ nhớ, bị bỏ khi đóng tab "
                + "riêng tư cuối cùng của khung \(label). Không lưu lịch sử hay dấu trang. Trang web, nhà mạng "
                + "hoặc quản trị mạng vẫn có thể thấy bạn truy cập gì."
            : "Hồ sơ riêng của khung \(label). Chỉ kết nối khi bạn chọn lối tắt hoặc bấm Đi."
    }

    private static func makeButton(for shortcut: Shortcut, sessionID: SessionID) -> UIButton {
        var configuration = UIButton.Configuration.gray()
        configuration.image = UIImage(systemName: shortcut.symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
        configuration.imagePadding = Design.Spacing.m
        configuration.title = shortcut.title
        configuration.subtitle = shortcut.detail
        configuration.titleAlignment = .leading
        configuration.cornerStyle = .medium
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: Design.Spacing.s, leading: Design.Spacing.m, bottom: Design.Spacing.s, trailing: Design.Spacing.m
        )
        let button = UIButton(configuration: configuration)
        button.contentHorizontalAlignment = .leading
        button.accessibilityIdentifier = "shortcut.\(shortcut.key).\(sessionID.rawValue)"
        button.accessibilityHint = "Mở trong khung \(sessionID.label)"
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: Design.Metrics.touchTarget).isActive = true
        return button
    }
}
