import UIKit

/// Giá trị giao diện dùng chung cho cả khung A và B: khoảng cách, kích thước, màu và thời lượng.
enum Design {
    /// Thang khoảng cách 4–8–12–16 pt.
    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
    }

    enum Metrics {
        /// Hàng điều khiển ở cỡ chữ mặc định; cộng đường tiến độ thành 50 pt.
        static let toolbarRowHeight: CGFloat = 48
        /// Giới hạn trên của hàng điều khiển khi chữ rất lớn, để luôn là một hàng.
        static let toolbarRowMaximumHeight: CGFloat = 62
        /// Đường tiến độ được dành sẵn ngay dưới hàng điều khiển.
        static let progressHeight: CGFloat = 2
        static let touchTarget: CGFloat = 44
        static let badgeSize: CGFloat = 28
        static let addressFieldHeight: CGFloat = 36
        static let cornerRadius: CGFloat = 10

        /// Khoảng trống trực quan giữa hai khung.
        static let dividerThickness: CGFloat = 8
        static let handleLength: CGFloat = 36
        static let handleThickness: CGFloat = 5
        /// Vùng bắt đầu kéo quanh tay nắm: dài 120 pt dọc theo thanh chia.
        static let dividerGrabLength: CGFloat = 120
        /// Phần vùng kéo tràn sang nội dung web. Không tràn lên ô địa chỉ của khung sau.
        static let dividerGrabOverhang: CGFloat = 16
        /// Phần lề trên của hàng điều khiển (phía trên ô địa chỉ) mà vùng kéo được phép dùng.
        static let dividerGrabIntoToolbar: CGFloat = 4

        /// Dưới bề rộng này, Quay lại chuyển vào menu Thêm để ô địa chỉ còn đủ chỗ.
        static let compactToolbarWidth: CGFloat = 320
        /// Dưới bề rộng này, nút Các tab cũng chuyển vào menu Thêm (thành “Các tab (n)”).
        static let narrowToolbarWidth: CGFloat = 290
    }

    enum Duration {
        /// Đổi nhãn, độ đậm tay nắm, nhãn tỉ lệ.
        static let label: TimeInterval = 0.12
        /// Căn về 50/50.
        static let snap: TimeInterval = 0.18
        /// Phóng to hoặc chia lại.
        static let resize: TimeInterval = 0.24
        /// Chỉ hiện đường tiến độ nếu vẫn đang tải sau khoảng này (tránh nháy khi tải rất nhanh).
        static let progressDelay: TimeInterval = 0.14
    }

    enum Palette {
        /// Màu nhấn duy nhất: xanh hệ thống, dùng chung cho cả A và B.
        static let accent = UIColor.systemBlue
        static let toolbarBackground = UIColor.secondarySystemBackground
        static let contentBackground = UIColor.systemBackground
        static let separator = UIColor.separator
        static let inactiveBadgeBorder = UIColor.secondaryLabel
        static let handle = UIColor.tertiaryLabel
        static let handleDragging = UIColor.label
        /// Nền thanh công cụ của tab riêng tư: màu đặc, khác hẳn tab thường ở cả giao diện sáng và tối.
        static let privateToolbarBackground = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.19, green: 0.16, blue: 0.32, alpha: 1)
                : UIColor(red: 0.89, green: 0.87, blue: 0.98, alpha: 1)
        }
        static let privateAccent = UIColor.systemIndigo
    }
}

/// Chính sách chuyển động: tôn trọng Reduce Motion của hệ thống.
@MainActor
enum Motion {
    /// Chỉ đặt từ đối số khởi chạy của UI test (bản Debug) để kiểm tra nhánh Reduce Motion.
    static var forcesReducedMotion = false

    static var isReduced: Bool { forcesReducedMotion || UIAccessibility.isReduceMotionEnabled }
}
