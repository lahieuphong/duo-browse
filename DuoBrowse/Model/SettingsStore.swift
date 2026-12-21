import Foundation

/// Thứ tự và tỉ lệ do người dùng chọn.
struct LayoutSettings: Equatable, Sendable {
    var first: SessionID
    var firstFraction: Double

    static let initial = LayoutSettings(first: .a, firstFraction: SplitRatio.balanced)
}

/// UUID hồ sơ (định danh kho dữ liệu WebKit) của hai phiên.
struct ProfileIDs: Equatable, Sendable {
    let a: UUID
    let b: UUID

    subscript(id: SessionID) -> UUID { id == .a ? a : b }
}

/// Lưu cục bộ đúng ba thứ: UUID hồ sơ của A và B, thứ tự và tỉ lệ người dùng chọn.
///
/// Không lưu URL, lịch sử, dữ liệu biểu mẫu, mật khẩu hay token. Dữ liệu website
/// (cookie, localStorage, cache) do WebKit quản lý trong kho dữ liệu của từng hồ sơ.
struct SettingsStore {
    enum Key {
        static func profile(_ id: SessionID) -> String { "duobrowse.profile.\(id.rawValue)" }
        static let firstSession = "duobrowse.layout.first"
        static let firstFraction = "duobrowse.layout.firstFraction"
    }

    let defaults: UserDefaults

    /// UUID hồ sơ của hai phiên: tạo đúng một lần, dùng lại ở mọi lần mở app, luôn khác nhau.
    func profileIDs() -> ProfileIDs {
        let a = storedProfileID(.a) ?? makeProfileID(for: .a, avoiding: nil)
        var b = storedProfileID(.b) ?? makeProfileID(for: .b, avoiding: a)
        if b == a { b = makeProfileID(for: .b, avoiding: a) }
        return ProfileIDs(a: a, b: b)
    }

    func loadLayout() -> LayoutSettings {
        let first = defaults.string(forKey: Key.firstSession).flatMap(SessionID.init(rawValue:)) ?? .a
        let fraction = defaults.object(forKey: Key.firstFraction) == nil
            ? SplitRatio.balanced
            : SplitRatio.clamped(defaults.double(forKey: Key.firstFraction))
        return LayoutSettings(first: first, firstFraction: fraction)
    }

    func saveLayout(_ layout: LayoutSettings) {
        PerfProbe.count(.layoutSaved)
        defaults.set(layout.first.rawValue, forKey: Key.firstSession)
        defaults.set(SplitRatio.clamped(layout.firstFraction), forKey: Key.firstFraction)
    }

    static func resetLayout(in defaults: UserDefaults) {
        defaults.removeObject(forKey: Key.firstSession)
        defaults.removeObject(forKey: Key.firstFraction)
    }

    private func storedProfileID(_ id: SessionID) -> UUID? {
        defaults.string(forKey: Key.profile(id)).flatMap(UUID.init(uuidString:))
    }

    private func makeProfileID(for id: SessionID, avoiding other: UUID?) -> UUID {
        var candidate = UUID()
        while candidate == other { candidate = UUID() }
        defaults.set(candidate.uuidString, forKey: Key.profile(id))
        return candidate
    }
}
