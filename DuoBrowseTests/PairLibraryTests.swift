import XCTest
@testable import DuoBrowse

/// Tệp cặp website dùng chung cho đúng bộ hồ sơ A/B, trong thư mục tạm riêng của từng test.
@MainActor
final class PairLibraryTests: XCTestCase {
    private var root: URL!
    private let profiles = ProfileIDs(a: UUID(), b: UUID())

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "DuoBrowseTests-pairs-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private var directory: URL {
        root.appending(path: "Pairs/\(profiles.a.uuidString)-\(profiles.b.uuidString)", directoryHint: .isDirectory)
    }

    private var file: URL { directory.appending(path: PairLibrary.fileName) }

    private func makeLibrary(_ profiles: ProfileIDs? = nil) async -> PairLibrary {
        let library = PairLibrary(profiles: profiles ?? self.profiles, rootDirectory: root)
        await library.load()
        return library
    }

    private func draft(_ name: String, a: String = "https://a.duobrowse.test/", b: String = "https://b.duobrowse.test/",
                       first: SessionID = .a, fraction: Double = 0.5) -> PairDraft {
        PairDraft(name: name, urlA: URL(string: a)!, urlB: URL(string: b)!, first: first, firstFraction: fraction)
    }

    private func writeRaw(_ json: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: file)
    }

    private func pairJSON(id: UUID = UUID(), name: String, a: String = "https://a.duobrowse.test/",
                          fraction: Double = 0.5) -> String {
        #"{"id":"\#(id.uuidString)","name":"\#(name)","urlA":"\#(a)","urlB":"https://b.duobrowse.test/","first":"A","firstFraction":\#(fraction),"isPinned":false,"createdAt":"2026-01-01T00:00:00Z","modifiedAt":"2026-01-01T00:00:00Z"}"#
    }

    private func fileJSON(_ pairs: [String], profiles: ProfileIDs? = nil, version: Int = 1) -> String {
        let profiles = profiles ?? self.profiles
        return #"{"version":\#(version),"payload":{"profileA":"\#(profiles.a.uuidString)","profileB":"\#(profiles.b.uuidString)","pairs":[\#(pairs.joined(separator: ","))]}}"#
    }

    // MARK: Đọc và ghi

    func testAMissingFileStartsEmptyAndSavesAreVersionedSharedAndExcludedFromBackup() async throws {
        let library = await makeLibrary()
        XCTAssertEqual(library.health, .ready)
        XCTAssertTrue(library.pairs.items.isEmpty)

        let saved = try await library.save(draft("Đọc và ghi", first: .b, fraction: 0.6537), editing: nil).get()
        XCTAssertEqual(saved.firstFraction, 0.6537)

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(json["version"] as? Int, LibraryFileStore.currentVersion)
        let payload = try XCTUnwrap(json["payload"] as? [String: Any])
        XCTAssertEqual(payload["profileA"] as? String, profiles.a.uuidString)
        XCTAssertEqual(payload["profileB"] as? String, profiles.b.uuidString)
        XCTAssertEqual(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)

        // Một tệp duy nhất cho bộ A/B, không ghi vào thư mục thư viện của từng hồ sơ.
        let profileFolders = root.appending(path: "Profiles")
        XCTAssertFalse(FileManager.default.fileExists(atPath: profileFolders.path()))

        let reopened = await makeLibrary()
        XCTAssertEqual(reopened.pairs.items.map(\.name), ["Đọc và ghi"])
        XCTAssertEqual(reopened.pairs.items.first?.firstFraction, 0.6537)
        XCTAssertEqual(reopened.pairs.items.first?.id, saved.id)
    }

    func testDuplicatesAreRefusedButEditingIgnoresItsOwnID() async throws {
        let library = await makeLibrary()
        let first = try await library.save(draft("Một", first: .b, fraction: 0.65), editing: nil).get()
        let again = await library.save(draft("Hai", first: .b, fraction: 0.65), editing: nil)
        XCTAssertEqual(again.failure, .problem(.duplicate(first.id)))
        XCTAssertEqual(library.pairs.items.count, 1)

        let renamed = try await library.save(draft("Một (đổi tên)", first: .b, fraction: 0.65), editing: first.id).get()
        XCTAssertEqual(renamed.id, first.id)
        XCTAssertEqual(library.pairs.items.map(\.name), ["Một (đổi tên)"])

        _ = try await library.save(draft("Khác tỉ lệ", first: .b, fraction: 0.5), editing: nil).get()
        XCTAssertEqual(library.pairs.items.count, 2, "Cùng địa chỉ, khác bố cục là cặp khác")
        let missing = await library.save(draft("Không còn", fraction: 0.3), editing: UUID())
        XCTAssertEqual(missing.failure, .problem(.notFound))
    }

    func testPinningAndDeletingOnlyTouchTheChosenPair() async throws {
        let library = await makeLibrary()
        let keep = try await library.save(draft("Giữ", a: "https://giu.duobrowse.test/"), editing: nil).get()
        let drop = try await library.save(draft("Xóa", a: "https://xoa.duobrowse.test/"), editing: nil).get()
        let outcome1 = await library.setPinned(true, id: keep.id)
        XCTAssertNoThrow(try outcome1.get())
        let outcome2 = await library.remove(id: drop.id)
        XCTAssertNoThrow(try outcome2.get())
        let outcome3 = await library.remove(id: drop.id)
        XCTAssertEqual(outcome3.failure, .problem(.notFound))

        let reopened = await makeLibrary()
        XCTAssertEqual(reopened.pairs.items.map(\.name), ["Giữ"])
        XCTAssertEqual(reopened.pairs.items.first?.isPinned, true)
    }

    func testRapidChangesAreAppliedInOrderAndTheLastOneWins() async throws {
        let library = await makeLibrary()
        let saved = try await library.save(draft("Cặp"), editing: nil).get()
        // Ba thao tác gửi liên tiếp, không chờ nhau: chuỗi ghi tuần tự giữ đúng thứ tự gửi.
        let pin = Task { await library.setPinned(true, id: saved.id) }
        let unpin = Task { await library.setPinned(false, id: saved.id) }
        let rename = Task { await library.save(draft("Đổi tên"), editing: saved.id) }
        _ = await (pin.value, unpin.value, rename.value)
        await library.flush()
        let reopened = await makeLibrary()
        XCTAssertEqual(reopened.pairs.items.map(\.name), ["Đổi tên"])
        XCTAssertEqual(reopened.pairs.items.first?.isPinned, false)
    }

    // MARK: Tệp lỗi

    func testACorruptFileIsReportedNeverOverwrittenAndCanBeSetAside() async throws {
        try writeRaw("{không phải json")
        let garbage = try Data(contentsOf: file)
        let library = await makeLibrary()
        XCTAssertEqual(library.health, .unreadable(.corrupted))
        let refused6 = await library.save(draft("x"), editing: nil)
        XCTAssertEqual(refused6.failure, .notReady)
        XCTAssertEqual(try Data(contentsOf: file), garbage, "Tệp hỏng phải còn nguyên")

        let startedOver = await library.startOver()
        XCTAssertTrue(startedOver)
        XCTAssertEqual(library.health, .ready)
        let kept = try FileManager.default.contentsOfDirectory(atPath: directory.path())
            .filter { $0.hasPrefix("pairs.json.hong-") }
        XCTAssertEqual(kept.count, 1)
        let outcome4 = await library.save(draft("x"), editing: nil)
        XCTAssertNoThrow(try outcome4.get())
    }

    func testAFileFromANewerVersionOrAnotherProfileSetIsKeptUntouched() async throws {
        try writeRaw(fileJSON([pairJSON(name: "Mới hơn")], version: 99))
        let newer = try Data(contentsOf: file)
        let library = await makeLibrary()
        XCTAssertEqual(library.health, .unreadable(.unsupportedVersion(99)))
        let refused7 = await library.save(draft("x"), editing: nil)
        XCTAssertEqual(refused7.failure, .notReady)
        XCTAssertEqual(try Data(contentsOf: file), newer)

        try writeRaw(fileJSON([pairJSON(name: "Bộ khác")], profiles: ProfileIDs(a: UUID(), b: UUID())))
        let foreign = try Data(contentsOf: file)
        await library.reload()
        XCTAssertEqual(library.health, .unreadable(.profileMismatch))
        XCTAssertTrue(library.pairs.items.isEmpty)
        let refused8 = await library.save(draft("x"), editing: nil)
        XCTAssertEqual(refused8.failure, .notReady)
        XCTAssertEqual(try Data(contentsOf: file), foreign)
    }

    func testInvalidEntriesAreHiddenButPreservedWhenTheFileIsRewritten() async throws {
        let id = UUID()
        try writeRaw(fileJSON([
            pairJSON(id: id, name: "Tốt"),
            pairJSON(id: id, name: "Trùng ID", a: "https://trung.duobrowse.test/"),
            pairJSON(name: "Không HTTPS", a: "http://a.duobrowse.test/"),
            pairJSON(name: "Tỉ lệ sai", fraction: 0.95),
        ]))
        let library = await makeLibrary()
        XCTAssertEqual(library.health, .ready)
        XCTAssertEqual(library.pairs.items.map(\.name), ["Tốt"])
        XCTAssertEqual(library.skippedCount, 3)

        _ = try await library.save(draft("Thêm", a: "https://them.duobrowse.test/"), editing: nil).get()
        let payload = try XCTUnwrap(
            (JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])?["payload"] as? [String: Any]
        )
        let names = try XCTUnwrap(payload["pairs"] as? [[String: Any]]).compactMap { $0["name"] as? String }
        XCTAssertEqual(Set(names), ["Tốt", "Thêm", "Trùng ID", "Không HTTPS", "Tỉ lệ sai"])

        // Xóa cặp: bản trùng ID giữ riêng cũng bị bỏ, nên cặp đã xóa không quay về khi mở lại app.
        _ = try await library.remove(id: id).get()
        let reopened = await makeLibrary()
        XCTAssertEqual(Set(reopened.pairs.items.map(\.name)), ["Thêm"])
        XCTAssertFalse(reopened.pairs.items.contains { $0.id == id })
        XCTAssertEqual(reopened.skippedCount, 2, "Mục không hợp lệ khác vẫn được giữ")
    }

    func testAWriteFailureIsReportedKeepsTheOldListAndCanBeRetried() async throws {
        let library = await makeLibrary()
        let first = try await library.save(draft("Một"), editing: nil).get()

        // Thư mục chỉ đọc: mọi lần ghi thất bại.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path())
        addTeardownBlock { [directory] in
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path())
        }
        let failed = await library.save(draft("Hai", a: "https://hai.duobrowse.test/"), editing: nil)
        guard case .failure(.writeFailed) = failed else { return XCTFail("Phải báo lỗi ghi, đang là \(failed)") }
        guard case .writeFailed = library.health else { return XCTFail("Trạng thái phải là lỗi ghi") }
        XCTAssertEqual(library.pairs.items.map(\.id), [first.id], "Không báo đã lưu khi ghi thất bại")
        XCTAssertTrue(library.health.allowsWriting, "Vẫn cho thử lại")

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path())
        let outcome5 = await library.save(draft("Hai", a: "https://hai.duobrowse.test/"), editing: nil)
        XCTAssertNoThrow(try outcome5.get())
        XCTAssertEqual(library.health, .ready)
        let reopened = await makeLibrary()
        XCTAssertEqual(Set(reopened.pairs.items.map(\.name)), ["Một", "Hai"])
    }

    func testPairsNeverTouchBookmarksHistoryOrSettings() async throws {
        let bookmarks = ProfileLibrary(profileID: profiles.a, rootDirectory: root)
        await bookmarks.load()
        _ = bookmarks.saveBookmark(title: "Dấu trang", url: URL(string: "https://dau-trang.duobrowse.test/")!)
        await bookmarks.flush()
        let bookmarkFile = root.appending(path: "Profiles/\(profiles.a.uuidString)/\(ProfileLibrary.Part.bookmarks.fileName)")
        let before = try Data(contentsOf: bookmarkFile)

        let library = await makeLibrary()
        let saved = try await library.save(draft("Cặp"), editing: nil).get()
        _ = await library.remove(id: saved.id)
        XCTAssertEqual(try Data(contentsOf: bookmarkFile), before)
    }

    func testLoadIsIdempotent() async throws {
        let library = await makeLibrary()
        _ = try await library.save(draft("Một"), editing: nil).get()
        await library.load()
        XCTAssertEqual(library.pairs.items.map(\.name), ["Một"], "Gọi load lần nữa không đọc lại đè lên bộ nhớ")
    }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
