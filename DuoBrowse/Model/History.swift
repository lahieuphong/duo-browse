import Foundation

/// Một lượt xem trong danh sách lịch sử bền vững của hồ sơ (khác lịch sử Quay lại/Tiến của tab).
struct HistoryEntry: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    var url: URL
    var title: String?
    var visited: Date

    var host: String { url.host() ?? url.absoluteString }
}

/// Lịch sử duyệt web của một hồ sơ. Thuần, không chạm đĩa.
///
/// Mặc định tắt. Chỉ nhận lượt xem đã qua `HistoryPolicy`; lượt tải lại liên tiếp cùng URL được gộp;
/// giữ tối đa `limit` mục, mới nhất trước.
struct HistoryLog: Equatable, Sendable {
    static let defaultLimit = 500

    var isRecording = false
    private(set) var entries: [HistoryEntry] = []
    let limit: Int

    init(isRecording: Bool = false, entries: [HistoryEntry] = [], limit: Int = HistoryLog.defaultLimit) {
        self.isRecording = isRecording
        self.limit = max(1, limit)
        // Dữ liệu đọc từ đĩa cũng phải qua chính sách lưu.
        self.entries = Array(
            entries
                .filter { URLSafetyPolicy.isStorable($0.url) }
                .sorted { $0.visited > $1.visited }
                .prefix(self.limit)
        )
    }

    /// Ghi một lượt xem đã được kiểm tra. Bỏ qua khi đang tắt ghi.
    @discardableResult
    mutating func record(_ visit: PageVisit) -> Bool {
        guard isRecording, URLSafetyPolicy.isStorable(visit.url),
              let key = URLSafetyPolicy.normalized(visit.url)
        else { return false }
        if var latest = entries.first, latest.url == key {
            // Tải lại hoặc mở lại ngay cùng trang: gộp vào lượt mới nhất.
            latest.visited = visit.date
            if let title = visit.title { latest.title = title }
            entries[0] = latest
            return true
        }
        entries.insert(HistoryEntry(id: UUID(), url: key, title: visit.title, visited: visit.date), at: 0)
        if entries.count > limit { entries.removeLast(entries.count - limit) }
        return true
    }

    mutating func remove(id: UUID) {
        entries.removeAll { $0.id == id }
    }

    mutating func removeAll() {
        entries = []
    }

    func search(_ query: String) -> [HistoryEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return entries }
        return entries.filter { LibrarySearch.matches(needle, title: $0.title, url: $0.url) }
    }

    struct Section: Equatable, Sendable {
        var title: String
        var entries: [HistoryEntry]
    }

    /// Nhóm Hôm nay, Hôm qua rồi từng ngày cụ thể theo lịch địa phương, mới nhất trước.
    static func sections(
        for entries: [HistoryEntry], now: Date = Date(), calendar: Calendar = .current,
        locale: Locale = Locale(identifier: "vi_VN")
    ) -> [Section] {
        var sections: [Section] = []
        var currentDay: Date?
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)
        var style = Date.FormatStyle(date: .complete, time: .omitted).locale(locale)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        for entry in entries.sorted(by: { $0.visited > $1.visited }) {
            let day = calendar.startOfDay(for: entry.visited)
            if day != currentDay {
                currentDay = day
                let title: String
                if day == today {
                    title = "Hôm nay"
                } else if day == yesterday {
                    title = "Hôm qua"
                } else {
                    title = entry.visited.formatted(style)
                }
                sections.append(Section(title: title, entries: []))
            }
            sections[sections.count - 1].entries.append(entry)
        }
        return sections
    }
}

/// Lượt xem hợp lệ để ghi vào lịch sử.
struct PageVisit: Equatable, Sendable {
    var url: URL
    var title: String?
    var date: Date
}

/// Một lượt điều hướng khung chính đã hoàn tất, kèm thông tin của đúng lần tải đó.
struct CompletedNavigation: Equatable, Sendable {
    var url: URL?
    var title: String?
    /// Mã HTTP của phản hồi khung chính, nếu có (trang lấy từ bộ nhớ đệm quay lại có thể không có).
    var statusCode: Int?
    var isFormSubmission: Bool
    /// Thế hệ lịch sử lúc điều hướng bắt đầu. Xóa hoặc tắt lịch sử làm tăng thế hệ, nên lượt tải
    /// bắt đầu trước đó hoàn tất muộn không được ghi.
    var historyToken: Int
}

/// Quyết định một lượt điều hướng hoàn tất có được ghi vào lịch sử không.
enum HistoryPolicy {
    static func visit(for navigation: CompletedNavigation, isPrivate: Bool, date: Date = Date()) -> PageVisit? {
        guard !isPrivate, !navigation.isFormSubmission, let url = navigation.url else { return nil }
        if let status = navigation.statusCode, !(200..<400).contains(status) { return nil }
        // URL đáng ngờ: bỏ qua cả URL lẫn tiêu đề.
        guard URLSafetyPolicy.isStorable(url), let key = URLSafetyPolicy.normalized(url) else { return nil }
        return PageVisit(url: key, title: URLSafetyPolicy.cleanedTitle(navigation.title), date: date)
    }
}

/// Theo dõi các lượt điều hướng khung chính của một web view để biết lượt nào hoàn tất thành công.
///
/// WebKit hỏi chính sách (`decided`) trước khi có đối tượng `WKNavigation`; khi điều hướng bắt đầu
/// (`started`), quyết định gần nhất được gắn vào đúng đối tượng đó. Redirect phía máy chủ dùng chung
/// một điều hướng nên chỉ hoàn tất một lần với địa chỉ đích. Lượt bị hủy hay lỗi bị bỏ.
struct NavigationTracker<Key: Hashable>: Sendable where Key: Sendable {
    private struct Info: Sendable {
        var isFormSubmission: Bool
        var statusCode: Int?
        var historyToken: Int
    }

    private var pendingDecision: Info?
    private var navigations: [Key: Info] = [:]
    /// Điều hướng đang ở giai đoạn tạm (chưa commit) gần nhất; phản hồi HTTP thuộc về nó.
    private var provisional: Key?

    init() {}

    mutating func decided(isFormSubmission: Bool, historyToken: Int) {
        pendingDecision = Info(isFormSubmission: isFormSubmission, statusCode: nil, historyToken: historyToken)
    }

    mutating func started(_ key: Key) {
        let info = pendingDecision ?? Info(isFormSubmission: false, statusCode: nil, historyToken: -1)
        pendingDecision = nil
        navigations[key] = info
        provisional = key
    }

    /// Redirect phía máy chủ: quyết định mới (cho địa chỉ đích) thay quyết định cũ của cùng điều hướng.
    mutating func redirected(_ key: Key) {
        guard var info = navigations[key] else { return }
        if let decision = pendingDecision {
            info.isFormSubmission = decision.isFormSubmission
            pendingDecision = nil
        }
        info.statusCode = nil
        navigations[key] = info
    }

    mutating func received(statusCode: Int?) {
        guard let provisional, navigations[provisional] != nil else { return }
        navigations[provisional]?.statusCode = statusCode
    }

    mutating func failed(_ key: Key) {
        navigations[key] = nil
        if provisional == key { provisional = nil }
    }

    mutating func finished(_ key: Key, url: URL?, title: String?) -> CompletedNavigation? {
        guard let info = navigations.removeValue(forKey: key) else { return nil }
        if provisional == key { provisional = nil }
        return CompletedNavigation(
            url: url, title: title, statusCode: info.statusCode,
            isFormSubmission: info.isFormSubmission, historyToken: info.historyToken
        )
    }

    /// Bỏ mọi lượt đang theo dõi (đóng tab).
    mutating func reset() {
        pendingDecision = nil
        navigations = [:]
        provisional = nil
    }
}
