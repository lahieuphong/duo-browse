import Foundation

/// Một dấu trang của một hồ sơ. URL luôn là HTTPS đã chuẩn hóa và đã qua `URLSafetyPolicy`.
struct Bookmark: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    var title: String
    var url: URL
    var created: Date
    var modified: Date

    var host: String { url.host() ?? url.absoluteString }
}

/// Danh sách dấu trang của một hồ sơ (A hoặc B). Thuần, không chạm đĩa.
struct BookmarkList: Equatable, Sendable {
    /// Mới sửa gần nhất ở đầu.
    private(set) var items: [Bookmark] = []

    init(items: [Bookmark] = []) {
        // Dữ liệu đọc từ đĩa cũng phải qua chính sách lưu và chống trùng.
        var seen = Set<URL>()
        self.items = items
            .filter { URLSafetyPolicy.isStorable($0.url) }
            .compactMap { item in
                guard let key = URLSafetyPolicy.normalized(item.url), seen.insert(key).inserted else { return nil }
                var copy = item
                copy.url = key
                return copy
            }
            .sorted { $0.modified > $1.modified }
    }

    func bookmark(for url: URL?) -> Bookmark? {
        PerfProbe.count(.bookmarkLookup)
        guard let url, let key = URLSafetyPolicy.normalized(url) else { return nil }
        return items.first { $0.url == key }
    }

    func bookmark(id: UUID) -> Bookmark? { items.first { $0.id == id } }

    /// Lưu sau khi người dùng xác nhận. Trùng URL (sau chuẩn hóa) thì sửa mục đang có thay vì thêm mới.
    /// Khi sửa một mục sang URL của mục khác, hai mục được gộp làm một.
    mutating func save(title rawTitle: String, url: URL, editing id: UUID? = nil, now: Date = Date())
        -> Result<Bookmark, StorageRejection> {
        if let rejection = URLSafetyPolicy.rejection(for: url) { return .failure(rejection) }
        guard let key = URLSafetyPolicy.normalized(url) else { return .failure(.malformed) }
        let title = URLSafetyPolicy.cleanedTitle(rawTitle) ?? (key.host() ?? key.absoluteString)

        let editedIndex = id.flatMap { id in items.firstIndex { $0.id == id } }
        let duplicateIndex = items.firstIndex { $0.url == key }
        var bookmark: Bookmark
        switch (editedIndex, duplicateIndex) {
        case let (edited?, duplicate?) where edited != duplicate:
            bookmark = items[edited]
            items.remove(at: duplicate)
        case let (edited?, _):
            bookmark = items[edited]
        case let (nil, duplicate?):
            bookmark = items[duplicate]
        case (nil, nil):
            bookmark = Bookmark(id: UUID(), title: title, url: key, created: now, modified: now)
        }
        bookmark.title = title
        bookmark.url = key
        bookmark.modified = now
        items.removeAll { $0.id == bookmark.id }
        items.insert(bookmark, at: 0)
        return .success(bookmark)
    }

    mutating func remove(id: UUID) {
        items.removeAll { $0.id == id }
    }

    /// Tìm theo tiêu đề hoặc tên miền, không phân biệt hoa thường và dấu.
    func search(_ query: String) -> [Bookmark] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return items }
        return items.filter { LibrarySearch.matches(needle, title: $0.title, url: $0.url) }
    }
}

enum LibrarySearch {
    static func matches(_ needle: String, title: String?, url: URL) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if let title, title.range(of: needle, options: options) != nil { return true }
        if let host = url.host(), host.range(of: needle, options: options) != nil { return true }
        return false
    }

    /// Chữ thường, bỏ dấu tiếng Việt (kể cả đ → d) để tìm “trien khai” ra “Triển khai”.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "vi"))
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
    }
}
