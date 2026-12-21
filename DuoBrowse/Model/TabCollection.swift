import Foundation

/// Định danh duy nhất của một tab. Không phụ thuộc vị trí trong danh sách hay vị trí của khung.
struct TabID: Hashable, Sendable, CustomStringConvertible {
    let rawValue: UUID

    init() { rawValue = UUID() }

    var description: String { rawValue.uuidString }
}

/// Nhóm tab trong một khung.
enum TabGroup: String, CaseIterable, Sendable {
    case normal
    case `private`

    var title: String { self == .normal ? "Thường" : "Riêng tư" }
}

/// Danh sách tab của một khung và quy tắc chọn tab. Chỉ giữ định danh, không giữ web view.
///
/// - Nhóm Thường luôn có ít nhất một tab. Đóng tab thường cuối cùng thay nó bằng một tab trống mới.
/// - Nhóm Riêng tư chỉ tồn tại khi có tab; đóng tab riêng tư cuối cùng kết thúc phiên riêng tư
///   và trả về tab thường đang chọn trước đó.
/// - Mỗi nhóm nhớ tab chọn gần nhất; chuyển nhóm khôi phục lựa chọn đó.
struct TabCollection: Equatable, Sendable {
    enum CloseOutcome: Equatable, Sendable {
        /// Tab không thuộc khung này (đã đóng trước đó): không thay đổi gì.
        case notFound
        case closed
        /// Đã đóng tab thường cuối cùng; `replacement` là tab trống mới được chọn thay.
        case replacedLastNormal(replacement: TabID)
        /// Đã đóng tab riêng tư cuối cùng: phiên riêng tư của khung kết thúc.
        case endedPrivateSession
    }

    private(set) var normalTabs: [TabID]
    private(set) var privateTabs: [TabID] = []
    /// Nhóm đang hiển thị trong khung.
    private(set) var group: TabGroup = .normal
    private var selectedNormal: TabID
    private var selectedPrivate: TabID?

    init(firstTab: TabID) {
        normalTabs = [firstTab]
        selectedNormal = firstTab
    }

    /// Tab đang hiển thị trong khung.
    var selected: TabID {
        group == .private ? (selectedPrivate ?? selectedNormal) : selectedNormal
    }

    var hasPrivateSession: Bool { !privateTabs.isEmpty }

    func tabs(in group: TabGroup) -> [TabID] {
        group == .normal ? normalTabs : privateTabs
    }

    func selection(in group: TabGroup) -> TabID? {
        group == .normal ? selectedNormal : selectedPrivate
    }

    func group(of tab: TabID) -> TabGroup? {
        if normalTabs.contains(tab) { return .normal }
        if privateTabs.contains(tab) { return .private }
        return nil
    }

    #if DEBUG
    var allTabs: [TabID] { normalTabs + privateTabs }
    #endif

    /// Thêm tab vào cuối nhóm, chọn nó và hiển thị nhóm đó.
    mutating func add(_ tab: TabID, to group: TabGroup) {
        guard self.group(of: tab) == nil else { return }
        switch group {
        case .normal:
            normalTabs.append(tab)
            selectedNormal = tab
        case .private:
            privateTabs.append(tab)
            selectedPrivate = tab
        }
        self.group = group
    }

    /// Chọn một tab (đổi sang nhóm của nó nếu cần).
    mutating func select(_ tab: TabID) {
        switch group(of: tab) {
        case .normal:
            selectedNormal = tab
            group = .normal
        case .private:
            selectedPrivate = tab
            group = .private
        case nil:
            break
        }
    }

    /// Hiển thị một nhóm với lựa chọn gần nhất của nó. Trả về `false` nếu nhóm riêng tư đang trống
    /// (giao diện khi đó mời tạo tab riêng tư đầu tiên).
    @discardableResult
    mutating func show(_ target: TabGroup) -> Bool {
        if target == .private, privateTabs.isEmpty { return false }
        group = target
        return true
    }

    /// Đóng một tab. Đóng tab nền không đổi lựa chọn; đóng tab đang chọn của nhóm thì chọn tab kế bên,
    /// nếu không có thì tab trước.
    mutating func close(_ tab: TabID, makeReplacement: () -> TabID) -> CloseOutcome {
        switch group(of: tab) {
        case .normal:
            let index = normalTabs.firstIndex(of: tab)!
            normalTabs.remove(at: index)
            if normalTabs.isEmpty {
                let replacement = makeReplacement()
                normalTabs = [replacement]
                selectedNormal = replacement
                return .replacedLastNormal(replacement: replacement)
            }
            if selectedNormal == tab {
                selectedNormal = normalTabs[min(index, normalTabs.count - 1)]
            }
            return .closed
        case .private:
            let index = privateTabs.firstIndex(of: tab)!
            privateTabs.remove(at: index)
            if privateTabs.isEmpty {
                endPrivateSession()
                return .endedPrivateSession
            }
            if selectedPrivate == tab {
                selectedPrivate = privateTabs[min(index, privateTabs.count - 1)]
            }
            return .closed
        case nil:
            return .notFound
        }
    }

    /// Đóng mọi tab của đúng một nhóm. Trả về các tab đã đóng (không gồm tab thay thế).
    mutating func closeAll(in target: TabGroup, makeReplacement: () -> TabID) -> [TabID] {
        switch target {
        case .normal:
            let closed = normalTabs
            let replacement = makeReplacement()
            normalTabs = [replacement]
            selectedNormal = replacement
            return closed
        case .private:
            let closed = privateTabs
            endPrivateSession()
            return closed
        }
    }

    private mutating func endPrivateSession() {
        privateTabs = []
        selectedPrivate = nil
        if group == .private { group = .normal }
    }
}
