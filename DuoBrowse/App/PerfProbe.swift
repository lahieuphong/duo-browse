import os
import WebKit

/// Đo đạc nhẹ phục vụ kiểm thử hiệu năng (DUOBROWSE-05).
///
/// - Bộ đếm sự kiện chỉ có trong bản Debug: mỗi lần gọi chỉ cộng một số nguyên theo tên sự kiện cố định.
///   Không ghi URL, tiêu đề, nội dung nhập, cookie hay định danh nào. Bản Release biên dịch thành lệnh rỗng.
/// - Signpost dùng tên cố định cho vài thao tác lớn và có ở mọi cấu hình (để đo bản Release bằng Instruments
///   hoặc `XCTOSSignpostMetric`). Không gắn dữ liệu vào signpost; khi không có công cụ ghi vết, chi phí gần
///   như bằng không.
/// - Không giữ tham chiếu mạnh tới đối tượng nào: web view được theo dõi bằng bảng tham chiếu yếu.
enum PerfProbe {
    enum Event: String, CaseIterable, Sendable {
        /// `BrowserSession` đọc lại trạng thái từ WKWebView (mỗi thông báo KVO).
        case kvoSync
        /// Trạng thái của một tab thật sự đổi (gửi tới `PaneTabs`).
        case stateChange
        /// Trạng thái đổi nhưng chỉ khác giá trị tiến độ.
        case progressOnlyChange
        case tabSummary
        case tabsChangePosted
        /// Controller nhận thay đổi trạng thái của tab đang hiển thị.
        case currentTabStateDelivered
        case paneRender
        /// Chỉ cập nhật đường tiến độ (không vẽ lại thanh công cụ, thông báo, trang bắt đầu).
        case progressRender
        case bookmarkLookup
        case pairSort
        case pairSearch
        case startPagePairsUpdate
        /// Danh sách cặp ghim được tính lại và gán cho trang bắt đầu của hai khung.
        case startPagePairsApplied
        case pinnedButtonsRebuilt
        case tabIndicatorUpdate
        case layoutPass
        case paneApply
        case paneFrameChange
        /// `PaneView.layoutSubviews` (dàn lại thanh công cụ và vùng nội dung của một khung).
        case paneLayout
        case dividerAccessibilityUpdate
        case layoutSaved
        case sessionCreated
        case sessionClosed
        case sessionDeinit
        case webViewCreated
        case loadRequested
        case reloadRequested
        case fileWrite
        case pairListReload
        case tabListReload
        case historyListReload
        case bookmarkListReload
    }

    /// Signpost “Points of Interest” với tên cố định.
    static let signposter = OSSignposter(subsystem: "io.github.lahieuphong.DuoBrowse", category: .pointsOfInterest)

    #if DEBUG
    private static let counts = OSAllocatedUnfairLock(initialState: [Event: Int]())

    static func count(_ event: Event) {
        counts.withLock { $0[event, default: 0] += 1 }
    }

    /// Ảnh chụp bộ đếm (chỉ để kiểm thử).
    static func snapshot() -> [Event: Int] {
        counts.withLock { $0 }
    }

    static func reset() {
        counts.withLock { $0 = [:] }
    }

    @MainActor private static let webViews = NSHashTable<WKWebView>.weakObjects()

    @MainActor static func track(_ webView: WKWebView) {
        webViews.add(webView)
    }

    /// Số web view còn sống (bảng tham chiếu yếu, không giữ web view nào).
    @MainActor static var liveWebViewCount: Int { webViews.allObjects.count }
    #else
    @inline(__always) static func count(_ event: Event) {}
    @inline(__always) @MainActor static func track(_ webView: WKWebView) {}
    #endif
}
