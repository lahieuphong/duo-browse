import UIKit

/// Thanh chia giữa hai khung: khe mảnh, tay nắm dạng viên 36 × 5 pt xoay theo trục chia.
///
/// Chỉ vùng quanh tay nắm nhận chạm (`point(inside:with:)`). Vùng này dài 120 pt dọc theo thanh,
/// tràn một chút sang nội dung web nhưng không đè lên ô địa chỉ hay nút của thanh công cụ.
/// Phần còn lại của thanh và nội dung web hai bên vẫn cuộn, phóng to, chọn chữ, vuốt cạnh bình thường.
final class DividerView: UIView {
    var axis: SplitAxis = .vertical {
        didSet {
            guard axis != oldValue else { return }
            setNeedsLayout()
            updateAccessibilityHint()
        }
    }

    /// Phần vùng kéo được tràn sang khung đầu (phía trên/trái). Bằng 0 khi khung đó đang thu gọn,
    /// vì khi ấy ngay cạnh thanh chia là thanh công cụ.
    var grabOverhangBefore: CGFloat = Design.Metrics.dividerGrabOverhang

    private(set) var isDragging = false
    /// Điểm ngón tay chạm xuống gần nhất (tọa độ của thanh chia), ghi trước khi cử chỉ kéo vượt
    /// ngưỡng nhận dạng, để tay nắm bám đúng vị trí tương đối dưới ngón tay ngay từ đầu.
    private(set) var touchDownLocation: CGPoint?

    var onPan: (@MainActor (UIPanGestureRecognizer) -> Void)?
    var onDoubleTap: (@MainActor () -> Void)?
    /// +1: tăng khung ở vị trí đầu (trên/trái); -1: giảm.
    var onAccessibilityStep: (@MainActor (Int) -> Void)?
    var onAccessibilitySwap: (@MainActor () -> Void)?

    private let handle = UIView()
    private let ratioBadge = UIView()
    private let ratioLabel = UILabel()
    private let pan = UIPanGestureRecognizer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Design.Palette.toolbarBackground
        clipsToBounds = false

        handle.backgroundColor = Design.Palette.handle
        handle.isUserInteractionEnabled = false
        addSubview(handle)

        // Nhãn tỉ lệ tạm: không nhận chạm, nền đặc (không làm mờ nội dung phía sau).
        ratioBadge.backgroundColor = Design.Palette.contentBackground
        ratioBadge.layer.cornerCurve = .continuous
        ratioBadge.layer.borderWidth = 0.5
        ratioBadge.isUserInteractionEnabled = false
        ratioBadge.alpha = 0
        ratioLabel.font = UIFont.monospacedDigitSystemFont(
            ofSize: UIFont.preferredFont(forTextStyle: .footnote).pointSize, weight: .semibold
        )
        ratioLabel.textColor = .label
        ratioLabel.textAlignment = .center
        ratioBadge.addSubview(ratioLabel)
        addSubview(ratioBadge)

        pan.addTarget(self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)

        isAccessibilityElement = true
        accessibilityIdentifier = "divider"
        accessibilityLabel = "Thanh chia khung"
        accessibilityTraits = .adjustable
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Chia đều") { [weak self] _ in
                self?.onDoubleTap?()
                return true
            },
            UIAccessibilityCustomAction(name: "Đổi chỗ hai khung") { [weak self] _ in
                self?.onAccessibilitySwap?()
                return true
            },
        ]
        updateAccessibilityHint()
        updateBorderColor()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (self: Self, _) in
            self.updateBorderColor()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    /// Vùng bắt đầu kéo quanh tay nắm, tính theo tọa độ của thanh chia.
    var handleHitRect: CGRect {
        let half = Design.Metrics.dividerGrabLength / 2
        switch axis {
        case .vertical:
            // Tràn lên nội dung khung trên; xuống dưới chỉ lấy phần lề trên của thanh công cụ.
            return CGRect(x: bounds.midX - half, y: -grabOverhangBefore,
                          width: half * 2, height: bounds.height + grabOverhangBefore + Design.Metrics.dividerGrabIntoToolbar)
        case .horizontal:
            // Chia ngang: hai bên tay nắm (giữa chiều cao) đều là nội dung web.
            let overhang = Design.Metrics.dividerGrabOverhang
            return CGRect(x: -overhang, y: bounds.midY - half, width: bounds.width + overhang * 2, height: half * 2)
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        !isHidden && handleHitRect.contains(point)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let long = Design.Metrics.handleLength
        let thin = Design.Metrics.handleThickness
        let size = axis == .vertical ? CGSize(width: long, height: thin) : CGSize(width: thin, height: long)
        handle.bounds = CGRect(origin: .zero, size: size)
        handle.center = CGPoint(x: bounds.midX, y: bounds.midY)
        handle.layer.cornerRadius = thin / 2
        layoutRatioBadge()
    }

    // MARK: Trạng thái kéo

    /// Bắt đầu/kết thúc kéo: tay nắm đổi độ đậm, nhãn tỉ lệ hiện/ẩn.
    func setDragging(_ dragging: Bool) {
        guard dragging != isDragging else { return }
        isDragging = dragging
        UIView.animate(withDuration: Design.Duration.label, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.handle.backgroundColor = dragging ? Design.Palette.handleDragging : Design.Palette.handle
            self.ratioBadge.alpha = dragging ? 1 : 0
        }
    }

    /// Tỉ lệ hai vùng theo thứ tự nhìn, ví dụ “40/60”, hiển thị gần tay nắm và lệch khỏi ngón tay.
    func showRatio(_ text: String) {
        guard ratioLabel.text != text else { return }
        ratioLabel.text = text
        layoutRatioBadge()
    }

    /// Kết thúc cử chỉ kéo đang diễn ra (xoay máy, chuyển nền): cử chỉ nhận trạng thái `.cancelled`.
    func cancelActivePan() {
        guard pan.state == .began || pan.state == .changed else { return }
        pan.isEnabled = false
        pan.isEnabled = true
    }

    // MARK: Cử chỉ

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { touchDownLocation = touch.location(in: self) }
        super.touchesBegan(touches, with: event)
    }

    /// Chỉ bắt đầu kéo khi ngón tay di chuyển theo trục chia, tránh kéo nhầm khi cuộn ngang/dọc.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan else { return true }
        let velocity = pan.velocity(in: self)
        return axis == .vertical ? abs(velocity.y) >= abs(velocity.x) : abs(velocity.x) >= abs(velocity.y)
    }

    // MARK: Trợ năng

    override func accessibilityIncrement() { onAccessibilityStep?(1) }

    override func accessibilityDecrement() { onAccessibilityStep?(-1) }

    override func accessibilityActivate() -> Bool {
        onDoubleTap?()
        return true
    }

    // MARK: Chi tiết

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        onPan?(gesture)
    }

    @objc private func handleDoubleTap() {
        onDoubleTap?()
    }

    private func layoutRatioBadge() {
        let textSize = ratioLabel.sizeThatFits(CGSize(width: 200, height: 100))
        let size = CGSize(width: ceil(textSize.width) + 2 * Design.Spacing.s, height: ceil(textSize.height) + Design.Spacing.xs * 2)
        let gap = Design.Spacing.m
        let center: CGPoint
        switch axis {
        case .vertical:
            // Bên phải tay nắm, ngang hàng với thanh chia.
            center = CGPoint(x: bounds.midX + Design.Metrics.dividerGrabLength / 2 + gap + size.width / 2, y: bounds.midY)
        case .horizontal:
            // Phía trên tay nắm, ngoài vùng ngón tay.
            center = CGPoint(x: bounds.midX, y: bounds.midY - Design.Metrics.dividerGrabLength / 2 - gap - size.height / 2)
        }
        ratioBadge.bounds = CGRect(origin: .zero, size: size)
        ratioBadge.center = center
        ratioBadge.layer.cornerRadius = size.height / 2
        ratioLabel.frame = ratioBadge.bounds
    }

    private func updateBorderColor() {
        ratioBadge.layer.borderColor = Design.Palette.separator.resolvedColor(with: traitCollection).cgColor
    }

    private func updateAccessibilityHint() {
        accessibilityHint = axis == .vertical
            ? "Vuốt lên hoặc xuống để đổi kích thước khung trên 5%. Chạm hai lần để chia đều."
            : "Vuốt lên hoặc xuống để đổi kích thước khung trái 5%. Chạm hai lần để chia đều."
    }
}
