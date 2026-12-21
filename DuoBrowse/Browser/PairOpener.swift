import Foundation

/// Địa chỉ đã lưu ⇄ địa chỉ thật được tải. Bản phát hành luôn giữ nguyên địa chỉ.
///
/// Chỉ khi chạy UI test ở bản Debug: địa chỉ HTTPS giả `https://duobrowse.test/thu/<trang>`, sau khi đã qua
/// chính sách URL thật, được tải bằng trang thử cục bộ tương ứng; trang thử đang hiển thị được quy về địa chỉ
/// HTTPS giả đó khi lưu cặp. Không bao giờ lưu `duobrowse-test:` và không nới `URLSafetyPolicy`.
struct PairAddressMapping: Sendable {
    static let identity = PairAddressMapping()

    var mapsTestPages = false

    func loadURL(for stored: URL) -> URL {
        #if DEBUG
        if mapsTestPages, let page = TestPages.page(forPairAddress: stored) { return page }
        #endif
        return stored
    }

    func storedURL(forDisplayed url: URL) -> URL {
        #if DEBUG
        if mapsTestPages, let address = TestPages.pairAddress(forPage: url) { return address }
        #endif
        return url
    }
}

/// Một khung nhìn từ phía việc mở cặp. `PaneTabs` là bản thật; unit test dùng bản thay thế để đếm
/// đúng URL, hồ sơ và số lần mở.
@MainActor
protocol PairPaneControlling: AnyObject {
    func pairSnapshot(mapping: PairAddressMapping) -> PairPaneSnapshot
    /// Thực hiện đúng một bước, không chờ trang tải.
    func performPairStep(_ step: PairOpenStep, pairID: UUID, mapping: PairAddressMapping)
}

@MainActor
enum PairOpener {
    /// Lập kế hoạch cho cả hai khung, rồi thực hiện hai bước liền nhau trên main actor: không có khoảng chờ
    /// bất đồng bộ giữa lần kiểm tra cuối và lúc đổi hai khung. Bị từ chối thì không khung nào thay đổi.
    /// Bố cục của cặp do nơi gọi áp dụng sau khi nhận kế hoạch.
    static func open(
        _ pairID: UUID, library: PairLibrary, panes: [SessionID: any PairPaneControlling],
        mapping: PairAddressMapping
    ) -> Result<PairOpenPlan, PairOpenRejection> {
        let result = PairOpenPlanner.plan(
            library.pair(id: pairID), expectedProfiles: library.profiles, panes: snapshots(panes, mapping: mapping)
        )
        guard case .success(let plan) = result else { return result }
        for id in SessionID.allCases {
            guard let step = plan.steps[id] else { continue }
            panes[id]?.performPairStep(step, pairID: pairID, mapping: mapping)
        }
        return result
    }

    static func snapshots(
        _ panes: [SessionID: any PairPaneControlling], mapping: PairAddressMapping
    ) -> [SessionID: PairPaneSnapshot] {
        var snapshots: [SessionID: PairPaneSnapshot] = [:]
        for id in SessionID.allCases {
            snapshots[id] = panes[id]?.pairSnapshot(mapping: mapping)
        }
        return snapshots
    }
}

extension PaneTabs: PairPaneControlling {
    func pairSnapshot(mapping: PairAddressMapping) -> PairPaneSnapshot {
        PairPaneSnapshot(
            profileID: profileID, isClearingData: isClearingData,
            current: Self.pairSnapshot(of: current, mapping: mapping),
            normalTabs: sessions(in: .normal).map { Self.pairSnapshot(of: $0, mapping: mapping) }
        )
    }

    func performPairStep(_ step: PairOpenStep, pairID: UUID, mapping: PairAddressMapping) {
        guard !isClearingData else { return }
        switch step {
        case .keep:
            break
        case .select(let tabID):
            select(tabID)
        case .load(let tabID, let url):
            session(for: tabID)?.open(mapping.loadURL(for: url), forPair: pairID, requested: url)
        case .newTab(let url):
            newTab(in: .normal).open(mapping.loadURL(for: url), forPair: pairID, requested: url)
        }
    }

    private static func pairSnapshot(of session: BrowserSession, mapping: PairAddressMapping) -> PairTabSnapshot {
        let state = session.state
        let confirmed = session.confirmedURL
        let phase: PairTabSnapshot.Phase = if state.isLoading {
            .loading
        } else if state.showsStartPage {
            .startPage
        } else if confirmed == nil {
            .unconfirmed
        } else {
            .loaded
        }
        let landing = session.pairLanding.flatMap { landing -> PairTabSnapshot.Landing? in
            let status: PairTabSnapshot.Landing.Status
            switch landing.status {
            case .loading: status = .loading
            case .failed: status = .failed
            case .landed(let url):
                // Đã rời trang của cặp (kể cả đổi địa chỉ trong cùng tài liệu): tab không còn thuộc cặp.
                guard confirmed == url else { return nil }
                status = .showing
            }
            return PairTabSnapshot.Landing(pairID: landing.pairID, requested: landing.requested, status: status)
        }
        return PairTabSnapshot(
            tabID: session.tabID, isPrivate: session.isPrivate, phase: phase,
            confirmedURL: confirmed.map(mapping.storedURL(forDisplayed:)),
            isCleanStart: session.isCleanStart, hasAddressDraft: !(session.addressDraft ?? "").isEmpty,
            landing: landing
        )
    }
}
