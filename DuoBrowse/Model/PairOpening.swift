import Foundation

/// Ảnh chụp tối thiểu của một tab, đủ để lập kế hoạch mở cặp hoặc lấy địa chỉ để lưu cặp.
struct PairTabSnapshot: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case startPage
        case loading
        /// Không đang tải nhưng chưa có trang tải thành công (lỗi tải, POST, mã HTTP lỗi, tiến trình dừng).
        case unconfirmed
        case loaded
    }

    /// Lượt mở của một cặp trong tab này còn hiệu lực (đang tải, đang hiện đúng trang hoặc đã lỗi).
    struct Landing: Equatable, Sendable {
        enum Status: Equatable, Sendable {
            case loading
            case showing
            case failed
        }

        var pairID: UUID
        var requested: URL
        var status: Status
    }

    var tabID: TabID
    var isPrivate: Bool
    var phase: Phase
    /// Địa chỉ (dạng lưu được) của trang đã tải thành công đang hiển thị.
    var confirmedURL: URL?
    var isCleanStart: Bool
    /// Thanh địa chỉ đang có chữ gõ dở: tab không được dùng để tải trang của cặp.
    var hasAddressDraft: Bool = false
    var landing: Landing?
}

/// Ảnh chụp một khung: hồ sơ, trạng thái xóa dữ liệu, tab đang hiển thị và các tab thường.
struct PairPaneSnapshot: Equatable, Sendable {
    var profileID: UUID
    var isClearingData: Bool
    var current: PairTabSnapshot
    var normalTabs: [PairTabSnapshot]
}

/// Việc cần làm ở một khung khi mở cặp.
enum PairOpenStep: Equatable, Sendable {
    /// Tab đang hiển thị đã ở đúng trang (hoặc đang tải đúng trang của cặp): không tải lại.
    case keep(TabID)
    /// Chọn lại tab thường do chính cặp này mở, vẫn ở đúng trang: không tải lại.
    case select(TabID)
    /// Tải trong tab đang hiển thị (tab trống sạch, hoặc tab của cặp vừa tải lỗi và chưa có chữ gõ dở).
    case load(TabID, URL)
    /// Mở tab thường mới; tab đang dùng (kể cả đang gõ dở) được giữ nguyên.
    case newTab(URL)

    var loadsPage: Bool {
        switch self {
        case .keep, .select: false
        case .load, .newTab: true
        }
    }
}

struct PairOpenPlan: Equatable, Sendable {
    let pairID: UUID
    var steps: [SessionID: PairOpenStep]
    var layout: LayoutSettings

    var loadCount: Int { steps.values.filter(\.loadsPage).count }
}

/// Lý do không mở cặp. Khi bị từ chối, không khung nào bị thay đổi.
enum PairOpenRejection: Error, Equatable, Sendable {
    case notFound
    /// UUID hồ sơ của khung không còn khớp bộ hồ sơ của thư viện.
    case profilesChanged
    case invalid(PairProblem)
    case privateTab(SessionID)
    case clearingData(SessionID)

    var message: String {
        switch self {
        case .notFound: "Cặp này không còn trong danh sách."
        case .profilesChanged: "Hồ sơ của hai khung đã thay đổi nên không mở cặp này."
        case .invalid(let problem): problem.message
        case .privateTab(let id): "Khung \(id.label) đang ở tab riêng tư. Cặp website chỉ mở khi cả hai khung ở tab thường."
        case .clearingData(let id): "Khung \(id.label) đang xóa dữ liệu. Thử lại sau khi xóa xong."
        }
    }
}

/// Lập kế hoạch mở cặp cho cả hai khung trước khi chạm vào giao diện.
enum PairOpenPlanner {
    static func plan(
        _ pair: WebsitePair?, expectedProfiles: ProfileIDs, panes: [SessionID: PairPaneSnapshot]
    ) -> Result<PairOpenPlan, PairOpenRejection> {
        guard let pair else { return .failure(.notFound) }
        for id in SessionID.allCases {
            guard let pane = panes[id], pane.profileID == expectedProfiles[id] else { return .failure(.profilesChanged) }
            if pane.isClearingData { return .failure(.clearingData(id)) }
            if pane.current.isPrivate { return .failure(.privateTab(id)) }
        }
        let draft = PairDraft(name: pair.name, urlA: pair.urlA, urlB: pair.urlB, first: pair.first,
                              firstFraction: pair.firstFraction)
        let checked: PairDraft
        switch PairList.validate(draft) {
        case .success(let value): checked = value
        case .failure(let problem): return .failure(.invalid(problem))
        }
        var steps: [SessionID: PairOpenStep] = [:]
        for id in SessionID.allCases {
            if let pane = panes[id] { steps[id] = step(toward: checked.url(for: id), pairID: pair.id, in: pane) }
        }
        return .success(PairOpenPlan(pairID: pair.id, steps: steps, layout: pair.layout))
    }

    static func step(toward target: URL, pairID: UUID, in pane: PairPaneSnapshot) -> PairOpenStep {
        let key = URLSafetyPolicy.normalized(target)
        func showsTarget(_ tab: PairTabSnapshot) -> Bool {
            tab.phase == .loaded && tab.confirmedURL.flatMap(URLSafetyPolicy.normalized) == key
        }
        func landing(_ tab: PairTabSnapshot) -> PairTabSnapshot.Landing.Status? {
            guard let landing = tab.landing, landing.pairID == pairID,
                  URLSafetyPolicy.normalized(landing.requested) == key
            else { return nil }
            return landing.status
        }
        let current = pane.current
        if showsTarget(current) { return .keep(current.tabID) }
        switch landing(current) {
        case .loading, .showing: return .keep(current.tabID)
        case .failed where !current.hasAddressDraft: return .load(current.tabID, target)
        case .failed, nil: break
        }
        // Chỉ chọn lại tab nền do chính cặp này mở và vẫn ở đúng trang; không chọn tab chỉ vì trùng tên miền.
        if let earlier = pane.normalTabs.first(where: { tab in
            tab.tabID != current.tabID && !tab.isPrivate && [.loading, .showing].contains(landing(tab))
        }) {
            return .select(earlier.tabID)
        }
        if current.isCleanStart { return .load(current.tabID, target) }
        return .newTab(target)
    }
}

/// Lấy hai địa chỉ của tab thường đang chọn ở mỗi khung để lưu thành cặp.
enum PairCapture {
    enum Problem: Error, Equatable, Sendable {
        case privateTab
        case clearingData
        case startPage
        case loading
        case unconfirmed
        case notStorable(StorageRejection)

        func message(for id: SessionID) -> String {
            let pane = "Khung \(id.label)"
            return switch self {
            case .privateTab: "\(pane) đang ở tab riêng tư."
            case .clearingData: "\(pane) đang xóa dữ liệu."
            case .startPage: "\(pane) đang ở trang bắt đầu."
            case .loading: "\(pane) đang tải trang."
            case .unconfirmed: "\(pane) chưa có trang tải thành công (lỗi tải, gửi biểu mẫu hoặc trang báo lỗi)."
            case .notStorable(let rejection): "\(pane): \(rejection.message)"
            }
        }
    }

    static func evaluate(_ pane: PairPaneSnapshot) -> Result<URL, Problem> {
        if pane.isClearingData { return .failure(.clearingData) }
        let tab = pane.current
        if tab.isPrivate { return .failure(.privateTab) }
        switch tab.phase {
        case .startPage: return .failure(.startPage)
        case .loading: return .failure(.loading)
        case .unconfirmed: return .failure(.unconfirmed)
        case .loaded: break
        }
        guard let url = tab.confirmedURL else { return .failure(.unconfirmed) }
        if let rejection = URLSafetyPolicy.rejection(for: url) { return .failure(.notStorable(rejection)) }
        guard let normalized = URLSafetyPolicy.normalized(url) else { return .failure(.notStorable(.malformed)) }
        return .success(normalized)
    }

    /// Hai địa chỉ theo A/B, hoặc vấn đề của từng khung chưa đủ điều kiện.
    enum Outcome: Equatable, Sendable {
        case ready([SessionID: URL])
        case blocked([SessionID: Problem])

        /// Lời giải thích theo thứ tự A rồi B; rỗng khi đủ điều kiện.
        var problemMessages: [String] {
            guard case .blocked(let problems) = self else { return [] }
            return SessionID.allCases.compactMap { id in problems[id]?.message(for: id) }
        }
    }

    static func capture(_ panes: [SessionID: PairPaneSnapshot]) -> Outcome {
        var urls: [SessionID: URL] = [:]
        var problems: [SessionID: Problem] = [:]
        for id in SessionID.allCases {
            guard let pane = panes[id] else {
                problems[id] = .unconfirmed
                continue
            }
            switch evaluate(pane) {
            case .success(let url): urls[id] = url
            case .failure(let problem): problems[id] = problem
            }
        }
        return problems.isEmpty ? .ready(urls) : .blocked(problems)
    }
}

/// Gộp các lần chạm mở cặp: chạm lặp cùng một cặp khi lệnh trước còn chờ (ví dụ bảng đang đóng) được gộp;
/// lệnh mới hơn làm lệnh cũ hết hiệu lực, callback của lệnh cũ bị bỏ qua.
struct PairOpenRequests: Sendable {
    struct Ticket: Equatable, Sendable {
        let pairID: UUID
        let generation: Int
    }

    private(set) var pending: Ticket?
    private var generation = 0

    /// `nil` nếu đã có lệnh mở đúng cặp này đang chờ.
    mutating func begin(_ pairID: UUID) -> Ticket? {
        if pending?.pairID == pairID { return nil }
        generation += 1
        let ticket = Ticket(pairID: pairID, generation: generation)
        pending = ticket
        return ticket
    }

    /// `true` nếu lệnh vẫn là lệnh mới nhất; sau đó không còn lệnh chờ.
    mutating func claim(_ ticket: Ticket) -> Bool {
        guard pending == ticket else { return false }
        pending = nil
        return true
    }

    mutating func cancel() {
        pending = nil
        generation += 1
    }
}
