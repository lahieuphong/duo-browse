import os
import UIKit
import WebKit

@MainActor
protocol PaneTabsDelegate: AnyObject {
    /// Tab hiển thị trong khung đã đổi (chọn tab, mở tab mới, đóng tab, xóa dữ liệu xong).
    func paneTabsDidChangeCurrentTab(_ tabs: PaneTabs)
    /// Trạng thái của tab đang hiển thị đổi. Tab nền không bao giờ gọi tới đây.
    func paneTabs(_ tabs: PaneTabs, currentTabDidChangeState session: BrowserSession)
    /// Bắt đầu xóa dữ liệu: khung khóa lệnh và gỡ web view cũ.
    func paneTabsDidBeginClearingData(_ tabs: PaneTabs)
    func paneTabs(_ tabs: PaneTabs, present viewController: UIViewController, from session: BrowserSession) -> Bool
    func paneTabs(_ tabs: PaneTabs, openExternally url: URL, from session: BrowserSession)
    /// Xóa lại lịch sử của khung sau lần xóa dữ liệu chưa trọn.
    func paneTabsRequestsHistoryRetry(_ tabs: PaneTabs)
}

/// Các tab của một khung (A hoặc B): nhóm Thường dùng kho bền vững theo UUID hồ sơ, nhóm Riêng tư
/// dùng một kho tạm `nonPersistent()` riêng của khung, tạo khi mở tab riêng tư đầu tiên và bị thả
/// khi đóng tab riêng tư cuối cùng.
///
/// Mọi callback của tab đi qua đây: chỉ tab đang hiển thị được vẽ giao diện, trình bày hộp thoại
/// hay mở app ngoài; tab nền chỉ cập nhật trạng thái của chính nó.
@MainActor
final class PaneTabs {
    static let didChangeNotification = Notification.Name("DuoBrowse.PaneTabs.didChange")

    /// Tóm tắt hiển thị trong danh sách tab: không có ảnh chụp nội dung trang.
    struct Summary: Equatable {
        var title: String
        var detail: String
    }

    struct ClearResult: Equatable {
        /// Danh sách lịch sử đã được ghi trống xuống máy. Kho website luôn được xóa (bỏ kho hoặc xóa dữ liệu trong kho).
        var historyCleared: Bool
    }

    let pane: SessionID
    let profileID: UUID
    let library: ProfileLibrary
    weak var delegate: (any PaneTabsDelegate)?

    private(set) var collection: TabCollection
    private(set) var isClearingData = false
    private var sessions: [TabID: BrowserSession] = [:]
    private var summaries: [TabID: Summary] = [:]
    private var privateDataStore: WKWebsiteDataStore?
    private let classifier: AddressClassifier
    private let factory: WebViewFactory

    private static let logger = Logger(subsystem: "io.github.lahieuphong.DuoBrowse", category: "tabs")

    init(pane: SessionID, profileID: UUID, library: ProfileLibrary, classifier: AddressClassifier, factory: WebViewFactory) {
        self.pane = pane
        self.profileID = profileID
        self.library = library
        self.classifier = classifier
        self.factory = factory
        let first = TabID()
        collection = TabCollection(firstTab: first)
        sessions[first] = makeSession(tabID: first, isPrivate: false)
    }

    // MARK: Truy vấn

    /// Tab đang hiển thị trong khung.
    var current: BrowserSession { sessions[collection.selected]! }

    var currentGroup: TabGroup { collection.group }

    var hasPrivateSession: Bool { collection.hasPrivateSession }

    func sessions(in group: TabGroup) -> [BrowserSession] {
        collection.tabs(in: group).compactMap { sessions[$0] }
    }

    func session(for id: TabID) -> BrowserSession? { sessions[id] }

    func count(in group: TabGroup) -> Int { collection.tabs(in: group).count }

    func summary(for session: BrowserSession) -> Summary {
        summaries[session.tabID] ?? Self.summary(of: session)
    }

    #if DEBUG
    /// Kho tạm của nhóm riêng tư (chỉ để kiểm thử việc tách kho).
    var privateDataStoreIfOpen: WKWebsiteDataStore? { privateDataStore }
    #endif

    // MARK: Lệnh

    /// Mở tab mới ở trang bắt đầu (không kết nối mạng) và hiển thị nó.
    @discardableResult
    func newTab(in group: TabGroup) -> BrowserSession {
        assert(!isClearingData, "Nơi gọi phải kiểm tra isClearingData trước khi mở tab")
        let id = TabID()
        let session = makeSession(tabID: id, isPrivate: group == .private)
        sessions[id] = session
        collection.add(id, to: group)
        currentTabChanged()
        return session
    }

    func select(_ id: TabID) {
        guard !isClearingData, sessions[id] != nil, id != collection.selected || collection.group(of: id) != collection.group else { return }
        collection.select(id)
        currentTabChanged()
    }

    /// Hiển thị nhóm với lựa chọn gần nhất. Trả về `false` nếu nhóm riêng tư đang trống.
    @discardableResult
    func show(_ group: TabGroup) -> Bool {
        guard !isClearingData else { return false }
        let before = collection.selected
        guard collection.show(group) else { return false }
        if collection.selected != before { currentTabChanged() }
        return true
    }

    func close(_ id: TabID) {
        guard !isClearingData, let session = sessions[id] else { return }
        let wasCurrent = collection.selected
        let outcome = collection.close(id) { [unowned self] in
            let replacement = TabID()
            sessions[replacement] = makeSession(tabID: replacement, isPrivate: false)
            return replacement
        }
        guard outcome != .notFound else { return }
        sessions[id] = nil
        summaries[id] = nil
        if outcome == .endedPrivateSession { endPrivateSession() }
        if collection.selected != wasCurrent {
            currentTabChanged()
        } else {
            postChange()
        }
        session.close()
    }

    /// Đóng mọi tab của đúng một nhóm đã được xác nhận.
    func closeAll(in group: TabGroup) {
        guard !isClearingData else { return }
        let closedIDs = collection.closeAll(in: group) { [unowned self] in
            let replacement = TabID()
            sessions[replacement] = makeSession(tabID: replacement, isPrivate: false)
            return replacement
        }
        let closed = closedIDs.compactMap { sessions.removeValue(forKey: $0) }
        closedIDs.forEach { summaries[$0] = nil }
        if group == .private { endPrivateSession() }
        currentTabChanged()
        closed.forEach { $0.close() }
    }

    /// Xóa dữ liệu của khung: đóng mọi tab thường và riêng tư (kể cả tab đang tải), chặn lượt ghi lịch sử
    /// cũ, xóa danh sách lịch sử, xóa kho website theo UUID đúng một lần rồi mở một tab thường trống.
    /// Dấu trang được giữ.
    func clearAllData() async -> ClearResult? {
        guard !isClearingData else { return nil }
        isClearingData = true
        delegate?.paneTabsDidBeginClearingData(self)

        // Ngắt mọi tab trước: không còn trang nào chạy để tạo lại cookie trong lúc xóa.
        let closing = Array(sessions.values)
        closing.forEach { $0.close() }
        endPrivateSession()

        let historyCleared = await library.clearHistory()
        let outcome = await WebsiteDataCleaner.clear(profileID: profileID)
        Self.logger.info("Khung \(self.pane.rawValue, privacy: .public): đã xóa dữ liệu (\(String(describing: outcome), privacy: .public), lịch sử: \(historyCleared, privacy: .public))")

        let fresh = TabID()
        sessions = [fresh: makeSession(tabID: fresh, isPrivate: false)]
        summaries = [:]
        collection = TabCollection(firstTab: fresh)
        isClearingData = false
        currentTabChanged()
        return ClearResult(historyCleared: historyCleared)
    }

    /// Cảnh báo bộ nhớ: bỏ phần phụ có thể tính lại (tóm tắt của danh sách tab). Không đóng tab nào.
    func releaseAuxiliaryResources() {
        summaries = [:]
    }

    // MARK: Chi tiết

    private func makeSession(tabID: TabID, isPrivate: Bool) -> BrowserSession {
        let store: WKWebsiteDataStore
        if isPrivate {
            // Mọi tab riêng tư của khung dùng chung một kho tạm trong phiên riêng tư đó.
            let privateStore = privateDataStore ?? WKWebsiteDataStore.nonPersistent()
            privateDataStore = privateStore
            store = privateStore
        } else {
            store = WKWebsiteDataStore(forIdentifier: profileID)
        }
        let session = BrowserSession(
            id: pane, tabID: tabID, isPrivate: isPrivate, classifier: classifier, factory: factory,
            dataStore: store, historyRecorder: isPrivate ? nil : library
        )
        session.delegate = self
        return session
    }

    /// Thả kho tạm của khung: không xóa gì trên đĩa (kho tạm không ghi đĩa), chỉ bỏ tham chiếu
    /// để phiên riêng tư sau dùng kho mới, không còn cookie cũ.
    private func endPrivateSession() {
        privateDataStore = nil
    }

    private func currentTabChanged() {
        delegate?.paneTabsDidChangeCurrentTab(self)
        postChange()
    }

    private func postChange() {
        PerfProbe.count(.tabsChangePosted)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    private static func summary(of session: BrowserSession) -> Summary {
        let state = session.state
        guard !state.showsStartPage, let address = state.displayAddress else {
            return Summary(title: "Trang bắt đầu", detail: session.isPrivate ? "Tab riêng tư trống" : "Chưa mở trang nào")
        }
        let title = state.title.flatMap { URLSafetyPolicy.cleanedTitle($0) } ?? address
        return Summary(title: String(title.prefix(80)), detail: address)
    }
}

// MARK: - BrowserSessionDelegate

extension PaneTabs: BrowserSessionDelegate {
    func browserSessionDidChangeState(_ session: BrowserSession) {
        guard sessions[session.tabID] === session else { return }
        PerfProbe.count(.tabSummary)
        let summary = Self.summary(of: session)
        if summaries[session.tabID] != summary {
            summaries[session.tabID] = summary
            postChange()
        }
        guard session === current, !isClearingData else { return }
        delegate?.paneTabs(self, currentTabDidChangeState: session)
    }

    func browserSession(_ session: BrowserSession, present viewController: UIViewController) -> Bool {
        // Tab nền hay tab đã đóng không được bật hộp thoại lên giao diện của tab khác.
        guard sessions[session.tabID] === session, session === current, !isClearingData else { return false }
        return delegate?.paneTabs(self, present: viewController, from: session) ?? false
    }

    func browserSession(_ session: BrowserSession, openExternally url: URL) {
        guard sessions[session.tabID] === session, session === current, !isClearingData else { return }
        delegate?.paneTabs(self, openExternally: url, from: session)
    }

    func browserSessionRequestsHistoryRetry(_ session: BrowserSession) {
        guard sessions[session.tabID] === session, session === current, !isClearingData else { return }
        delegate?.paneTabsRequestsHistoryRetry(self)
    }
}
