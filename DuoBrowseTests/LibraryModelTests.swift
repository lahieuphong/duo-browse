import XCTest
@testable import DuoBrowse

/// Chính sách URL dùng chung, dấu trang và lịch sử (thuần, không chạm đĩa). Chỉ dùng địa chỉ giả.
final class URLSafetyPolicyTests: XCTestCase {
    private func url(_ string: String) throws -> URL { try XCTUnwrap(URL(string: string)) }

    func testOrdinaryHTTPSPagesWithPathQueryAndFragmentAreStorable() throws {
        for string in [
            "https://example.com",
            "https://example.com/docs/page?id=42&lang=vi#muc-3",
            "https://duobrowse.test/bai?id=1",
            "https://example.com/search?q=" + String(repeating: "a", count: 80),
        ] {
            XCTAssertNil(URLSafetyPolicy.rejection(for: try url(string)), string)
        }
    }

    func testNonHTTPSAndInternalPagesAreRejected() throws {
        XCTAssertEqual(URLSafetyPolicy.rejection(for: try url("http://example.com")), .notHTTPS)
        XCTAssertEqual(URLSafetyPolicy.rejection(for: TestPages.first), .notHTTPS, "Trang thử nghiệm")
        XCTAssertEqual(URLSafetyPolicy.rejection(for: try url("about:blank")), .notHTTPS, "Trang bắt đầu/trống")
        XCTAssertEqual(URLSafetyPolicy.rejection(for: try url("data:text/html,x")), .notHTTPS)
        XCTAssertEqual(URLSafetyPolicy.rejection(for: try url("file:///tmp/x.html")), .notHTTPS)
        XCTAssertEqual(URLSafetyPolicy.rejection(for: try url("https://user:pass@example.com/")), .containsCredentials)
    }

    func testSecretsInTheQueryAreRejected() throws {
        for string in [
            "https://example.com/cb?code=abc123&state=xyz",
            "https://example.com/?access_token=abc",
            "https://example.com/?ID-Token=abc",
            "https://bucket.example.com/f.pdf?X-Amz-Signature=abc&X-Amz-Credential=def",
            "https://example.com/?session_id=1",
            "https://example.com/join?invite=AbC",
            "https://example.com/?ref=" + String(repeating: "a1B2", count: 16),
            // Tên ghép: phần nhạy cảm nằm giữa hoặc cuối tên.
            "https://example.com/app?api_token=abc123",
            "https://example.com/?PHPSESSID=0123abcd",
            "https://example.com/?JSESSIONID=0123ABCD",
            "https://example.com/?auth_key=k1",
            "https://example.com/?access_key_id=AKIA1",
            "https://example.com/?client_secret_v2=s",
        ] {
            XCTAssertEqual(URLSafetyPolicy.rejection(for: try url(string)), .looksSensitive, string)
        }
        // Tên thường gặp không chứa phần nhạy cảm vẫn lưu được.
        XCTAssertNil(URLSafetyPolicy.rejection(for: try url("https://example.com/list?page=2&sort=new&q=monkey")))
    }

    func testSecretsInTheFragmentAreRejected() throws {
        XCTAssertEqual(URLSafetyPolicy.rejection(for: try url("https://example.com/#access_token=abc&token_type=bearer")),
                       .looksSensitive)
        let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.c2lnbmF0dXJlLXZhbHVl"
        XCTAssertEqual(URLSafetyPolicy.rejection(for: try url("https://example.com/app#\(jwt)")), .looksSensitive)
    }

    func testSensitivePathsAreRejected() throws {
        let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.c2lnbmF0dXJlLXZhbHVl"
        for string in [
            "https://example.com/reset-password/abc",
            "https://example.com/account/password/reset",
            "https://example.com/auth/callback",
            "https://example.com/oauth2/authorize",
            "https://example.com/magic-link/xyz",
            "https://example.com/u/\(jwt)",
            "https://example.com/cart;jsessionid=0123ABCD/items",
            "https://example.com/shop/cart;jsessionid=0123ABCD",
        ] {
            XCTAssertEqual(URLSafetyPolicy.rejection(for: try url(string)), .looksSensitive, string)
        }
        // Từ gần giống nhưng không phải đường dẫn nhạy cảm.
        XCTAssertNil(URLSafetyPolicy.rejection(for: try url("https://example.com/blog/callbacks-in-swift")))
    }

    func testNormalizationOnlyTouchesSchemeHostAndDefaultPort() throws {
        XCTAssertEqual(URLSafetyPolicy.normalized(try url("HTTPS://Example.COM:443")), try url("https://example.com/"))
        XCTAssertEqual(URLSafetyPolicy.normalized(try url("https://Example.com/Docs/Page?Q=A#Muc")),
                       try url("https://example.com/Docs/Page?Q=A#Muc"), "Giữ nguyên path, query, fragment")
        XCTAssertEqual(URLSafetyPolicy.normalized(try url("https://example.com:8443/a")), try url("https://example.com:8443/a"))
        XCTAssertNotEqual(URLSafetyPolicy.normalized(try url("https://example.com/a?id=1")),
                          URLSafetyPolicy.normalized(try url("https://example.com/a?id=2")))
    }

    func testTypedAddressesNeverBecomeASearch() {
        XCTAssertEqual(URLSafetyPolicy.parseUserURL("example.com/a"), .success(URL(string: "https://example.com/a")!))
        XCTAssertEqual(URLSafetyPolicy.parseUserURL("mèo con dễ thương"), .failure(.malformed))
        XCTAssertEqual(URLSafetyPolicy.parseUserURL("   "), .failure(.malformed))
        XCTAssertEqual(URLSafetyPolicy.parseUserURL("http://example.com"), .failure(.notHTTPS))
        XCTAssertEqual(URLSafetyPolicy.parseUserURL("javascript:alert(1)"), .failure(.notHTTPS))
        XCTAssertEqual(URLSafetyPolicy.parseUserURL("https://example.com/?token=1"), .failure(.looksSensitive))
    }

    func testTitlesAreTrimmedAndCapped() {
        XCTAssertEqual(URLSafetyPolicy.cleanedTitle("  Trang \n  thử   "), "Trang thử")
        XCTAssertNil(URLSafetyPolicy.cleanedTitle("   "))
        XCTAssertEqual(URLSafetyPolicy.cleanedTitle(String(repeating: "x", count: 500))?.count, 200)
    }
}

final class BookmarkListTests: XCTestCase {
    private let page = URL(string: "https://duobrowse.test/bai?id=1")!

    func testSavingTheSameURLEditsTheExistingBookmark() throws {
        var list = BookmarkList()
        let first = try list.save(title: "Bài một", url: page).get()
        let again = try list.save(title: "Bài một (sửa)", url: URL(string: "HTTPS://DuoBrowse.TEST:443/bai?id=1")!).get()
        XCTAssertEqual(again.id, first.id)
        XCTAssertEqual(list.items.count, 1)
        XCTAssertEqual(list.items.first?.title, "Bài một (sửa)")
        XCTAssertEqual(list.bookmark(for: URL(string: "https://duobrowse.test/bai?id=1"))?.id, first.id)
    }

    func testURLsThatDifferOnlyByQueryAreSeparateBookmarks() throws {
        var list = BookmarkList()
        _ = try list.save(title: "Một", url: page).get()
        _ = try list.save(title: "Hai", url: URL(string: "https://duobrowse.test/bai?id=2")!).get()
        XCTAssertEqual(list.items.map(\.title), ["Hai", "Một"], "Mới sửa gần nhất ở đầu")
    }

    func testEditingOntoAnotherBookmarksURLMergesThem() throws {
        var list = BookmarkList()
        let one = try list.save(title: "Một", url: page).get()
        let two = try list.save(title: "Hai", url: URL(string: "https://duobrowse.test/bai?id=2")!).get()
        let merged = try list.save(title: "Gộp", url: page, editing: two.id).get()
        XCTAssertEqual(merged.id, two.id)
        XCTAssertEqual(list.items.count, 1)
        XCTAssertNil(list.bookmark(id: one.id))
        XCTAssertEqual(list.items.first?.url, page)
    }

    func testInvalidOrSensitiveURLsAreNotSavedAndEmptyTitlesUseTheHost() throws {
        var list = BookmarkList()
        XCTAssertEqual(list.save(title: "x", url: URL(string: "http://example.com")!), .failure(.notHTTPS))
        XCTAssertEqual(list.save(title: "x", url: URL(string: "https://example.com/?code=1")!), .failure(.looksSensitive))
        XCTAssertEqual(list.save(title: "x", url: TestPages.first), .failure(.notHTTPS))
        XCTAssertTrue(list.items.isEmpty)
        XCTAssertEqual(try list.save(title: "  ", url: page).get().title, "duobrowse.test")
    }

    func testSearchMatchesTitleOrHostIgnoringCaseAndDiacritics() throws {
        var list = BookmarkList()
        _ = try list.save(title: "Bản đồ Hà Nội", url: URL(string: "https://maps.example.com/hn")!).get()
        _ = try list.save(title: "Tin tức", url: URL(string: "https://news.example.org/")!).get()
        XCTAssertEqual(list.search("ha noi").map(\.title), ["Bản đồ Hà Nội"])
        XCTAssertEqual(list.search("NEWS.example").map(\.title), ["Tin tức"])
        XCTAssertEqual(list.search("").count, 2)
        XCTAssertTrue(list.search("không có").isEmpty)
    }

    func testDataReadFromDiskIsRevalidatedAndDeduplicated() {
        let now = Date()
        let items = [
            Bookmark(id: UUID(), title: "Tốt", url: page, created: now, modified: now),
            Bookmark(id: UUID(), title: "Trùng", url: URL(string: "https://DUOBROWSE.test/bai?id=1")!,
                     created: now, modified: now.addingTimeInterval(-1)),
            Bookmark(id: UUID(), title: "HTTP", url: URL(string: "http://example.com")!, created: now, modified: now),
            Bookmark(id: UUID(), title: "Token", url: URL(string: "https://example.com/?token=1")!,
                     created: now, modified: now),
        ]
        XCTAssertEqual(BookmarkList(items: items).items.map(\.title), ["Tốt"])
    }

    func testRemove() throws {
        var list = BookmarkList()
        let item = try list.save(title: "Một", url: page).get()
        list.remove(id: item.id)
        XCTAssertTrue(list.items.isEmpty)
    }
}

final class HistoryModelTests: XCTestCase {
    private let page = URL(string: "https://duobrowse.test/bai?id=1")!

    private func visit(_ string: String, title: String? = "Trang", at date: Date = Date()) -> PageVisit {
        PageVisit(url: URL(string: string)!, title: title, date: date)
    }

    func testRecordingIsOffByDefault() {
        var log = HistoryLog()
        XCTAssertFalse(log.isRecording)
        XCTAssertFalse(log.record(visit("https://duobrowse.test/a")))
        XCTAssertTrue(log.entries.isEmpty)
    }

    func testConsecutiveReloadsOfTheSamePageAreMerged() {
        var log = HistoryLog(isRecording: true)
        let start = Date()
        log.record(visit("https://duobrowse.test/a", title: "A", at: start))
        log.record(visit("https://DUOBROWSE.test/a", title: "A mới", at: start.addingTimeInterval(5)))
        XCTAssertEqual(log.entries.count, 1)
        XCTAssertEqual(log.entries.first?.title, "A mới")
        XCTAssertEqual(log.entries.first?.visited, start.addingTimeInterval(5))

        log.record(visit("https://duobrowse.test/b", at: start.addingTimeInterval(6)))
        log.record(visit("https://duobrowse.test/a", at: start.addingTimeInterval(7)))
        XCTAssertEqual(log.entries.map(\.url.path), ["/a", "/b", "/a"], "Chỉ gộp các lượt liên tiếp")
    }

    func testKeepsAtMostTheLimitNewestFirst() {
        var log = HistoryLog(isRecording: true)
        let start = Date()
        for index in 0..<510 {
            log.record(visit("https://duobrowse.test/p\(index)", at: start.addingTimeInterval(Double(index))))
        }
        XCTAssertEqual(log.entries.count, 500)
        XCTAssertEqual(log.entries.first?.url.path, "/p509")
        XCTAssertEqual(log.entries.last?.url.path, "/p10")
    }

    func testSectionsUseTodayYesterdayAndDatesInTheLocalCalendar() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 9)))
        func entry(daysAgo: Int, hour: Int) throws -> HistoryEntry {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: -daysAgo, to: now))
            let date = try XCTUnwrap(calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day))
            return HistoryEntry(id: UUID(), url: page, title: nil, visited: date)
        }
        // 00:30 hôm nay vẫn là Hôm nay theo giờ địa phương.
        let entries = [try entry(daysAgo: 0, hour: 0), try entry(daysAgo: 1, hour: 23), try entry(daysAgo: 3, hour: 8),
                       try entry(daysAgo: 0, hour: 8)]
        let sections = HistoryLog.sections(for: entries, now: now, calendar: calendar)
        XCTAssertEqual(sections.map(\.title).prefix(2), ["Hôm nay", "Hôm qua"])
        XCTAssertEqual(sections.count, 3)
        XCTAssertEqual(sections[0].entries.count, 2)
        XCTAssertTrue(sections[2].title.contains("2026"), sections[2].title)
    }

    func testPolicyRejectsPrivateFormErrorsAndSensitivePagesWithoutKeepingTheTitle() {
        func navigation(_ string: String, status: Int? = 200, post: Bool = false) -> CompletedNavigation {
            CompletedNavigation(url: URL(string: string), title: "Tiêu đề bí mật", statusCode: status,
                                isFormSubmission: post, historyToken: 0)
        }
        XCTAssertNotNil(HistoryPolicy.visit(for: navigation("https://duobrowse.test/a"), isPrivate: false))
        XCTAssertNotNil(HistoryPolicy.visit(for: navigation("https://duobrowse.test/a", status: nil), isPrivate: false))
        XCTAssertNil(HistoryPolicy.visit(for: navigation("https://duobrowse.test/a"), isPrivate: true))
        XCTAssertNil(HistoryPolicy.visit(for: navigation("https://duobrowse.test/a", post: true), isPrivate: false))
        XCTAssertNil(HistoryPolicy.visit(for: navigation("https://duobrowse.test/a", status: 404), isPrivate: false))
        XCTAssertNil(HistoryPolicy.visit(for: navigation("https://duobrowse.test/a", status: 500), isPrivate: false))
        XCTAssertNil(HistoryPolicy.visit(for: navigation(TestPages.first.absoluteString), isPrivate: false))
        XCTAssertNil(HistoryPolicy.visit(for: navigation("https://duobrowse.test/cb?code=1"), isPrivate: false))
        XCTAssertNil(HistoryPolicy.visit(for: navigation("https://duobrowse.test/#id_token=1"), isPrivate: false))
        XCTAssertNil(HistoryPolicy.visit(for: navigation("https://duobrowse.test/reset-password/1"), isPrivate: false))
    }
}

/// Chuỗi sự kiện điều hướng tổng hợp (giống thứ tự WebKit gọi), không cần mạng.
final class NavigationTrackerTests: XCTestCase {
    private let target = URL(string: "https://duobrowse.test/dich")!

    func testASuccessfulLoadCompletesOnceWithItsStatusAndToken() {
        var tracker = NavigationTracker<Int>()
        tracker.decided(isFormSubmission: false, historyToken: 3)
        tracker.started(1)
        tracker.received(statusCode: 200)
        let completed = tracker.finished(1, url: target, title: "Đích")
        XCTAssertEqual(completed, CompletedNavigation(url: target, title: "Đích", statusCode: 200,
                                                      isFormSubmission: false, historyToken: 3))
        XCTAssertNil(tracker.finished(1, url: target, title: "Đích"), "Không hoàn tất hai lần")
    }

    func testAServerRedirectCompletesOnceWithTheFinalURL() {
        var tracker = NavigationTracker<Int>()
        tracker.decided(isFormSubmission: false, historyToken: 1)
        tracker.started(7)
        tracker.received(statusCode: 302)
        tracker.decided(isFormSubmission: false, historyToken: 1)
        tracker.redirected(7)
        tracker.received(statusCode: 200)
        let completed = tracker.finished(7, url: target, title: nil)
        XCTAssertEqual(completed?.url, target)
        XCTAssertEqual(completed?.statusCode, 200)
        XCTAssertNil(tracker.finished(7, url: target, title: nil))
    }

    func testStoppedOrFailedLoadsNeverComplete() {
        var tracker = NavigationTracker<Int>()
        tracker.decided(isFormSubmission: false, historyToken: 1)
        tracker.started(1)
        tracker.failed(1)
        XCTAssertNil(tracker.finished(1, url: target, title: nil), "Dừng hoặc lỗi mạng")

        tracker.decided(isFormSubmission: false, historyToken: 1)
        tracker.started(2)
        tracker.reset()
        XCTAssertNil(tracker.finished(2, url: target, title: nil), "Đóng tab")
    }

    func testFormSubmissionsAndHTTPErrorsAreCarriedToThePolicy() {
        var tracker = NavigationTracker<Int>()
        tracker.decided(isFormSubmission: true, historyToken: 1)
        tracker.started(1)
        tracker.received(statusCode: 200)
        let post = tracker.finished(1, url: target, title: nil)
        XCTAssertEqual(post?.isFormSubmission, true)
        XCTAssertNil(HistoryPolicy.visit(for: post!, isPrivate: false))

        tracker.decided(isFormSubmission: false, historyToken: 1)
        tracker.started(2)
        tracker.received(statusCode: 503)
        let failed = tracker.finished(2, url: target, title: nil)
        XCTAssertNil(HistoryPolicy.visit(for: failed!, isPrivate: false))
    }

    func testAFinishForANavigationThatNeverStartedIsIgnored() {
        var tracker = NavigationTracker<Int>()
        // Khung con hay cửa sổ bật lên bị chặn không bao giờ đi qua `started` của khung chính.
        XCTAssertNil(tracker.finished(9, url: target, title: nil))
        tracker.started(4)
        XCTAssertEqual(tracker.finished(4, url: target, title: nil)?.historyToken, -1,
                       "Thiếu quyết định chính sách: thế hệ -1 không bao giờ khớp")
    }
}
