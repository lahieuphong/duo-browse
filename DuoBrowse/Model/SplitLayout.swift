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
    /// Thả cách mốc giữa tối đa 2 điểm phần trăm thì căn về 50/50.
    static let snapTolerance = 0.02

    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return balanced }
        return min(max(value, minimum), maximum)
    }

    /// `true` nếu tỉ lệ đủ gần mốc giữa để căn về 50/50 khi thả tay.
    static func shouldSnapToBalance(_ value: Double) -> Bool {
        value.isFinite && abs(value - balanced) <= snapTolerance + 1e-9
    }

    /// Phần trăm của hai vùng theo thứ tự nhìn (trên/trái trước), luôn cộng lại bằng 100.
    static func percentages(firstFraction: Double) -> (first: Int, second: Int) {
        let value = firstFraction.isFinite ? min(max(firstFraction, 0), 1) : balanced
        let first = Int((value * 100).rounded())
        return (first, 100 - first)
    }

    /// Nhãn hiển thị tạm khi kéo, ví dụ “40/60”.
    static func label(firstFraction: Double) -> String {
        let percent = percentages(firstFraction: firstFraction)
        return "\(percent.first)/\(percent.second)"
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
///
/// Bố cục tránh bàn phím được tính từ bối cảnh này mỗi lần bố cục và không bao giờ được lưu.
struct KeyboardContext: Equatable, Sendable {
    enum Field: Equatable, Sendable {
        /// Ô địa chỉ native ở hàng điều khiển: chỉ cần hàng đó nhìn thấy được.
        case address
        /// Trường nhập trong trang web: khung cần đủ cao để thấy trường và ngữ cảnh.
        case webContent
    }

    /// Phiên chứa trường đang nhập, nếu xác định được.
    var focused: SessionID?
    var field: Field = .webContent
    /// Người dùng vừa chủ động kéo hoặc chia đều khi bàn phím đang mở: hiện đúng lựa chọn đó,
    /// không điều chỉnh tránh bàn phím nữa cho tới khi đổi trường nhập hoặc bàn phím đóng.
    var userAdjusted = false
}

/// Trạng thái màn hình chia: sắp xếp người dùng chọn cộng bối cảnh bàn phím tạm thời.
struct SplitScreenState: Equatable, Sendable {
    /// Điểm quay về nếu lượt kéo đang diễn ra bị hủy (xoay máy, chuyển nền, hệ thống hủy cử chỉ).
    private struct DragOrigin: Equatable, Sendable {
        var arrangement: SplitArrangement
        var userAdjusted: Bool?
    }

    private(set) var arrangement: SplitArrangement
    private(set) var keyboard: KeyboardContext?
    private var dragOrigin: DragOrigin?

    init(arrangement: SplitArrangement, keyboard: KeyboardContext? = nil) {
        self.arrangement = arrangement
        self.keyboard = keyboard
    }

    /// Phần được phép ghi xuống đĩa. Không bao giờ chứa bố cục tránh bàn phím.
    var persistedLayout: LayoutSettings {
        LayoutSettings(first: arrangement.first, firstFraction: arrangement.firstFraction)
    }

    var isDraggingDivider: Bool { dragOrigin != nil }

    // MARK: Bàn phím

    mutating func keyboardDidAppear(focused: SessionID?, field: KeyboardContext.Field = .webContent) {
        guard var context = keyboard else {
            keyboard = KeyboardContext(focused: focused, field: field)
            return
        }
        if context.focused != focused || context.field != field {
            // Trường mới (ví dụ từ ô nhập A sang B): tính lại vùng tránh bàn phím cho trường đó.
            context.userAdjusted = false
        }
        context.focused = focused
        context.field = field
        keyboard = context
    }

    /// Bàn phím đóng: bỏ mọi điều chỉnh tránh bàn phím, trả về bố cục người dùng đã chọn.
    mutating func keyboardDidDisappear() {
        keyboard = nil
    }

    // MARK: Thanh chia

    mutating func beginDividerDrag() {
        dragOrigin = DragOrigin(arrangement: arrangement, userAdjusted: keyboard?.userAdjusted)
    }

    /// Kéo thanh chia (hoặc VoiceOver tăng/giảm). Đây là lựa chọn chủ động của người dùng,
    /// kể cả khi bàn phím đang mở: đóng bàn phím sẽ giữ tỉ lệ này.
    mutating func dragDivider(toFirstFraction value: Double) {
        arrangement.setFirstFraction(value)
        keyboard?.userAdjusted = true
    }

    /// Kết thúc lượt kéo. Trả về `true` nếu đã căn về 50/50 vì thả gần mốc giữa.
    @discardableResult
    mutating func endDividerDrag() -> Bool {
        dragOrigin = nil
        guard SplitRatio.shouldSnapToBalance(arrangement.firstFraction),
              arrangement.firstFraction != SplitRatio.balanced
        else { return false }
        arrangement.setFirstFraction(SplitRatio.balanced)
        return true
    }

    /// Lượt kéo bị hủy: trả lại đúng bố cục trước khi kéo.
    mutating func cancelDividerDrag() {
        guard let origin = dragOrigin else { return }
        dragOrigin = nil
        arrangement = origin.arrangement
        if let userAdjusted = origin.userAdjusted {
            keyboard?.userAdjusted = userAdjusted
        }
    }

    // MARK: Lệnh bố cục

    /// Đổi chỗ chỉ đổi vị trí hai phiên. Vùng tránh bàn phím được tính lại cho vị trí mới.
    mutating func swapPositions() {
        arrangement.swapPositions()
    }

    mutating func equalize() {
        arrangement.equalize()
        keyboard?.userAdjusted = true
    }

    /// Phóng to/chia lại không thoát hay đổi bối cảnh bàn phím.
    mutating func toggleMaximize(_ id: SessionID) {
        arrangement.toggleMaximize(id)
    }

    /// Áp dụng bố cục đã lưu của một cặp website: bỏ lượt kéo dở (không quay về điểm cũ), thoát phóng to,
    /// đặt thứ tự và tỉ lệ đúng một lần. Đây là lựa chọn chủ động của người dùng, kể cả khi bàn phím đang mở.
    mutating func apply(_ layout: LayoutSettings) {
        dragOrigin = nil
        arrangement = SplitArrangement(first: layout.first, firstFraction: layout.firstFraction)
        keyboard?.userAdjusted = true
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
    var dividerThickness: CGFloat = 8
    /// Chiều cao hàng điều khiển kèm đường tiến độ (thay đổi theo Dynamic Type).
    var headerHeight: CGFloat = 50
    /// Chiều dài tối thiểu có ích của một khung khi chia dọc / chia ngang.
    var minimumPaneHeight: CGFloat = 156
    var minimumPaneWidth: CGFloat = 220
    /// Khi gõ vào trang web ở chế độ dọc, khung đang gõ được nới tới ít nhất chiều cao này.
    var minimumTypingHeight: CGFloat = 286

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
    /// Chiều dài vùng chứa theo trục chia khi không có bàn phím. Dùng để giữ nguyên vị trí
    /// khung không gõ và mép trên khung đang gõ khi bàn phím mở. `nil` = bằng `bounds`.
    var restingLength: CGFloat?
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

        var firstLength = (usable * CGFloat(clamp(arrangement.firstFraction, to: range))).rounded()
        var firstPresentation = PanePresentation.full
        var secondPresentation = PanePresentation.full

        if let keyboard = input.keyboard, !keyboard.userAdjusted, axis == .vertical,
           let focused = keyboard.focused, usable > 0 {
            let avoided = keyboardAvoidingFirstLength(
                focusedIsFirst: focused == arrangement.first, field: keyboard.field, usable: usable,
                restingUsable: max(usable, (input.restingLength ?? length) - thickness),
                fraction: arrangement.firstFraction, metrics: metrics
            )
            firstLength = avoided.firstLength
            if avoided.collapsesFirst { firstPresentation = .compact }
            if avoided.collapsesSecond { secondPresentation = .compact }
        }
        firstLength = min(max(0, firstLength), usable)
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

    /// Bố cục tránh bàn phím khi chia dọc, tách khỏi tỉ lệ người dùng đã chọn.
    ///
    /// Giữ nguyên chỗ của khung không gõ và mép trên của khung đang gõ như lúc chưa có bàn phím,
    /// để nội dung web không bị dịch. Chỉ khi khung đang gõ thiếu chỗ mới dời thanh chia; nếu vẫn
    /// thiếu, khung kia thu thành một hàng nhận diện (vẫn thấy nhãn A/B).
    private static func keyboardAvoidingFirstLength(
        focusedIsFirst: Bool, field: KeyboardContext.Field, usable: CGFloat, restingUsable: CGFloat,
        fraction: Double, metrics: SplitLayoutMetrics
    ) -> (firstLength: CGFloat, collapsesFirst: Bool, collapsesSecond: Bool) {
        let restingRange = allowedFirstFractionRange(usableLength: restingUsable, axis: .vertical, metrics: metrics)
        let restingFirst = (restingUsable * CGFloat(clamp(fraction, to: restingRange))).rounded()
        let focusMinimum = min(usable, field == .address ? metrics.headerHeight : metrics.minimumTypingHeight)
        let compactLength = min(metrics.headerHeight, usable / 2)

        if focusedIsFirst {
            let firstLength = max(restingFirst, focusMinimum)
            if usable - firstLength < metrics.minimumPaneHeight {
                return (usable - compactLength, false, true)
            }
            return (firstLength, false, false)
        }

        // Khung đang gõ ở sau: giữ mép trên của nó nếu phần còn lại trên bàn phím đủ dùng.
        if usable - restingFirst >= focusMinimum {
            return (restingFirst, false, false)
        }
        let firstLength = usable - focusMinimum
        if firstLength < metrics.minimumPaneHeight {
            return (compactLength, true, false)
        }
        return (firstLength, false, false)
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
