import Foundation

/// Lỗi đọc/ghi tệp thư viện (dấu trang, lịch sử). Thông điệp không chứa URL hay nội dung người dùng.
enum LibraryFileError: Error, Equatable, Sendable {
    /// Tệp có nhưng không giải mã được (hỏng hoặc bị sửa tay).
    case corrupted
    /// Tệp do phiên bản app mới hơn ghi.
    case unsupportedVersion(Int)
    case readFailed(String)
    case outOfSpace
    case writeFailed(String)
    /// Tệp cặp website ghi cho bộ hồ sơ A/B khác: không nối dữ liệu sang hồ sơ hiện tại.
    case profileMismatch

    var userMessage: String {
        switch self {
        case .profileMismatch: "Tệp đã lưu thuộc bộ hồ sơ A/B khác nên không được dùng."
        case .corrupted: "Tệp đã lưu bị hỏng nên không đọc được."
        case .unsupportedVersion: "Tệp đã lưu do phiên bản DuoBrowse mới hơn tạo ra."
        case .readFailed: "Không đọc được dữ liệu đã lưu trên máy."
        case .outOfSpace: "Máy đã hết dung lượng nên chưa lưu được."
        case .writeFailed: "Chưa ghi được dữ liệu vào máy."
        }
    }
}

/// Tình trạng đọc/ghi của một phần thư viện (dấu trang, lịch sử, cặp website).
enum LibraryHealth: Equatable, Sendable {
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

/// Phong bì có phiên bản cho mọi tệp thư viện.
struct VersionedPayload<Payload: Codable & Sendable>: Codable, Sendable {
    var version: Int
    var payload: Payload
}

private struct VersionProbe: Decodable {
    var version: Int
}

/// Đọc/ghi tệp JSON của một hồ sơ trong thư mục riêng, ngoài main thread.
///
/// Ghi nguyên tử (`.atomic`) với bảo vệ tệp; thư mục được loại khỏi sao lưu iCloud. Tệp thiếu nghĩa là
/// chưa có dữ liệu; tệp hỏng hay khác phiên bản được báo lỗi và không bao giờ bị ghi đè âm thầm.
actor LibraryFileStore {
    static let currentVersion = 1

    let directory: URL
    private var isBackupExclusionConfirmed = false

    init(directory: URL) {
        self.directory = directory
    }

    /// Trả về `nil` nếu tệp chưa tồn tại.
    func read<Payload: Codable & Sendable>(_ type: Payload.Type, from name: String) throws(LibraryFileError) -> Payload? {
        let url = directory.appending(path: name)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            return nil
        } catch {
            throw .readFailed((error as NSError).domain)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let probe = try? decoder.decode(VersionProbe.self, from: data) else { throw .corrupted }
        guard probe.version <= Self.currentVersion else { throw .unsupportedVersion(probe.version) }
        guard let envelope = try? decoder.decode(VersionedPayload<Payload>.self, from: data) else { throw .corrupted }
        return envelope.payload
    }

    func write<Payload: Codable & Sendable>(_ payload: Payload, to name: String) throws(LibraryFileError) {
        PerfProbe.count(.fileWrite)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(VersionedPayload(version: Self.currentVersion, payload: payload))
        } catch {
            throw .writeFailed("encode")
        }
        do {
            try prepareDirectory()
            try data.write(to: directory.appending(path: name),
                           options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch let error as CocoaError where error.code == .fileWriteOutOfSpace {
            throw .outOfSpace
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC) {
            throw .outOfSpace
        } catch {
            throw .writeFailed((error as NSError).domain)
        }
    }

    /// Đổi tên tệp hỏng sang một bản giữ lại (không xóa), để người dùng bắt đầu lại mà không mất dữ liệu cũ.
    func setAside(_ name: String) throws(LibraryFileError) {
        let source = directory.appending(path: name)
        guard FileManager.default.fileExists(atPath: source.path()) else { return }
        let stamp = Int(Date().timeIntervalSince1970)
        let target = directory.appending(path: "\(name).hong-\(stamp)")
        do {
            try FileManager.default.moveItem(at: source, to: target)
        } catch {
            throw .writeFailed((error as NSError).domain)
        }
    }

    private func prepareDirectory() throws {
        var isDirectory: ObjCBool = false
        if !(FileManager.default.fileExists(atPath: directory.path(), isDirectory: &isDirectory) && isDirectory.boolValue) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        excludeFromBackupIfNeeded()
    }

    /// Thư mục hồ sơ không vào bản sao lưu. Kiểm tra ở lần ghi đầu của mỗi lần chạy; nếu đặt cờ thất bại,
    /// lần ghi sau thử lại thay vì bỏ qua mãi.
    private func excludeFromBackupIfNeeded() {
        guard !isBackupExclusionConfirmed else { return }
        var folder = directory
        if (try? folder.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup != true {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            guard (try? folder.setResourceValues(values)) != nil else { return }
        }
        isBackupExclusionConfirmed = true
    }
}
