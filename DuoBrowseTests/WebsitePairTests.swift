import XCTest
@testable import DuoBrowse

/// Mô hình cặp website, kiểm tra trùng, sắp xếp, tìm kiếm, điều kiện lưu cặp hiện tại và kế hoạch mở cặp.
/// Chỉ dùng địa chỉ HTTPS giả (`.test`), không tải trang nào.
final class WebsitePairTests: XCTestCase {
    private func url(_ string: String) -> URL { URL(string: string)! }

    private func draft(
        _ name: String = "Cặp", a: String = "https://a.duobrowse.test/", b: String = "https://b.duobrowse.test/",
        first: SessionID = .a, fraction: Double = 0.5
    ) -> PairDraft {
        PairDraft(name: name, urlA: url(a), urlB: url(b), first: first, firstFraction: fraction)
    }

    private func checked(_ draft: PairDraft) throws -> PairDraft {
        try PairList.validate(draft).get()
    }

    private func pair(
        _ name: String, pinned: Bool = false, modified: TimeInterval, created: TimeInterval = 0,
        id: UUID = UUID(), a: String = "https://a.duobrowse.test/", b: String = "https://b.duobrowse.test/",
        first: SessionID = .a, fraction: Double = 0.5
    ) -> WebsitePair {
        WebsitePair(id: id, name: name, urlA: url(a), urlB: url(b), first: first, firstFraction: fraction,
                    isPinned: pinned, createdAt: Date(timeIntervalSince1970: created),
                    modifiedAt: Date(timeIntervalSince1970: modified))
    }

    // MARK: Kiểm tra bản nháp

    func testValidationNormalizesAddressesAndNamesAnEmptyPairAfterBothHosts() throws {
        let value = try checked(draft("   ", a: "HTTPS://Tin.DuoBrowse.TEST:443", b: "https://ghi.duobrowse.test/x?y=1"))
        XCTAssertEqual(value.urlA.absoluteString, "https://tin.duobrowse.test/")
        XCTAssertEqual(value.urlB.absoluteString, "https://ghi.duobrowse.test/x?y=1")
        XCTAssertEqual(value.name, "tin.duobrowse.test + ghi.duobrowse.test")

        let long = try checked(draft(String(repeating: "x", count: 200)))
        XCTAssertEqual(long.name.count, PairList.nameLimit)
        XCTAssertEqual(try checked(draft("  Đọc   và  ghi ")).name, "Đọc và ghi")
    }

    func testValidationRejectsUnsafeAddressesAndBadRatios() {
        XCTAssertEqual(PairList.validate(draft(a: "http://a.duobrowse.test/")).failure, .invalidURL(.a, .notHTTPS))
        XCTAssertEqual(PairList.validate(draft(b: "duobrowse-test://local/page1")).failure, .invalidURL(.b, .notHTTPS))
        XCTAssertEqual(PairList.validate(draft(b: "https://ten:mat-khau@b.duobrowse.test/")).failure,
                       .invalidURL(.b, .containsCredentials))
        XCTAssertEqual(PairList.validate(draft(a: "https://a.duobrowse.test/cb?access_token=abc")).failure,
                       .invalidURL(.a, .looksSensitive))
        XCTAssertEqual(PairList.validate(draft(fraction: 0.2)).failure, .invalidLayout)
        XCTAssertEqual(PairList.validate(draft(fraction: .nan)).failure, .invalidLayout)
        XCTAssertNotNil(try? PairList.validate(draft(fraction: 0.25)).get())
        XCTAssertNotNil(try? PairList.validate(draft(fraction: 0.75)).get())
    }

    func testTheExactFractionIsKeptAndOnlyRoundedForDisplay() throws {
        var list = PairList()
        let saved = list.insert(try checked(draft(first: .b, fraction: 0.6537)))
        XCTAssertEqual(saved.firstFraction, 0.6537)
        XCTAssertEqual(saved.percent(of: .b), 65)
        XCTAssertEqual(saved.percent(of: .a), 35)
        XCTAssertEqual(saved.placementDescription(), "B ở trên 65%, A ở dưới 35%")
        XCTAssertEqual(saved.placementDescription(axis: .horizontal), "B ở trái 65%, A ở phải 35%")
        XCTAssertEqual(saved.layout, LayoutSettings(first: .b, firstFraction: 0.6537))
    }

    // MARK: Trùng lặp

    func testDuplicatesNeedSameAddressesPerProfileSameOrderAndSameRoundedPercent() throws {
        var list = PairList()
        let base = try checked(draft(first: .b, fraction: 0.65))
        let saved = list.insert(base)

        XCTAssertEqual(list.duplicate(of: try checked(draft("Tên khác", first: .b, fraction: 0.6501)),
                                      excluding: nil)?.id, saved.id, "Cùng phần trăm làm tròn là trùng")
        XCTAssertEqual(list.duplicate(of: try checked(draft(a: "https://A.duobrowse.test", first: .b, fraction: 0.65)),
                                      excluding: nil)?.id, saved.id, "So sánh địa chỉ đã chuẩn hóa")
        XCTAssertNil(list.duplicate(of: try checked(draft(first: .a, fraction: 0.35)), excluding: nil),
                     "Cùng địa chỉ, khác thứ tự là cặp khác")
        XCTAssertNil(list.duplicate(of: try checked(draft(first: .b, fraction: 0.5)), excluding: nil),
                     "Cùng địa chỉ, khác tỉ lệ là cặp khác")
        XCTAssertNil(list.duplicate(of: try checked(draft(a: "https://b.duobrowse.test/", b: "https://a.duobrowse.test/",
                                                          first: .b, fraction: 0.65)), excluding: nil),
                     "Đổi địa chỉ giữa A và B là cặp khác")
        XCTAssertNil(list.duplicate(of: base, excluding: saved.id), "Khi sửa, bỏ qua chính cặp đang sửa")
    }

    func testUpdatingAnExistingPairKeepsItsNameWhenTheNewNameIsBlank() {
        let existing = pair("Theo dõi triển khai", modified: 1)
        let blank = PairDraft(name: "  ", urlA: existing.urlA, urlB: existing.urlB, first: .a, firstFraction: 0.5)
        XCTAssertEqual(blank.updating(existing).name, "Theo dõi triển khai")
        var named = blank
        named.name = "Tên mới"
        XCTAssertEqual(named.updating(existing).name, "Tên mới")
    }

    func testBothProfilesMayUseTheSameAddress() throws {
        let same = try checked(draft(a: "https://cung.duobrowse.test/", b: "https://cung.duobrowse.test/"))
        XCTAssertEqual(same.urlA, same.urlB)
        XCTAssertEqual(same.name, "Cặp")
    }

    // MARK: Sắp xếp, tìm kiếm, thay đổi

    func testSortPutsPinnedFirstThenMostRecentlyModifiedWithAStableTieOrder() {
        let tieA = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
        let tieB = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
        let list = PairList(items: [
            pair("cũ", modified: 10),
            pair("ghim cũ", pinned: true, modified: 5),
            pair("mới", modified: 30),
            pair("hòa B", modified: 20, created: 1, id: tieB),
            pair("ghim mới", pinned: true, modified: 40),
            pair("hòa A", modified: 20, created: 1, id: tieA),
            pair("hòa tạo sau", modified: 20, created: 2),
        ])
        XCTAssertEqual(list.sorted.map(\.name),
                       ["ghim mới", "ghim cũ", "mới", "hòa tạo sau", "hòa A", "hòa B", "cũ"])
        XCTAssertEqual(list.pinned.map(\.name), ["ghim mới", "ghim cũ"])
    }

    func testSearchMatchesVietnameseNamesWithOrWithoutDiacriticsAndBothHosts() {
        let list = PairList(items: [
            pair("Triển khai Đơn hàng", modified: 2, a: "https://quan-tri.duobrowse.test/", b: "https://kho.duobrowse.test/"),
            pair("Tin tức", modified: 1, a: "https://tin.duobrowse.test/", b: "https://bao.duobrowse.test/"),
        ])
        XCTAssertEqual(list.search("trien khai").map(\.name), ["Triển khai Đơn hàng"])
        XCTAssertEqual(list.search("DON HANG").map(\.name), ["Triển khai Đơn hàng"])
        XCTAssertEqual(list.search("đơn").map(\.name), ["Triển khai Đơn hàng"])
        XCTAssertEqual(list.search("kho.duobrowse").map(\.name), ["Triển khai Đơn hàng"], "Tìm theo tên miền B")
        XCTAssertEqual(list.search("TIN.").map(\.name), ["Tin tức"], "Tìm theo tên miền A")
        XCTAssertEqual(list.search("  ").count, 2)
        XCTAssertTrue(list.search("không có").isEmpty)
    }

    func testPinningDoesNotChangeTheModifiedDateButEditingDoes() throws {
        var list = PairList()
        let created = Date(timeIntervalSince1970: 100)
        let saved = list.insert(try checked(draft()), now: created)
        XCTAssertTrue(list.setPinned(true, id: saved.id))
        XCTAssertEqual(list.pair(id: saved.id)?.modifiedAt, created)
        XCTAssertEqual(list.pair(id: saved.id)?.isPinned, true)

        let edited = Date(timeIntervalSince1970: 200)
        let updated = try XCTUnwrap(list.update(id: saved.id, with: try checked(draft("Mới", first: .b)), now: edited))
        XCTAssertEqual(updated.id, saved.id)
        XCTAssertEqual(updated.createdAt, created)
        XCTAssertEqual(updated.modifiedAt, edited)
        XCTAssertTrue(updated.isPinned, "Sửa không bỏ ghim")
        XCTAssertNil(list.update(id: UUID(), with: try checked(draft()), now: edited))
        XCTAssertTrue(list.remove(id: saved.id))
        XCTAssertFalse(list.remove(id: saved.id))
    }

    func testLoadingSkipsInvalidEntriesAndDuplicateIDsWithoutKeepingHalfAPair() {
        let id = UUID()
        let good = pair("Tốt", modified: 1, id: id)
        let sameID = pair("Trùng ID", modified: 2, id: id)
        let badURL = pair("Sai URL", modified: 3, a: "http://a.duobrowse.test/")
        let badRatio = pair("Sai tỉ lệ", modified: 4, fraction: 0.9)
        let loaded = PairList.loaded(from: [good, sameID, badURL, badRatio])
        XCTAssertEqual(loaded.list.items.map(\.name), ["Tốt"])
        XCTAssertEqual(loaded.skipped.map(\.name), ["Trùng ID", "Sai URL", "Sai tỉ lệ"])
    }

    // MARK: Lưu cặp hiện tại

    private func tab(
        _ phase: PairTabSnapshot.Phase, url: String? = nil, isPrivate: Bool = false, cleanStart: Bool = false,
        tabID: TabID = TabID(), landing: PairTabSnapshot.Landing? = nil
    ) -> PairTabSnapshot {
        PairTabSnapshot(tabID: tabID, isPrivate: isPrivate, phase: phase, confirmedURL: url.map(self.url),
                        isCleanStart: cleanStart, landing: landing)
    }

    private func pane(
        _ current: PairTabSnapshot, others: [PairTabSnapshot] = [], profile: UUID = UUID(), clearing: Bool = false
    ) -> PairPaneSnapshot {
        PairPaneSnapshot(profileID: profile, isClearingData: clearing, current: current,
                         normalTabs: (current.isPrivate ? [] : [current]) + others)
    }

    func testCaptureNeedsALoadedStorablePageInBothPanesAndExplainsEachPane() {
        let ready = PairCapture.capture([
            .a: pane(tab(.loaded, url: "https://A.duobrowse.test")),
            .b: pane(tab(.loaded, url: "https://b.duobrowse.test/doc#muc-2")),
        ])
        XCTAssertEqual(ready, .ready([.a: url("https://a.duobrowse.test/"), .b: url("https://b.duobrowse.test/doc#muc-2")]))
        XCTAssertTrue(ready.problemMessages.isEmpty)

        let cases: [(PairPaneSnapshot, PairCapture.Problem)] = [
            (pane(tab(.startPage, cleanStart: true)), .startPage),
            (pane(tab(.loading, url: nil)), .loading),
            (pane(tab(.unconfirmed)), .unconfirmed),
            (pane(tab(.loaded, url: "https://b.duobrowse.test/", isPrivate: true)), .privateTab),
            (pane(tab(.loaded, url: "https://b.duobrowse.test/"), clearing: true), .clearingData),
            (pane(tab(.loaded, url: "duobrowse-test://local/page1")), .notStorable(.notHTTPS)),
            (pane(tab(.loaded, url: "https://b.duobrowse.test/?code=abc&state=x")), .notStorable(.looksSensitive)),
        ]
        for (paneB, problem) in cases {
            let outcome = PairCapture.capture([.a: pane(tab(.loaded, url: "https://a.duobrowse.test/")), .b: paneB])
            XCTAssertEqual(outcome, .blocked([.b: problem]))
            XCTAssertEqual(outcome.problemMessages.count, 1)
            XCTAssertTrue(outcome.problemMessages[0].hasPrefix("Khung B"))
            XCTAssertFalse(outcome.problemMessages[0].contains("duobrowse.test"), "Thông điệp không chứa URL")
        }

        let both = PairCapture.capture([.a: pane(tab(.startPage)), .b: pane(tab(.loading))])
        XCTAssertEqual(both.problemMessages, ["Khung A đang ở trang bắt đầu.", "Khung B đang tải trang."])
    }

    // MARK: Kế hoạch mở cặp

    private let profiles = ProfileIDs(a: UUID(), b: UUID())

    private func plan(
        _ pair: WebsitePair?, a: PairPaneSnapshot, b: PairPaneSnapshot
    ) -> Result<PairOpenPlan, PairOpenRejection> {
        var a = a
        var b = b
        a.profileID = profiles.a
        b.profileID = profiles.b
        return PairOpenPlanner.plan(pair, expectedProfiles: profiles, panes: [.a: a, .b: b])
    }

    func testOpeningKeepsTabsAlreadyShowingTheTargetAndReusesOnlyCleanStartTabs() throws {
        let saved = pair("Cặp", modified: 1, first: .b, fraction: 0.65)
        let showing = tab(.loaded, url: "https://A.duobrowse.test")
        let clean = tab(.startPage, cleanStart: true)
        let result = try plan(saved, a: pane(showing), b: pane(clean)).get()
        XCTAssertEqual(result.steps[.a], .keep(showing.tabID))
        XCTAssertEqual(result.steps[.b], .load(clean.tabID, url("https://b.duobrowse.test/")))
        XCTAssertEqual(result.layout, LayoutSettings(first: .b, firstFraction: 0.65))
        XCTAssertEqual(result.loadCount, 1)
    }

    func testOpeningNeverOverwritesABusyOrDraftedTab() throws {
        let saved = pair("Cặp", modified: 1)
        let otherPage = tab(.loaded, url: "https://khac.duobrowse.test/")
        let drafted = tab(.startPage, cleanStart: false)  // Trang bắt đầu nhưng có bản nháp hoặc có Quay lại.
        let result = try plan(saved, a: pane(otherPage), b: pane(drafted)).get()
        XCTAssertEqual(result.steps[.a], .newTab(url("https://a.duobrowse.test/")))
        XCTAssertEqual(result.steps[.b], .newTab(url("https://b.duobrowse.test/")))
        XCTAssertEqual(result.loadCount, 2)

        for busy in [tab(.loading), tab(.unconfirmed)] {
            XCTAssertEqual(try plan(saved, a: pane(busy), b: pane(otherPage)).get().steps[.a],
                           .newTab(url("https://a.duobrowse.test/")))
        }
    }

    func testOpeningTheSamePairAgainReselectsOrKeepsItsOwnTabsAndRetriesOnlyFailedOnes() throws {
        let saved = pair("Cặp", modified: 1)
        let other = pair("Khác", modified: 1)
        let landingA = PairTabSnapshot.Landing(pairID: saved.id, requested: saved.urlA, status: .loading)
        let loadingA = tab(.loading, landing: landingA)
        var showingA = tab(.loaded, url: "https://a.duobrowse.test/", landing: landingA)
        showingA.landing?.status = .showing

        // Đang tải đúng trang của cặp: giữ, không tải lại.
        XCTAssertEqual(try plan(saved, a: pane(loadingA), b: pane(tab(.startPage, cleanStart: true))).get().steps[.a],
                       .keep(loadingA.tabID))

        // Tab của cặp nằm nền, tab đang chọn là trang khác: chọn lại tab cũ.
        let foreground = tab(.loaded, url: "https://khac.duobrowse.test/")
        XCTAssertEqual(try plan(saved, a: pane(foreground, others: [showingA]), b: pane(foreground)).get().steps[.a],
                       .select(showingA.tabID))

        // Tab nền do cặp khác mở (dù cùng trang) không được chọn lại.
        var foreign = showingA
        foreign.landing?.pairID = other.id
        XCTAssertEqual(try plan(saved, a: pane(foreground, others: [foreign]), b: pane(foreground)).get().steps[.a],
                       .newTab(saved.urlA))

        // Lượt mở trước bị lỗi ở tab đang chọn: chỉ tải lại tab đó.
        var failedA = tab(.unconfirmed, landing: landingA)
        failedA.landing?.status = .failed
        XCTAssertEqual(try plan(saved, a: pane(failedA), b: pane(foreground)).get().steps[.a],
                       .load(failedA.tabID, saved.urlA))

        // Tab lỗi đang có chữ gõ dở trên thanh địa chỉ: không tải đè, mở tab mới.
        failedA.hasAddressDraft = true
        XCTAssertEqual(try plan(saved, a: pane(failedA), b: pane(foreground)).get().steps[.a], .newTab(saved.urlA))
    }

    func testRejectionsHappenBeforeAnyStepIsPlanned() {
        let saved = pair("Cặp", modified: 1)
        let loaded = tab(.loaded, url: "https://a.duobrowse.test/")
        XCTAssertEqual(plan(nil, a: pane(loaded), b: pane(loaded)).failure, .notFound)
        XCTAssertEqual(plan(saved, a: pane(loaded), b: pane(tab(.loaded, isPrivate: true))).failure, .privateTab(.b))
        XCTAssertEqual(plan(saved, a: pane(loaded, clearing: true), b: pane(loaded)).failure, .clearingData(.a))
        XCTAssertEqual(PairOpenPlanner.plan(saved, expectedProfiles: profiles,
                                            panes: [.a: pane(loaded), .b: pane(loaded)]).failure, .profilesChanged)
        XCTAssertEqual(plan(pair("Hỏng", modified: 1, fraction: 0.9), a: pane(loaded), b: pane(loaded)).failure,
                       .invalid(.invalidLayout))
        XCTAssertEqual(plan(pair("Hỏng", modified: 1, b: "http://b.duobrowse.test/"), a: pane(loaded), b: pane(loaded))
                       .failure, .invalid(.invalidURL(.b, .notHTTPS)))
    }

    func testAPrivateBackgroundTabDoesNotBlockOpening() throws {
        let saved = pair("Cặp", modified: 1)
        let current = tab(.startPage, cleanStart: true)
        var snapshot = pane(current)
        snapshot.normalTabs = [current]  // Tab riêng tư nằm nền không có trong danh sách tab thường.
        XCTAssertEqual(try plan(saved, a: snapshot, b: pane(tab(.startPage, cleanStart: true))).get().loadCount, 2)
    }

    // MARK: Gộp lần chạm

    func testRepeatedTapsMergeAndAStaleTicketIsIgnored() throws {
        var requests = PairOpenRequests()
        let first = UUID()
        let second = UUID()
        let ticket = try XCTUnwrap(requests.begin(first))
        XCTAssertNil(requests.begin(first), "Chạm lặp cùng cặp khi lệnh trước còn chờ được gộp")
        let newer = try XCTUnwrap(requests.begin(second))
        XCTAssertFalse(requests.claim(ticket), "Lệnh cũ hết hiệu lực khi đã có lệnh mới")
        XCTAssertTrue(requests.claim(newer))
        XCTAssertFalse(requests.claim(newer), "Mỗi lệnh chỉ chạy một lần")

        let again = try XCTUnwrap(requests.begin(first))
        requests.cancel()
        XCTAssertFalse(requests.claim(again))
        XCTAssertNotNil(requests.begin(first), "Sau khi hủy, chạm lại thì mở được")
    }

    // MARK: Bố cục

    func testApplyingAPairLayoutEndsADragExitsMaximizeAndCountsAsAUserChoice() {
        var state = SplitScreenState(arrangement: SplitArrangement(first: .a, firstFraction: 0.5, maximized: .a))
        state.keyboardDidAppear(focused: .b)
        state.beginDividerDrag()
        state.dragDivider(toFirstFraction: 0.3)
        state.apply(LayoutSettings(first: .b, firstFraction: 0.65))

        XCTAssertFalse(state.isDraggingDivider)
        XCTAssertNil(state.arrangement.maximized)
        XCTAssertEqual(state.persistedLayout, LayoutSettings(first: .b, firstFraction: 0.65))
        XCTAssertEqual(state.keyboard?.userAdjusted, true)
        state.cancelDividerDrag()
        XCTAssertEqual(state.persistedLayout.firstFraction, 0.65, "Hủy kéo sau đó không quay về vị trí cũ")
    }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
