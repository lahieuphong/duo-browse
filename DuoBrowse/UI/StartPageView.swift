import UIKit

/// Trang bắt đầu gọn của một khung: lối tắt và lối vào cặp website, căn ngay dưới thanh địa chỉ.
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
        /// Trang thử cục bộ (chỉ ở UI test): luôn đứng đầu để test không phải cuộn.
        var isTestPage = false
    }

    /// Một cặp ghim hiện gọn trên trang bắt đầu (không favicon, không ảnh chụp, không gọi mạng).
    struct PinnedPair: Equatable, Sendable {
        let id: UUID
        let name: String
        let hosts: String
        let placement: String
    }

    /// Trang bắt đầu đủ cao mới hiện các cặp ghim; khung thấp (đã kéo nhỏ) chỉ còn lối vào danh sách.
    /// Ngưỡng vẫn cho iPhone SE ở tỉ lệ 50/50 (khoảng 267 pt) hiện cặp ghim; khung 35% trên SE hay 25% trên
    /// máy lớn thì không.
    static let minimumHeightForPinnedPairs: CGFloat = 240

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
                         symbol: "testtube.2", url: TestPages.first, isTestPage: true),
                Shortcut(key: "test2", title: "Trang thử nghiệm 2", detail: "Cục bộ, không cần Internet",
                         symbol: "testtube.2", url: TestPages.second, isTestPage: true),
            ], at: 0)
        }
        #endif
        return items
    }

    var onOpen: (@MainActor (URL) -> Void)?
    var onShowPairs: (@MainActor () -> Void)?
    var onOpenPair: (@MainActor (UUID) -> Void)?

    private let scrollView = UIScrollView()
    private var shortcutButtons: [UIButton] = []
    private let pairsSection = UIStackView()
    private let pairsLink: UIButton
    private var pinnedButtons: [UIButton] = []
    private var pinnedPairs: [PinnedPair] = []
    private var showsPinnedPairs = false
    private var isEnabled = true
    private let note = UILabel()
    private let sessionID: SessionID

    init(sessionID: SessionID, shortcuts: [Shortcut]) {
        self.sessionID = sessionID
        pairsLink = Self.makeButton(
            title: "Cặp website", detail: "Mở hai trang cùng lúc theo bố cục đã lưu", symbol: "rectangle.split.1x2",
            identifier: "start.pairs.\(sessionID.rawValue)"
        )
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
        pairsLink.accessibilityHint = "Mở danh sách cặp website"
        pairsLink.addAction(UIAction { [weak self] _ in self?.onShowPairs?() }, for: .primaryActionTriggered)
        pairsSection.axis = .vertical
        pairsSection.spacing = Design.Spacing.s
        pairsSection.addArrangedSubview(pairsLink)
        pairsSection.isHidden = true
        stack.insertArrangedSubview(pairsSection, at: shortcuts.prefix(while: \.isTestPage).count)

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
        isEnabled = enabled
        (shortcutButtons + [pairsLink] + pinnedButtons).forEach { $0.isEnabled = enabled }
    }

    /// Lối vào cặp website. `available == false` (một khung đang ở tab riêng tư) thì ẩn cả tên lẫn địa chỉ.
    func setPairs(available: Bool, pinned: [PinnedPair], showsPinned: Bool) {
        // Chỉ gán khi đổi: gán lặp `isHidden` cho view trong stack view có thể làm nó kẹt ở trạng thái ẩn.
        if pairsSection.isHidden == available { pairsSection.isHidden = !available }
        let pinned = available ? Array(pinned.prefix(3)) : []
        if pinned != pinnedPairs {
            PerfProbe.count(.pinnedButtonsRebuilt)
            pinnedPairs = pinned
            pinnedButtons.forEach { $0.removeFromSuperview() }
            pinnedButtons = pinned.enumerated().map { index, pair in
                let button = Self.makeButton(
                    title: pair.name, detail: pair.hosts, symbol: "pin.fill",
                    identifier: "start.pair.\(sessionID.rawValue).\(index + 1)"
                )
                button.accessibilityLabel = "Cặp \(pair.name)"
                button.accessibilityValue = pair.hosts + ", " + pair.placement
                button.accessibilityHint = "Mở cả hai trang"
                button.isEnabled = isEnabled
                button.addAction(UIAction { [weak self] _ in self?.onOpenPair?(pair.id) }, for: .primaryActionTriggered)
                pairsSection.addArrangedSubview(button)
                return button
            }
        }
        showsPinnedPairs = showsPinned
        updatePinnedVisibility()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updatePinnedVisibility()
    }

    private func updatePinnedVisibility() {
        let hidden = !showsPinnedPairs || bounds.height < Self.minimumHeightForPinnedPairs
        for button in pinnedButtons where button.isHidden != hidden {
            button.isHidden = hidden
        }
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
        let button = makeButton(title: shortcut.title, detail: shortcut.detail, symbol: shortcut.symbol,
                                identifier: "shortcut.\(shortcut.key).\(sessionID.rawValue)")
        button.accessibilityHint = "Mở trong khung \(sessionID.label)"
        return button
    }

    private static func makeButton(title: String, detail: String, symbol: String, identifier: String) -> UIButton {
        var configuration = UIButton.Configuration.gray()
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
        configuration.imagePadding = Design.Spacing.m
        configuration.title = title
        configuration.subtitle = detail
        configuration.titleAlignment = .leading
        configuration.cornerStyle = .medium
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: Design.Spacing.s, leading: Design.Spacing.m, bottom: Design.Spacing.s, trailing: Design.Spacing.m
        )
        let button = UIButton(configuration: configuration)
        button.contentHorizontalAlignment = .leading
        button.accessibilityIdentifier = identifier
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: Design.Metrics.touchTarget).isActive = true
        return button
    }
}
