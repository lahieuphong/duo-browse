import Foundation

/// Một cặp website: tên, địa chỉ HTTPS gắn với hồ sơ A và hồ sơ B, thứ tự hiển thị và tỉ lệ chia.
///
/// Địa chỉ gắn theo nhãn hồ sơ A/B, không theo vị trí trên màn hình. Không chứa cookie, nội dung trang,
/// dữ liệu biểu mẫu, vị trí cuộn, TabID hay ảnh xem trước.
struct WebsitePair: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    var name: String
    var urlA: URL
    var urlB: URL
    /// Hồ sơ ở vị trí đầu: trên khi cầm dọc, trái khi xoay ngang.
    var first: SessionID
    /// Phần diện tích của vị trí đầu, giữ đúng giá trị đã chọn (25–75%). Chỉ làm tròn khi hiển thị và so trùng.
    var firstFraction: Double
    var isPinned: Bool
    let createdAt: Date
    var modifiedAt: Date

    func url(for id: SessionID) -> URL { id == .a ? urlA : urlB }

    var layout: LayoutSettings { LayoutSettings(first: first, firstFraction: firstFraction) }

    /// Phần trăm (làm tròn) của một hồ sơ.
    func percent(of id: SessionID) -> Int {
        let percent = SplitRatio.percentages(firstFraction: firstFraction)
        return id == first ? percent.first : percent.second
    }

    /// Tên miền thật của một bên (không phải tiêu đề trang).
    func host(of id: SessionID) -> String { url(for: id).host() ?? url(for: id).absoluteString }

    /// Mô tả vị trí cho VoiceOver và dòng phụ, ví dụ “B ở trên 65%, A ở dưới 35%”.
    func placementDescription(axis: SplitAxis = .vertical) -> String {
        PairPlacement(first: first, firstFraction: firstFraction).description(axis: axis)
    }
}

/// Thứ tự và tỉ lệ của một cặp, dùng chung cho danh sách, trình sửa và VoiceOver.
struct PairPlacement: Equatable, Sendable {
    var first: SessionID
    var firstFraction: Double

    func description(axis: SplitAxis = .vertical) -> String {
        let percent = SplitRatio.percentages(firstFraction: firstFraction)
        let (firstPlace, secondPlace) = axis == .vertical ? ("trên", "dưới") : ("trái", "phải")
        return "\(first.label) ở \(firstPlace) \(percent.first)%, \(first.other.label) ở \(secondPlace) \(percent.second)%"
    }
}

/// Nội dung đã kiểm tra của trình sửa, sẵn sàng lưu.
struct PairDraft: Equatable, Sendable {
    var name: String
    var urlA: URL
    var urlB: URL
    var first: SessionID
    var firstFraction: Double

    func url(for id: SessionID) -> URL { id == .a ? urlA : urlB }

    /// Tên khi người dùng để trống: hai tên miền thật.
    var fallbackName: String {
        "\(urlA.host() ?? "A") + \(urlB.host() ?? "B")"
    }

    /// Bản nháp dùng để cập nhật một cặp đã có: tên để trống thì giữ tên của cặp đó thay vì tên tự tạo.
    func updating(_ existing: WebsitePair) -> PairDraft {
        guard (URLSafetyPolicy.cleanedTitle(name) ?? "").isEmpty else { return self }
        var draft = self
        draft.name = existing.name
        return draft
    }
}

/// Lý do một cặp không lưu hoặc không mở được. Thông điệp không chứa URL đầy đủ.
enum PairProblem: Error, Equatable, Sendable {
    case invalidURL(SessionID, StorageRejection)
    case invalidLayout
    /// Trùng hoàn toàn (hai URL theo A/B, thứ tự và phần trăm) với một cặp đã có.
    case duplicate(UUID)
    case notFound

    var message: String {
        switch self {
        case .invalidURL(let id, let rejection):
            "Địa chỉ hồ sơ \(id.label): \(rejection.message)"
        case .invalidLayout:
            "Tỉ lệ chia phải nằm trong khoảng 25–75%."
        case .duplicate:
            "Đã có cặp giống hệt (cùng hai địa chỉ theo A/B, thứ tự và tỉ lệ)."
        case .notFound:
            "Cặp này không còn trong danh sách."
        }
    }
}

/// Danh sách cặp trong bộ nhớ: kiểm tra, so trùng, sắp xếp và tìm kiếm. Không chạm đĩa.
struct PairList: Equatable, Sendable {
    static let nameLimit = 80

    private(set) var items: [WebsitePair]

    init(items: [WebsitePair] = []) {
        self.items = items
    }

    func pair(id: UUID) -> WebsitePair? { items.first { $0.id == id } }

    /// Cặp ghim trước; trong mỗi nhóm, sửa gần nhất trước; hòa thì theo thời điểm tạo rồi theo ID (ổn định).
    var sorted: [WebsitePair] {
        PerfProbe.count(.pairSort)
        return items.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt > rhs.modifiedAt }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    var pinned: [WebsitePair] { sorted.filter(\.isPinned) }

    /// Tìm theo tên (có hoặc không dấu tiếng Việt) và theo tên miền của hai bên.
    func search(_ query: String) -> [WebsitePair] {
        PerfProbe.count(.pairSearch)
        let needle = LibrarySearch.folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return sorted }
        return sorted.filter { pair in
            [pair.name, pair.host(of: .a), pair.host(of: .b)].contains { LibrarySearch.folded($0).contains(needle) }
        }
    }

    // MARK: Kiểm tra

    /// Kiểm tra một bản nháp (địa chỉ phải là HTTPS đã chuẩn hóa và lưu được, tỉ lệ 25–75%).
    static func validate(_ draft: PairDraft) -> Result<PairDraft, PairProblem> {
        var checked = draft
        for id in SessionID.allCases {
            let url = draft.url(for: id)
            if let rejection = URLSafetyPolicy.rejection(for: url) { return .failure(.invalidURL(id, rejection)) }
            guard let normalized = URLSafetyPolicy.normalized(url) else { return .failure(.invalidURL(id, .malformed)) }
            if id == .a { checked.urlA = normalized } else { checked.urlB = normalized }
        }
        guard isValidFraction(draft.firstFraction) else { return .failure(.invalidLayout) }
        let name = URLSafetyPolicy.cleanedTitle(draft.name) ?? ""
        checked.name = String((name.isEmpty ? checked.fallbackName : name).prefix(nameLimit))
        return .success(checked)
    }

    static func isValidFraction(_ value: Double) -> Bool {
        value.isFinite && value >= SplitRatio.minimum - 0.0001 && value <= SplitRatio.maximum + 0.0001
    }

    /// Cặp trùng hoàn toàn với bản nháp (bỏ qua chính mục đang sửa). Cùng URL nhưng khác thứ tự
    /// hoặc khác phần trăm là cặp khác.
    func duplicate(of draft: PairDraft, excluding id: UUID?) -> WebsitePair? {
        let key = Self.matchKey(urlA: draft.urlA, urlB: draft.urlB, first: draft.first, fraction: draft.firstFraction)
        return items.first { pair in
            pair.id != id
                && Self.matchKey(urlA: pair.urlA, urlB: pair.urlB, first: pair.first, fraction: pair.firstFraction) == key
        }
    }

    private static func matchKey(urlA: URL, urlB: URL, first: SessionID, fraction: Double) -> String {
        let a = URLSafetyPolicy.normalized(urlA)?.absoluteString ?? urlA.absoluteString
        let b = URLSafetyPolicy.normalized(urlB)?.absoluteString ?? urlB.absoluteString
        return "\(a)\n\(b)\n\(first.rawValue)\n\(SplitRatio.percentages(firstFraction: fraction).first)"
    }

    /// Đọc từ đĩa: chỉ giữ mục hợp lệ (URL lưu được, tỉ lệ hợp lệ, ID không trùng). Không bao giờ giữ nửa cặp.
    /// Mục bị bỏ qua được trả lại nguyên vẹn để nơi lưu giữ chúng trong tệp.
    static func loaded(from raw: [WebsitePair]) -> (list: PairList, skipped: [WebsitePair]) {
        var seen = Set<UUID>()
        var valid: [WebsitePair] = []
        var skipped: [WebsitePair] = []
        for pair in raw {
            let draft = PairDraft(name: pair.name, urlA: pair.urlA, urlB: pair.urlB, first: pair.first,
                                  firstFraction: pair.firstFraction)
            guard !seen.contains(pair.id), case .success(let checked) = validate(draft) else {
                skipped.append(pair)
                continue
            }
            seen.insert(pair.id)
            var item = pair
            item.name = checked.name
            item.urlA = checked.urlA
            item.urlB = checked.urlB
            valid.append(item)
        }
        return (PairList(items: valid), skipped)
    }

    // MARK: Thay đổi (bản nháp phải đã qua `validate`)

    mutating func insert(_ draft: PairDraft, id: UUID = UUID(), now: Date = Date()) -> WebsitePair {
        let pair = WebsitePair(id: id, name: draft.name, urlA: draft.urlA, urlB: draft.urlB, first: draft.first,
                               firstFraction: draft.firstFraction, isPinned: false, createdAt: now, modifiedAt: now)
        items.append(pair)
        return pair
    }

    mutating func update(id: UUID, with draft: PairDraft, now: Date = Date()) -> WebsitePair? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        items[index].name = draft.name
        items[index].urlA = draft.urlA
        items[index].urlB = draft.urlB
        items[index].first = draft.first
        items[index].firstFraction = draft.firstFraction
        items[index].modifiedAt = now
        return items[index]
    }

    /// Ghim không phải là sửa nội dung: không đổi thời điểm sửa.
    mutating func setPinned(_ isPinned: Bool, id: UUID) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        items[index].isPinned = isPinned
        return true
    }

    mutating func remove(id: UUID) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        items.remove(at: index)
        return true
    }
}
