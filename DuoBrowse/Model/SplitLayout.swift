import CoreGraphics

/// Trục chia: `.vertical` = A/B trên–dưới, `.horizontal` = trái–phải.
enum SplitAxis: Equatable, Sendable {
    case vertical
    case horizontal

    /// Trục được quyết định từ kích thước cửa sổ, vốn không bị bàn phím thu hẹp.
    /// Với app toàn màn hình trên iPhone, đó chính là hướng giao diện thực tế.
    init(windowSize: CGSize) {
        self = windowSize.width > windowSize.height ? .horizontal : .vertical
    }
}

/// Giới hạn tỉ lệ người dùng có thể chọn.
enum SplitRatio {
    static let minimum = 0.25
    static let maximum = 0.75
    static let balanced = 0.5
    static let accessibilityStep = 0.05

    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return balanced }
        return min(max(value, minimum), maximum)
    }
}

/// Cách sắp xếp hai phiên do người dùng chọn.
///
/// Đây là trạng thái bền vững (thứ tự + tỉ lệ được lưu). Các điều chỉnh tạm thời
/// khi bàn phím mở nằm trong `KeyboardContext` và không bao giờ ghi vào đây.
struct SplitArrangement: Equatable, Sendable {
    /// Phiên ở vị trí đầu: trên khi chia dọc, trái khi chia ngang.
    var first: SessionID = .a
    /// Phần vùng dùng được (sau khi trừ thanh chia) dành cho vị trí đầu.
    private(set) var firstFraction: Double = SplitRatio.balanced
    /// Phiên đang phóng to. Không lưu: mở lại app luôn về chế độ chia.
    var maximized: SessionID?

    init(first: SessionID = .a, firstFraction: Double = SplitRatio.balanced, maximized: SessionID? = nil) {
        self.first = first
        self.firstFraction = SplitRatio.clamped(firstFraction)
        self.maximized = maximized
    }

    var second: SessionID { first.other }

    func fraction(of id: SessionID) -> Double {
        id == first ? firstFraction : 1 - firstFraction
    }

    mutating func setFirstFraction(_ value: Double) {
        firstFraction = SplitRatio.clamped(value)
    }

    /// Đổi chỗ: mỗi phiên mang theo phần diện tích của mình sang vị trí mới.
    mutating func swapPositions() {
        first = first.other
        firstFraction = SplitRatio.clamped(1 - firstFraction)
    }

    /// Chia đều 50/50 và luôn quay về chế độ hai khung.
    mutating func equalize() {
        firstFraction = SplitRatio.balanced
        maximized = nil
    }

    mutating func toggleMaximize(_ id: SessionID) {
        maximized = maximized == id ? nil : id
    }
}

/// Bối cảnh bàn phím của lần bố cục hiện tại. `nil` nghĩa là bàn phím đang ẩn.
struct KeyboardContext: Equatable, Sendable {
    /// Phiên chứa trường đang nhập, nếu xác định được.
    var focused: SessionID?
    /// Tỉ lệ tạm khi người dùng kéo thanh chia lúc bàn phím mở. Không được lưu.
    var temporaryFirstFraction: Double?
}

/// Trạng thái màn hình chia: sắp xếp người dùng chọn cộng bối cảnh bàn phím tạm thời.
struct SplitScreenState: Equatable, Sendable {
    private(set) var arrangement: SplitArrangement
    private(set) var keyboard: KeyboardContext?

    init(arrangement: SplitArrangement, keyboard: KeyboardContext? = nil) {
        self.arrangement = arrangement
        self.keyboard = keyboard
    }

    /// Phần được phép ghi xuống đĩa. Không bao giờ chứa tỉ lệ tạm của bàn phím.
    var persistedLayout: LayoutSettings {
        LayoutSettings(first: arrangement.first, firstFraction: arrangement.firstFraction)
    }

    mutating func keyboardDidAppear(focused: SessionID?) {
        if keyboard == nil {
            keyboard = KeyboardContext(focused: focused)
        } else {
            keyboard?.focused = focused
        }
    }

    /// Bàn phím đóng: bỏ mọi điều chỉnh tạm, trả đúng bố cục trước đó.
    mutating func keyboardDidDisappear() {
        keyboard = nil
    }

    /// Kéo thanh chia. Khi bàn phím mở, tỉ lệ chỉ là tạm thời.
    mutating func dragDivider(toFirstFraction value: Double) {
        if keyboard != nil {
            keyboard?.temporaryFirstFraction = SplitRatio.clamped(value)
        } else {
            arrangement.setFirstFraction(value)
        }
    }

    mutating func swapPositions() {
        arrangement.swapPositions()
        if let temporary = keyboard?.temporaryFirstFraction {
            keyboard?.temporaryFirstFraction = SplitRatio.clamped(1 - temporary)
        }
    }

    mutating func equalize() {
        arrangement.equalize()
        keyboard?.temporaryFirstFraction = nil
    }

    mutating func toggleMaximize(_ id: SessionID) {
        arrangement.toggleMaximize(id)
    }
}

// MARK: - Engine bố cục

/// Cách một khung được trình bày trong một lần bố cục.
enum PanePresentation: Equatable, Sendable {
    /// Hàng điều khiển và nội dung web.
    case full
    /// Chỉ còn một hàng nhận diện, khi bàn phím làm thiếu chỗ cho khung đang gõ.
    case compact
    /// Khung kia đang phóng to.
    case hidden
}

struct PaneLayout: Equatable, Sendable {
    var frame: CGRect
    var presentation: PanePresentation
}

struct SplitLayoutMetrics: Equatable, Sendable {
    var dividerThickness: CGFloat = 12
    /// Chiều cao một hàng điều khiển (thay đổi theo Dynamic Type).
    var headerHeight: CGFloat = 44
    /// Chiều dài tối thiểu có ích của một khung khi chia dọc / chia ngang.
    var minimumPaneHeight: CGFloat = 150
    var minimumPaneWidth: CGFloat = 220
    /// Khi bàn phím mở ở chế độ dọc, khung đang gõ được nới tới ít nhất chiều cao này.
    var minimumTypingHeight: CGFloat = 280

    func minimumPaneLength(for axis: SplitAxis) -> CGFloat {
        axis == .vertical ? minimumPaneHeight : minimumPaneWidth
    }
}

struct SplitLayoutInput: Equatable, Sendable {
    /// Vùng chứa: đã trừ safe area và phần bàn phím che.
    var bounds: CGRect
    var axis: SplitAxis
    var arrangement: SplitArrangement
    var keyboard: KeyboardContext?
    var metrics = SplitLayoutMetrics()
}

struct SplitLayoutResult: Equatable, Sendable {
    var first: PaneLayout
    var second: PaneLayout
    /// `nil` khi một khung đang phóng to.
    var divider: CGRect?
    /// Tỉ lệ thực tế cho vị trí đầu sau giới hạn và điều chỉnh bàn phím.
    var appliedFirstFraction: Double

    func layout(for id: SessionID, in arrangement: SplitArrangement) -> PaneLayout {
        id == arrangement.first ? first : second
    }
}

/// Hàm thuần tính khung cho hai phiên. Không có trạng thái, không chạm UIKit, dễ kiểm thử.
enum SplitLayoutEngine {
    static func layout(_ input: SplitLayoutInput) -> SplitLayoutResult {
        let bounds = input.bounds.standardized
        let arrangement = input.arrangement
        let metrics = input.metrics
        let axis = input.axis

        if let maximized = arrangement.maximized {
            let full = PaneLayout(frame: bounds, presentation: .full)
            let hidden = PaneLayout(frame: .zero, presentation: .hidden)
            let firstIsMaximized = maximized == arrangement.first
            return SplitLayoutResult(
                first: firstIsMaximized ? full : hidden,
                second: firstIsMaximized ? hidden : full,
                divider: nil,
                appliedFirstFraction: firstIsMaximized ? 1 : 0
            )
        }

        let length = axis == .vertical ? bounds.height : bounds.width
        let thickness = min(metrics.dividerThickness, max(0, length))
        let usable = max(0, length - thickness)
        let range = allowedFirstFractionRange(usableLength: usable, axis: axis, metrics: metrics)

        var firstFraction = clamp(arrangement.firstFraction, to: range)
        var firstPresentation = PanePresentation.full
        var secondPresentation = PanePresentation.full

        if let keyboard = input.keyboard {
            if let temporary = keyboard.temporaryFirstFraction {
                firstFraction = clamp(temporary, to: range)
            } else if axis == .vertical, let focused = keyboard.focused, usable > 0 {
                let focusedIsFirst = focused == arrangement.first
                let focusedLength = usable * CGFloat(focusedIsFirst ? firstFraction : 1 - firstFraction)
                let target = metrics.minimumTypingHeight
                if focusedLength < target {
                    let focusedFraction: Double
                    if usable - target >= metrics.minimumPaneHeight {
                        // Đủ chỗ: chỉ nới khung đang gõ, khung kia vẫn dùng được.
                        focusedFraction = Double(target / usable)
                    } else {
                        // Thiếu chỗ: thu khung còn lại thành một hàng nhận diện.
                        let compactLength = min(metrics.headerHeight, usable / 2)
                        focusedFraction = Double((usable - compactLength) / usable)
                        if focusedIsFirst { secondPresentation = .compact } else { firstPresentation = .compact }
                    }
                    firstFraction = focusedIsFirst ? focusedFraction : 1 - focusedFraction
                }
            }
        }

        let firstLength = (usable * CGFloat(firstFraction)).rounded()
        let secondLength = max(0, usable - firstLength)

        let firstFrame: CGRect
        let dividerFrame: CGRect
        let secondFrame: CGRect
        switch axis {
        case .vertical:
            firstFrame = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: firstLength)
            dividerFrame = CGRect(x: bounds.minX, y: firstFrame.maxY, width: bounds.width, height: thickness)
            secondFrame = CGRect(x: bounds.minX, y: dividerFrame.maxY, width: bounds.width, height: secondLength)
        case .horizontal:
            firstFrame = CGRect(x: bounds.minX, y: bounds.minY, width: firstLength, height: bounds.height)
            dividerFrame = CGRect(x: firstFrame.maxX, y: bounds.minY, width: thickness, height: bounds.height)
            secondFrame = CGRect(x: dividerFrame.maxX, y: bounds.minY, width: secondLength, height: bounds.height)
        }

        return SplitLayoutResult(
            first: PaneLayout(frame: firstFrame, presentation: firstPresentation),
            second: PaneLayout(frame: secondFrame, presentation: secondPresentation),
            divider: dividerFrame,
            appliedFirstFraction: usable > 0 ? Double(firstLength / usable) : SplitRatio.balanced
        )
    }

    /// Khoảng tỉ lệ cho phép: 25–75% nếu đủ chỗ, hẹp hơn để mỗi khung giữ chiều dài tối thiểu có ích.
    /// Khi quá nhỏ cho cả hai, chia đều thay vì tạo khung âm hoặc ràng buộc mâu thuẫn.
    static func allowedFirstFractionRange(
        usableLength: CGFloat, axis: SplitAxis, metrics: SplitLayoutMetrics
    ) -> ClosedRange<Double> {
        guard usableLength > 0 else { return SplitRatio.balanced...SplitRatio.balanced }
        let minimumShare = Double(metrics.minimumPaneLength(for: axis) / usableLength)
        let lower = max(SplitRatio.minimum, minimumShare)
        let upper = min(SplitRatio.maximum, 1 - minimumShare)
        return lower <= upper ? lower...upper : SplitRatio.balanced...SplitRatio.balanced
    }

    /// Tỉ lệ vị trí đầu tương ứng với tâm thanh chia đặt tại `center` (tọa độ của vùng chứa),
    /// đã giới hạn theo khoảng cho phép.
    static func firstFraction(
        forDividerCenter center: CGFloat, in bounds: CGRect, axis: SplitAxis, metrics: SplitLayoutMetrics
    ) -> Double {
        let origin = axis == .vertical ? bounds.minY : bounds.minX
        let length = axis == .vertical ? bounds.height : bounds.width
        let thickness = min(metrics.dividerThickness, max(0, length))
        let usable = length - thickness
        guard usable > 0 else { return SplitRatio.balanced }
        let raw = Double((center - origin - thickness / 2) / usable)
        let range = allowedFirstFractionRange(usableLength: usable, axis: axis, metrics: metrics)
        return clamp(raw, to: range)
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return SplitRatio.balanced }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
