import Foundation

/// Định danh ổn định của một phiên duyệt.
///
/// Định danh không bao giờ đổi theo vị trí: phiên A vẫn là A dù đang ở trên, ở dưới,
/// bên trái, bên phải hay đang phóng to. Vị trí được mô tả riêng bằng `SplitArrangement`.
enum SessionID: String, CaseIterable, Codable, Sendable {
    case a = "A"
    case b = "B"

    var label: String { rawValue }

    var other: SessionID { self == .a ? .b : .a }
}
