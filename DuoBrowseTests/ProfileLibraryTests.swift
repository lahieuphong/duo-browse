import XCTest
@testable import DuoBrowse

/// Dấu trang, lịch sử và tệp lưu theo UUID hồ sơ, trong thư mục tạm riêng của từng test.
@MainActor
final class ProfileLibraryTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "DuoBrowseTests-library-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeLibrary(_ profile: UUID = UUID(), limit: Int = HistoryLog.defaultLimit) async -> ProfileLibrary {
        let library = ProfileLibrary(profileID: profile, rootDirectory: root, historyLimit: limit)
        await library.load()
        return library
    }

    private func fileURL(_ profile: UUID, _ part: ProfileLibrary.Part) -> URL {
        root.appending(path: "Profiles/\(profile.uuidString)/\(part.fileName)")
    }

    private func navigation(_ string: String, token: Int, title: String? = "Trang", status: Int? = 200,
                            post: Bool = false) -> CompletedNavigation {
        CompletedNavigation(url: URL(string: string), title: title, statusCode: status, isFormSubmission: post,
                            historyToken: token)
    }

    // MARK: Lịch sử

    func testHistoryIsOffByDefaultAndEnablingDoesNotBackfill() async {
        let library = await makeLibrary()
        XCTAssertEqual(library.historyHealth, .ready)
        XCTAssertFalse(library.history.isRecording)
        let startedBeforeEnabling = library.historyToken
        library.record(navigation("https://duobrowse.test/a", token: startedBeforeEnabling))
        XCTAssertTrue(library.history.entries.isEmpty)

        library.setHistoryRecording(true)
        library.record(navigation("https://duobrowse.test/b", token: startedBeforeEnabling))
        XCTAssertTrue(library.history.entries.isEmpty, "Lượt tải bắt đầu trước khi bật không được ghi bù")

        library.record(navigation("https://duobrowse.test/c", token: library.historyToken))
        XCTAssertEqual(library.history.entries.map(\.url.path), ["/c"])
    }

    func testEnablingHistoryForAOnlyRecordsA() async {
        let libraryA = await makeLibrary()
        let libraryB = await makeLibrary()
        libraryA.setHistoryRecording(true)
        libraryA.record(navigation("https://duobrowse.test/a", token: libraryA.historyToken))
        libraryB.record(navigation("https://duobrowse.test/a", token: libraryB.historyToken))
        XCTAssertEqual(libraryA.history.entries.count, 1)
        XCTAssertEqual(libraryB.history.entries.count, 0)
        XCTAssertFalse(libraryB.history.isRecording)
    }

    func testOnlySuccessfulGETHTTPSPagesAreRecordedAndSensitiveOnesLeaveNoTrace() async throws {
        let library = await makeLibrary()
        library.setHistoryRecording(true)
        let token = library.historyToken
        library.record(navigation("https://duobrowse.test/loi", token: token, status: 500))
        library.record(navigation("https://duobrowse.test/form", token: token, post: true))
        library.record(navigation(TestPages.first.absoluteString, token: token))
        library.record(navigation("https://duobrowse.test/cb?code=BIMAT", token: token, title: "Tieu de BIMAT"))
        library.record(navigation("https://duobrowse.test/ok?id=1", token: token, title: "Được ghi"))
        library.record(navigation("https://duobrowse.test/ok?id=1", token: token, title: "Tải lại"))
        XCTAssertEqual(library.history.entries.map(\.title), ["Tải lại"])
        await library.flush()
        let data = try Data(contentsOf: fileURL(library.profileID, .history))
        XCTAssertNil(String(decoding: data, as: UTF8.self).range(of: "BIMAT"), "URL và tiêu đề đáng ngờ không ra đĩa")
    }

    func testClearAndDisableBlockLateCallbacksAndAreSeparateActions() async {
        let library = await makeLibrary()
        library.setHistoryRecording(true)
        library.record(navigation("https://duobrowse.test/a", token: library.historyToken))
        let loadingToken = library.historyToken

        // Tắt: giữ mục cũ, chặn lượt tải đang dở.
        library.setHistoryRecording(false)
        XCTAssertEqual(library.history.entries.count, 1)
        library.record(navigation("https://duobrowse.test/muon", token: loadingToken))
        XCTAssertEqual(library.history.entries.count, 1)

        // Bật lại rồi xóa trong lúc đang tải: callback muộn không ghi lại.
        library.setHistoryRecording(true)
        let tokenBeforeClear = library.historyToken
        let cleared = await library.clearHistory()
        XCTAssertTrue(cleared)
        XCTAssertTrue(library.history.entries.isEmpty)
        XCTAssertTrue(library.history.isRecording, "Xóa không đổi tùy chọn bật/tắt")
        library.record(navigation("https://duobrowse.test/muon", token: tokenBeforeClear))
        XCTAssertTrue(library.history.entries.isEmpty)
    }

    func testHistoryLimitIsApplied() async {
        let library = await makeLibrary(limit: 3)
        library.setHistoryRecording(true)
        for index in 0..<5 {
            library.record(navigation("https://duobrowse.test/p\(index)", token: library.historyToken))
        }
        XCTAssertEqual(library.history.entries.map(\.url.path), ["/p4", "/p3", "/p2"])
    }

    // MARK: Dấu trang

    func testTwoProfilesKeepTheSamePageWithDifferentTitles() async throws {
        let libraryA = await makeLibrary()
        let libraryB = await makeLibrary()
        let page = try XCTUnwrap(URL(string: "https://duobrowse.test/bai?id=1"))
        XCTAssertNotNil(try libraryA.saveBookmark(title: "Tên ở A", url: page)?.get())
        XCTAssertNotNil(try libraryB.saveBookmark(title: "Tên ở B", url: page)?.get())
        await libraryA.flush()
        await libraryB.flush()

        let reopenedA = await makeLibrary(libraryA.profileID)
        let reopenedB = await makeLibrary(libraryB.profileID)
        XCTAssertEqual(reopenedA.bookmarks.items.map(\.title), ["Tên ở A"])
        XCTAssertEqual(reopenedB.bookmarks.items.map(\.title), ["Tên ở B"])
    }

    func testBookmarksHistoryAndSettingSurviveARestart() async throws {
        let library = await makeLibrary()
        let page = try XCTUnwrap(URL(string: "https://duobrowse.test/bai?id=1"))
        _ = library.saveBookmark(title: "Một", url: page)
        _ = library.saveBookmark(title: "Hai", url: try XCTUnwrap(URL(string: "https://duobrowse.test/bai?id=2")))
        library.setHistoryRecording(true)
        library.record(navigation("https://duobrowse.test/xem", token: library.historyToken))
        let removed = try XCTUnwrap(library.bookmarks.bookmark(for: page))
        library.removeBookmark(id: removed.id)
        await library.flush()

        let reopened = await makeLibrary(library.profileID)
        XCTAssertEqual(reopened.bookmarks.items.map(\.title), ["Hai"])
        XCTAssertTrue(reopened.history.isRecording)
        XCTAssertEqual(reopened.history.entries.map(\.url.path), ["/xem"])
    }

    // MARK: Tệp

    func testMissingFilesStartEmptyAndWritesAreVersionedAndExcludedFromBackup() async throws {
        let library = await makeLibrary()
        XCTAssertEqual(library.bookmarksHealth, .ready)
        XCTAssertTrue(library.bookmarks.items.isEmpty)
        _ = library.saveBookmark(title: "Một", url: try XCTUnwrap(URL(string: "https://duobrowse.test/a")))
        await library.flush()

        let file = fileURL(library.profileID, .bookmarks)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(json["version"] as? Int, LibraryFileStore.currentVersion)
        let directory = file.deletingLastPathComponent()
        XCTAssertEqual(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testACorruptFileIsNeverOverwrittenSilently() async throws {
        let profile = UUID()
        let file = fileURL(profile, .bookmarks)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let garbage = Data("{không phải json".utf8)
        try garbage.write(to: file)

        let library = await makeLibrary(profile)
        XCTAssertEqual(library.bookmarksHealth, .unreadable(.corrupted))
        XCTAssertNil(library.saveBookmark(title: "x", url: try XCTUnwrap(URL(string: "https://duobrowse.test/a"))))
        library.removeBookmark(id: UUID())
        await library.flush()
        XCTAssertEqual(try Data(contentsOf: file), garbage, "Tệp hỏng phải còn nguyên")

        // Bắt đầu lại: tệp cũ được đổi tên và giữ lại, danh sách mới dùng được.
        let startedOver = await library.startOver(.bookmarks)
        XCTAssertTrue(startedOver)
        XCTAssertEqual(library.bookmarksHealth, .ready)
        let kept = try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path())
            .filter { $0.hasPrefix("bookmarks.json.hong-") }
        XCTAssertEqual(kept.count, 1)
        XCTAssertNotNil(library.saveBookmark(title: "x", url: try XCTUnwrap(URL(string: "https://duobrowse.test/a"))))
    }

    func testAFileFromANewerVersionIsReportedAndKept() async throws {
        let profile = UUID()
        let file = fileURL(profile, .history)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let newer = Data(#"{"version":99,"payload":{"isRecording":true,"entries":[]}}"#.utf8)
        try newer.write(to: file)
        let library = await makeLibrary(profile)
        XCTAssertEqual(library.historyHealth, .unreadable(.unsupportedVersion(99)))
        library.setHistoryRecording(true)
        await library.flush()
        XCTAssertEqual(try Data(contentsOf: file), newer)
    }

    func testAWriteFailureIsReportedKeepsDataInMemoryAndCanBeRetried() async throws {
        let profile = UUID()
        // Thư mục hồ sơ chỉ đọc: đọc được (chưa có tệp) nhưng mọi lần ghi thất bại.
        let directory = root.appending(path: "Profiles/\(profile.uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path())
        addTeardownBlock {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path())
        }

        let library = await makeLibrary(profile)
        XCTAssertEqual(library.bookmarksHealth, .ready)
        _ = library.saveBookmark(title: "Một", url: try XCTUnwrap(URL(string: "https://duobrowse.test/a")))
        await library.flush()
        guard case .writeFailed = library.bookmarksHealth else {
            return XCTFail("Phải báo lỗi ghi, đang là \(library.bookmarksHealth)")
        }
        XCTAssertEqual(library.bookmarks.items.count, 1, "Dữ liệu vẫn còn trong bộ nhớ")

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path())
        library.retryWrites()
        await library.flush()
        XCTAssertEqual(library.bookmarksHealth, .ready)
        let reopened = await makeLibrary(profile)
        XCTAssertEqual(reopened.bookmarks.items.map(\.title), ["Một"])
    }

    func testClearingBeforeTheFirstReadWaitsForItAndClearsTheSavedList() async throws {
        let library = await makeLibrary()
        library.setHistoryRecording(true)
        library.record(navigation("https://duobrowse.test/cu", token: library.historyToken))
        await library.flush()
        XCTAssertEqual(library.history.entries.count, 1)

        let fresh = ProfileLibrary(profileID: library.profileID, rootDirectory: root)
        let cleared = await fresh.clearHistory()
        XCTAssertTrue(cleared, "Xóa dữ liệu khung lúc thư viện còn đang đọc vẫn xóa được lịch sử")
        XCTAssertTrue(fresh.history.entries.isEmpty)
        XCTAssertTrue(fresh.history.isRecording, "Xóa không đổi tùy chọn bật/tắt")
        let reopened = await makeLibrary(library.profileID)
        XCTAssertTrue(reopened.history.entries.isEmpty)
    }

    func testClearingHistoryKeepsBookmarks() async throws {
        let library = await makeLibrary()
        _ = library.saveBookmark(title: "Giữ", url: try XCTUnwrap(URL(string: "https://duobrowse.test/a")))
        library.setHistoryRecording(true)
        library.record(navigation("https://duobrowse.test/b", token: library.historyToken))
        _ = await library.clearHistory()
        let reopened = await makeLibrary(library.profileID)
        XCTAssertEqual(reopened.bookmarks.items.map(\.title), ["Giữ"])
        XCTAssertTrue(reopened.history.entries.isEmpty)
    }
}
