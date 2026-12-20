import UIKit

/// Thanh chia giữa hai khung: tay nắm mảnh, vùng chạm rộng chỉ ở giữa.
///
/// Chỉ vùng quanh tay nắm nhận chạm (`point(inside:with:)`), nên phần còn lại của thanh
/// và nội dung web hai bên vẫn cuộn, phóng to, chọn chữ hay vuốt cạnh bình thường.
final class DividerView: UIView {
    static let hitThickness: CGFloat = 44
    static let hitLength: CGFloat = 120

    var axis: SplitAxis = .vertical {
        didSet {
            guard axis != oldValue else { return }
            setNeedsLayout()
            updateAccessibilityHint()
        }
    }

    var isDragging = false {
        didSet {
            guard isDragging != oldValue else { return }
            handle.backgroundColor = isDragging ? .secondaryLabel : .tertiaryLabel
            setNeedsLayout()
        }
    }

    var onPan: (@MainActor (UIPanGestureRecognizer) -> Void)?
    var onDoubleTap: (@MainActor () -> Void)?
    /// +1: tăng khung ở vị trí đầu (trên/trái); -1: giảm.
    var onAccessibilityStep: (@MainActor (Int) -> Void)?
    var onAccessibilitySwap: (@MainActor () -> Void)?

    private let handle = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemBackground
        handle.backgroundColor = .tertiaryLabel
        handle.isUserInteractionEnabled = false
        addSubview(handle)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    /// Vùng chạm 44 pt quanh tay nắm, có thể tràn ra ngoài thanh chia mảnh.
    var handleHitRect: CGRect {
        switch axis {
        case .vertical:
            CGRect(x: bounds.midX - Self.hitLength / 2, y: bounds.midY - Self.hitThickness / 2,
                   width: Self.hitLength, height: Self.hitThickness)
        case .horizontal:
            CGRect(x: bounds.midX - Self.hitThickness / 2, y: bounds.midY - Self.hitLength / 2,
                   width: Self.hitThickness, height: Self.hitLength)
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        !isHidden && handleHitRect.contains(point)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let long: CGFloat = isDragging ? 48 : 36
        let thin: CGFloat = 5
        let size = axis == .vertical ? CGSize(width: long, height: thin) : CGSize(width: thin, height: long)
        handle.bounds = CGRect(origin: .zero, size: size)
        handle.center = CGPoint(x: bounds.midX, y: bounds.midY)
        handle.layer.cornerRadius = thin / 2
    }

    override func accessibilityIncrement() { onAccessibilityStep?(1) }

    override func accessibilityDecrement() { onAccessibilityStep?(-1) }

    override func accessibilityActivate() -> Bool {
        onDoubleTap?()
        return true
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        onPan?(gesture)
    }

    @objc private func handleDoubleTap() {
        onDoubleTap?()
    }

    private func updateAccessibilityHint() {
        accessibilityHint = axis == .vertical
            ? "Vuốt lên hoặc xuống để đổi kích thước khung trên. Chạm hai lần để chia đều."
            : "Vuốt lên hoặc xuống để đổi kích thước khung trái. Chạm hai lần để chia đều."
    }
}
