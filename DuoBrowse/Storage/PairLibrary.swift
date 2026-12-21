import Foundation

/// Cặp website của đúng bộ hồ sơ A/B hiện tại: một tệp JSON có phiên bản trong thư mục riêng
/// (`Pairs/<UUID A>-<UUID B>`), không ghi hai bản vào hai hồ sơ.
///
/// Mọi thay đổi đi qua một chuỗi tuần tự và chỉ có hiệu lực trong bộ nhớ sau khi đã ghi xuống máy,
/// nên app không bao giờ báo “đã lưu” khi ghi thất bại và tác vụ cũ không ghi đè thao tác mới.
/// Tệp hỏng, do phiên bản mới hơn ghi hoặc thuộc bộ hồ sơ khác thì không bị ghi đè.
@MainActor
final class PairLibrary {
    static let didChangeNotification = Notification.Name("DuoBrowse.PairLibrary.didChange")
    static let fileName = "pairs.json"

    enum SaveError: Error, Equatable, Sendable {
        /// Danh sách chưa đọc xong hoặc không đọc được: không ghi gì.
        case notReady
        case problem(PairProblem)
        case writeFailed(LibraryFileError)

        var message: String {
            switch self {
            case .notReady: "Danh sách cặp website chưa sẵn sàng hoặc không đọc được nên chưa thể lưu."
            case .problem(let problem): problem.message
            case .writeFailed(let error): "Chưa lưu được: \(error.userMessage) Nội dung vẫn còn, hãy thử lại."
            }
        }
    }

    private enum Change: Sendable {
        case save(PairDraft, editing: UUID?, now: Date)
        case setPinned(Bool, UUID)
        case remove(UUID)
    }

    private struct PairFile: Codable, Sendable {
        var profileA: UUID
        var profileB: UUID
        var pairs: [WebsitePair]
    }

    let profiles: ProfileIDs
    private(set) var pairs = PairList()
    private(set) var health: LibraryHealth = .loading
    /// Số mục không hợp lệ lúc đọc (URL, tỉ lệ, ID trùng): không hiện, không mở, nhưng được giữ nguyên trong tệp.
    var skippedCount: Int { preserved.count }

    private let files: LibraryFileStore
    private var preserved: [WebsitePair] = []
    private var initialLoad: Task<Void, Never>?
    private var chain: Task<Void, Never>?

    init(profiles: ProfileIDs, rootDirectory: URL) {
        self.profiles = profiles
        files = LibraryFileStore(directory: rootDirectory.appending(
            path: "Pairs/\(profiles.a.uuidString)-\(profiles.b.uuidString)", directoryHint: .isDirectory
        ))
    }

    func pair(id: UUID) -> WebsitePair? { pairs.pair(id: id) }

    // MARK: Đọc

    /// Đọc lần đầu; gọi nhiều lần chỉ đọc một lần.
    func load() async {
        if let initialLoad {
            await initialLoad.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await reload()
        }
        initialLoad = task
        await task.value
    }

    /// Đọc lại (sau khi tệp không đọc được). Chờ các lượt ghi đang xếp hàng xong trước.
    func reload() async {
        await chain?.value
        health = .loading
        notify()
        do throws(LibraryFileError) {
            let file = try await files.read(PairFile.self, from: Self.fileName)
            if let file, file.profileA != profiles.a || file.profileB != profiles.b {
                throw .profileMismatch
            }
            let loaded = PairList.loaded(from: file?.pairs ?? [])
            pairs = loaded.list
            // Mục không hợp lệ (kể cả bản trùng ID) được ghi lại nguyên vẹn: lần ghi sau không làm mất dữ liệu.
            preserved = loaded.skipped
            health = .ready
        } catch {
            pairs = PairList()
            preserved = []
            health = .unreadable(error)
        }
        notify()
    }

    /// Đổi tên tệp không đọc được để giữ lại, rồi bắt đầu danh sách trống.
    func startOver() async -> Bool {
        await chain?.value
        do throws(LibraryFileError) {
            try await files.setAside(Self.fileName)
        } catch {
            return false
        }
        pairs = PairList()
        preserved = []
        health = .ready
        notify()
        return true
    }

    // MARK: Thay đổi

    /// Lưu cặp mới hoặc sửa cặp `editing`. Chỉ trả về thành công sau khi đã ghi xuống máy.
    func save(_ draft: PairDraft, editing id: UUID?, now: Date = Date()) async -> Result<WebsitePair, SaveError> {
        switch await perform(.save(draft, editing: id, now: now)) {
        case .success(let pair?): .success(pair)
        case .success(nil): .failure(.problem(.notFound))
        case .failure(let error): .failure(error)
        }
    }

    func setPinned(_ isPinned: Bool, id: UUID) async -> Result<Void, SaveError> {
        await perform(.setPinned(isPinned, id)).map { _ in () }
    }

    /// Chỉ xóa cặp đã lưu: không đóng tab, không xóa lịch sử, cookie hay dấu trang.
    func remove(id: UUID) async -> Result<Void, SaveError> {
        await perform(.remove(id)).map { _ in () }
    }

    /// Chờ mọi thay đổi đã xếp hàng hoàn tất.
    func flush() async {
        await chain?.value
    }

    private func perform(_ change: Change) async -> Result<WebsitePair?, SaveError> {
        let previous = chain
        let task = Task { [weak self] () -> Result<WebsitePair?, SaveError> in
            await previous?.value
            guard let self else { return .failure(.notReady) }
            return await self.apply(change)
        }
        chain = Task { _ = await task.value }
        return await task.value
    }

    private func apply(_ change: Change) async -> Result<WebsitePair?, SaveError> {
        guard health.allowsWriting else { return .failure(.notReady) }
        var next = pairs
        // Mục bị bỏ qua khi đọc được ghi lại nguyên vẹn, trừ bản trùng ID của cặp vừa sửa hoặc xóa: giữ lại thì
        // cặp đã xóa sẽ quay về ở lần mở app sau.
        var keptAside = preserved
        let result: WebsitePair?
        switch change {
        case .save(let draft, let id, let now):
            let checked: PairDraft
            switch PairList.validate(draft) {
            case .success(let value): checked = value
            case .failure(let problem): return .failure(.problem(problem))
            }
            if let existing = next.duplicate(of: checked, excluding: id) {
                return .failure(.problem(.duplicate(existing.id)))
            }
            if let id {
                guard let updated = next.update(id: id, with: checked, now: now) else {
                    return .failure(.problem(.notFound))
                }
                result = updated
                keptAside.removeAll { $0.id == id }
            } else {
                result = next.insert(checked, now: now)
            }
        case .setPinned(let isPinned, let id):
            guard next.setPinned(isPinned, id: id) else { return .failure(.problem(.notFound)) }
            result = next.pair(id: id)
        case .remove(let id):
            guard next.remove(id: id) else { return .failure(.problem(.notFound)) }
            keptAside.removeAll { $0.id == id }
            result = nil
        }
        let file = PairFile(profileA: profiles.a, profileB: profiles.b, pairs: next.items + keptAside)
        if let error = await Self.write(file, in: files) {
            health = .writeFailed(error)
            notify()
            return .failure(.writeFailed(error))
        }
        pairs = next
        preserved = keptAside
        health = .ready
        notify()
        return .success(result)
    }

    private nonisolated static func write(_ file: PairFile, in files: LibraryFileStore) async -> LibraryFileError? {
        do throws(LibraryFileError) {
            try await files.write(file, to: fileName)
            return nil
        } catch {
            return error
        }
    }

    private func notify() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }
}
