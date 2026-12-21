import Foundation

/// Nơi một tab thường gửi lượt điều hướng hoàn tất để (có thể) ghi vào lịch sử.
@MainActor
protocol HistoryRecording: AnyObject {
    /// Thế hệ lịch sử hiện tại; tăng mỗi khi bật, tắt hoặc xóa lịch sử.
    var historyToken: Int { get }
    func record(_ navigation: CompletedNavigation)
}

/// Dấu trang, lịch sử và tùy chọn ghi lịch sử của một hồ sơ (theo UUID), lưu trong Application Support.
///
/// Dữ liệu nằm trong bộ nhớ trên main actor; mỗi thay đổi được ghi tuần tự (chuỗi tác vụ nối tiếp)
/// qua `LibraryFileStore`, ngoài main thread. Tệp hỏng hoặc không đọc được thì phần tương ứng chuyển
/// sang trạng thái lỗi: không ghi đè, chờ người dùng chọn Thử đọc lại hoặc Bắt đầu lại.
@MainActor
final class ProfileLibrary: HistoryRecording {
    static let didChangeNotification = Notification.Name("DuoBrowse.ProfileLibrary.didChange")

    enum Part: String, Sendable {
        case bookmarks
        case history

        var fileName: String { "\(rawValue).json" }
    }

    enum Health: Equatable, Sendable {
        case loading
        case ready
        /// Không đọc được tệp: không ghi gì cho phần này cho tới khi người dùng xử lý.
        case unreadable(LibraryFileError)
        /// Đọc được nhưng lần ghi gần nhất thất bại: dữ liệu vẫn còn trong bộ nhớ.
        case writeFailed(LibraryFileError)

        var allowsWriting: Bool {
            switch self {
            case .ready, .writeFailed: true
            case .loading, .unreadable: false
            }
        }
    }

    private struct HistoryFile: Codable, Sendable {
        var isRecording: Bool
        var entries: [HistoryEntry]
    }

    let profileID: UUID
    private(set) var bookmarks = BookmarkList()
    private(set) var history = HistoryLog()
    private(set) var bookmarksHealth: Health = .loading
    private(set) var historyHealth: Health = .loading
    private(set) var historyToken = 0

    private let files: LibraryFileStore
    private let historyLimit: Int
    private var initialLoad: Task<Void, Never>?
    private var writeChain: Task<Void, Never>?
    private var writeSequence: [Part: Int] = [:]

    init(profileID: UUID, rootDirectory: URL, historyLimit: Int = HistoryLog.defaultLimit) {
        self.profileID = profileID
        self.historyLimit = historyLimit
        files = LibraryFileStore(directory: rootDirectory.appending(path: "Profiles/\(profileID.uuidString)"))
        history = HistoryLog(limit: historyLimit)
    }

    // MARK: Đọc

    /// Đọc lần đầu. Gọi nhiều lần (màn hình chính và nơi khác) chỉ đọc một lần và cùng chờ kết quả,
    /// để một lượt đọc muộn không ghi đè thay đổi đã làm sau lượt đọc trước.
    func load() async {
        if let initialLoad {
            await initialLoad.value
            return
        }
        let task = Task { [weak self] in
            await self?.load(.bookmarks)
            await self?.load(.history)
        }
        initialLoad = task
        await task.value
    }

    /// Đọc lại một phần (sau khi tệp không đọc được).
    func load(_ part: Part) async {
        switch part {
        case .bookmarks:
            bookmarksHealth = .loading
            do {
                let items = try await files.read([Bookmark].self, from: part.fileName) ?? []
                bookmarks = BookmarkList(items: items)
                bookmarksHealth = .ready
            } catch {
                bookmarks = BookmarkList()
                bookmarksHealth = .unreadable(error)
            }
        case .history:
            historyHealth = .loading
            do {
                let file = try await files.read(HistoryFile.self, from: part.fileName)
                history = HistoryLog(isRecording: file?.isRecording ?? false, entries: file?.entries ?? [],
                                     limit: historyLimit)
                historyHealth = .ready
            } catch {
                history = HistoryLog(limit: historyLimit)
                historyHealth = .unreadable(error)
            }
            historyToken += 1
        }
        notify()
    }

    /// Giữ lại tệp không đọc được (đổi tên) rồi bắt đầu với dữ liệu trống cho phần đó.
    func startOver(_ part: Part) async -> Bool {
        do {
            try await files.setAside(part.fileName)
        } catch {
            return false
        }
        switch part {
        case .bookmarks:
            bookmarks = BookmarkList()
            bookmarksHealth = .ready
        case .history:
            history = HistoryLog(limit: historyLimit)
            historyHealth = .ready
            historyToken += 1
        }
        notify()
        return true
    }

    // MARK: Dấu trang

    func saveBookmark(title: String, url: URL, editing id: UUID? = nil) -> Result<Bookmark, StorageRejection>? {
        guard bookmarksHealth.allowsWriting else { return nil }
        let result = bookmarks.save(title: title, url: url, editing: id)
        if case .success = result { persist(.bookmarks) }
        return result
    }

    func removeBookmark(id: UUID) {
        guard bookmarksHealth.allowsWriting else { return }
        bookmarks.remove(id: id)
        persist(.bookmarks)
    }

    // MARK: Lịch sử

    func setHistoryRecording(_ isOn: Bool) {
        guard historyHealth.allowsWriting, history.isRecording != isOn else { return }
        history.isRecording = isOn
        historyToken += 1
        persist(.history)
    }

    func removeHistoryEntry(id: UUID) {
        guard historyHealth.allowsWriting else { return }
        history.remove(id: id)
        persist(.history)
    }

    /// Xóa toàn bộ danh sách lịch sử của hồ sơ (giữ tùy chọn bật/tắt). Trả về `true` nếu đã ghi xuống máy.
    @discardableResult
    func clearHistory() async -> Bool {
        // Chưa đọc xong lần đầu: chờ đọc xong rồi mới xóa, để bản đọc muộn không đè danh sách vừa xóa.
        if case .loading = historyHealth { await load() }
        historyToken += 1
        switch historyHealth {
        case .unreadable:
            // Tệp không đọc được cũng là dữ liệu lịch sử: xóa bằng cách ghi danh sách trống có chủ đích.
            history = HistoryLog(limit: historyLimit)
            historyHealth = .ready
        case .loading:
            // Đang đọc lại theo yêu cầu “Thử đọc lại”: chưa có gì để xóa an toàn.
            return false
        case .ready, .writeFailed:
            history.removeAll()
        }
        persist(.history)
        await flush()
        notify()
        return historyHealth == .ready
    }

    func record(_ navigation: CompletedNavigation) {
        guard navigation.historyToken == historyToken, history.isRecording, historyHealth.allowsWriting,
              let visit = HistoryPolicy.visit(for: navigation, isPrivate: false)
        else { return }
        if history.record(visit) { persist(.history) }
    }

    // MARK: Ghi

    /// Chờ mọi lượt ghi đã xếp hàng hoàn tất (dùng trong test và trước khi báo kết quả xóa).
    func flush() async {
        await writeChain?.value
    }

    /// Thử ghi lại sau khi lần ghi trước thất bại.
    func retryWrites() {
        if case .writeFailed = bookmarksHealth { persist(.bookmarks) }
        if case .writeFailed = historyHealth { persist(.history) }
    }

    private func persist(_ part: Part) {
        let sequence = (writeSequence[part] ?? 0) + 1
        writeSequence[part] = sequence
        let files = files
        let previous = writeChain
        switch part {
        case .bookmarks:
            let items = bookmarks.items
            writeChain = Task { [weak self] in
                await previous?.value
                let outcome = await Self.write(items, to: part.fileName, in: files)
                self?.finishWrite(part, sequence: sequence, error: outcome)
            }
        case .history:
            let file = HistoryFile(isRecording: history.isRecording, entries: history.entries)
            writeChain = Task { [weak self] in
                await previous?.value
                let outcome = await Self.write(file, to: part.fileName, in: files)
                self?.finishWrite(part, sequence: sequence, error: outcome)
            }
        }
        notify()
    }

    /// Ghi một tệp; trả về lỗi nếu có.
    private nonisolated static func write<Payload: Codable & Sendable>(
        _ payload: Payload, to fileName: String, in files: LibraryFileStore
    ) async -> LibraryFileError? {
        do throws(LibraryFileError) {
            try await files.write(payload, to: fileName)
            return nil
        } catch {
            return error
        }
    }

    private func finishWrite(_ part: Part, sequence: Int, error: LibraryFileError?) {
        // Kết quả của lượt ghi cũ không ghi đè trạng thái của lượt ghi mới hơn.
        guard writeSequence[part] == sequence else { return }
        let health: Health = error.map(Health.writeFailed) ?? .ready
        switch part {
        case .bookmarks:
            guard bookmarksHealth.allowsWriting, bookmarksHealth != health else { return }
            bookmarksHealth = health
        case .history:
            guard historyHealth.allowsWriting, historyHealth != health else { return }
            historyHealth = health
        }
        notify()
    }

    private func notify() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }
}
