import UIKit

/// Hai vùng màu hệ thống minh họa thứ tự và tỉ lệ của một cặp (vị trí đầu ở trên khi cầm dọc).
/// Chỉ vẽ hình khối và chữ: không favicon, không ảnh chụp trang, không gọi mạng.
final class PairLayoutPreview: UIView {
    var placement = PairPlacement(first: .a, firstFraction: SplitRatio.balanced) {
        didSet { if placement != oldValue { update() } }
    }
    /// Tên miền của mỗi hồ sơ, hiện kèm nhãn khi `showsDetails`.
    var hosts: [SessionID: String] = [:] {
        didSet { if hosts != oldValue { update() } }
    }

    private let showsDetails: Bool
    private var boxes: [SessionID: UIView] = [:]
    private var labels: [SessionID: UILabel] = [:]

    static func color(for id: SessionID) -> UIColor {
        id == .a ? .systemBlue.withAlphaComponent(0.22) : .systemOrange.withAlphaComponent(0.26)
    }

    init(showsDetails: Bool) {
        self.showsDetails = showsDetails
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityTraits = .image
        for id in SessionID.allCases {
            let box = UIView()
            box.backgroundColor = Self.color(for: id)
            box.layer.cornerRadius = showsDetails ? 8 : 3
            box.layer.cornerCurve = .continuous
            let label = UILabel()
            label.font = .preferredFont(forTextStyle: showsDetails ? .footnote : .caption2)
            label.adjustsFontForContentSizeCategory = true
            label.textAlignment = .center
            label.numberOfLines = showsDetails ? 2 : 1
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.6
            box.addSubview(label)
            addSubview(box)
            boxes[id] = box
            labels[id] = label
        }
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let gap: CGFloat = showsDetails ? 4 : 2
        let usable = max(0, bounds.height - gap)
        let firstHeight = (usable * placement.firstFraction).rounded()
        let firstFrame = CGRect(x: 0, y: 0, width: bounds.width, height: firstHeight)
        let secondFrame = CGRect(x: 0, y: firstHeight + gap, width: bounds.width, height: max(0, usable - firstHeight))
        boxes[placement.first]?.frame = firstFrame
        boxes[placement.first.other]?.frame = secondFrame
        for (id, label) in labels {
            label.frame = boxes[id]?.bounds.insetBy(dx: 4, dy: 2) ?? .zero
        }
    }

    private func update() {
        let percent = SplitRatio.percentages(firstFraction: placement.firstFraction)
        for id in SessionID.allCases {
            let share = id == placement.first ? percent.first : percent.second
            if showsDetails, let host = hosts[id], !host.isEmpty {
                labels[id]?.text = "\(id.label) · \(host)\n\(share)%"
            } else {
                labels[id]?.text = showsDetails ? "\(id.label) · \(share)%" : id.label
            }
        }
        accessibilityLabel = "Xem trước bố cục"
        accessibilityValue = "Khi cầm dọc: " + placement.description(axis: .vertical)
            + ". Khi xoay ngang: " + placement.description(axis: .horizontal)
        setNeedsLayout()
    }
}

/// Một hàng trong danh sách cặp: hình bố cục nhỏ, tên, hai tên miền thật kèm nhãn A/B, thứ tự và tỉ lệ.
final class PairCell: UITableViewCell {
    static let reuseIdentifier = "pair"

    let moreButton = UIButton(type: .system)
    private let preview = PairLayoutPreview(showsDetails: false)
    private let nameLabel = UILabel()
    private let hostsLabel = UILabel()
    private let placementLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        accessoryType = .none
        nameLabel.font = .preferredFont(forTextStyle: .headline)
        hostsLabel.font = .preferredFont(forTextStyle: .subheadline)
        hostsLabel.textColor = .secondaryLabel
        placementLabel.font = .preferredFont(forTextStyle: .footnote)
        placementLabel.textColor = .secondaryLabel
        for label in [nameLabel, hostsLabel, placementLabel] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
        }
        let text = UIStackView(arrangedSubviews: [nameLabel, hostsLabel, placementLabel])
        text.axis = .vertical
        text.spacing = 2

        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "ellipsis.circle")
        moreButton.configuration = configuration
        moreButton.showsMenuAsPrimaryAction = true
        moreButton.setContentHuggingPriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [preview, text, moreButton])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Design.Spacing.m
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        let margins = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalToConstant: 28),
            preview.heightAnchor.constraint(equalToConstant: 40),
            moreButton.widthAnchor.constraint(greaterThanOrEqualToConstant: Design.Metrics.touchTarget),
            moreButton.heightAnchor.constraint(greaterThanOrEqualToConstant: Design.Metrics.touchTarget),
            row.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            row.topAnchor.constraint(equalTo: margins.topAnchor),
            row.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
        ])
        preview.isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    func configure(with pair: WebsitePair, index: Int, menu: UIMenu) {
        let placement = PairPlacement(first: pair.first, firstFraction: pair.firstFraction)
        preview.placement = placement
        if pair.isPinned, let pin = UIImage(systemName: "pin.fill")?.withTintColor(.systemOrange, renderingMode: .alwaysOriginal) {
            let text = NSMutableAttributedString(attachment: NSTextAttachment(image: pin))
            text.append(NSAttributedString(string: " " + pair.name))
            nameLabel.attributedText = text
        } else {
            nameLabel.attributedText = nil
            nameLabel.text = pair.name
        }
        hostsLabel.text = "A · \(pair.host(of: .a))\nB · \(pair.host(of: .b))"
        placementLabel.text = placement.description(axis: .vertical)
        moreButton.menu = menu
        moreButton.accessibilityLabel = "Thao tác với cặp \(pair.name)"
        moreButton.accessibilityIdentifier = "pair.more.\(index)"
        accessibilityIdentifier = "pair.row.\(index)"
        accessibilityLabel = [
            pair.name,
            pair.isPinned ? "đã ghim" : nil,
            "hồ sơ A \(pair.host(of: .a))",
            "hồ sơ B \(pair.host(of: .b))",
            "khi cầm dọc " + placement.description(axis: .vertical),
        ].compactMap { $0 }.joined(separator: ", ")
        accessibilityHint = "Chạm để mở cả hai trang"
    }
}
