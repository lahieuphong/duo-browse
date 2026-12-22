import WebKit
import XCTest
@testable import DuoBrowse

/// QA06-01: nâng cấp tại chỗ từ bản cũ lên bản mới, cùng Bundle ID và cùng thư mục dữ liệu, không gỡ app.
///
/// Hai bước chạy theo yêu cầu, mỗi bước một lệnh `xcodebuild test`, trên một simulator dành riêng cho việc này:
/// - `DUOBROWSE_UPGRADE_STEP=seed`: chạy với bản cũ (bản sao nguồn ở thư mục tạm, `scripts/qa06.sh upgrade`
///   chép tệp này vào). Ghi dữ liệu mẫu giả vào **kho thật** của app: tỉ lệ và thứ tự, dấu trang, tùy chọn
///   lịch sử, một mục lịch sử, hai cặp (một cặp ghim) và cookie thử ở hồ sơ A và B.
/// - `DUOBROWSE_UPGRADE_STEP=verify`: chạy với bản mới sau khi cài đè. Đọc lại toàn bộ bằng mã của bản mới; cookie
///   được đọc qua một web view của app, vì WebKit chỉ nạp cookie đã lưu khi có trang dùng kho.
///
/// Không có biến môi trường thì cả hai bài đều bị bỏ qua, nên lần chạy test thường không bao giờ chạm dữ liệu
/// thật. Chỉ chạy trên simulator. Dữ liệu chỉ dùng tên miền dành riêng `duobrowse.test`.
@MainActor
final class UpgradeCheckTests: XCTestCase {
    private enum Sample {
        static let layout = LayoutSettings(first: .b, firstFraction: 0.65)
        static let bookmarkA = (title: "Nâng cấp A", url: URL(string: "https://duobrowse.test/nang-cap/a")!)
        static let bookmarkB = (title: "Nâng cấp B", url: URL(string: "https://duobrowse.test/nang-cap/b")!)
        static let historyA = URL(string: "https://duobrowse.test/nang-cap/lich-su-a")!
        static let pinnedPair = PairDraft(
            name: "Cặp nâng cấp ghim", urlA: URL(string: "https://duobrowse.test/thu/page1")!,
            urlB: URL(string: "https://duobrowse.test/thu/page2")!, first: .b, firstFraction: 0.65
        )
        static let otherPair = PairDraft(
            name: "Cặp nâng cấp thường", urlA: URL(string: "https://duobrowse.test/thu/page2")!,
            urlB: URL(string: "https://duobrowse.test/thu/page1")!, first: .a, firstFraction: 0.35
        )
        static let cookieName = "qa06_upgrade"
        static let cookieDomain = "upgrade.duobrowse.test"
    }

    private func step() throws -> String {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Chỉ chạy trên simulator dành riêng cho kiểm tra nâng cấp.")
        #else
        guard let step = ProcessInfo.processInfo.environment["DUOBROWSE_UPGRADE_STEP"] else {
            throw XCTSkip("Kiểm tra nâng cấp chỉ chạy khi có DUOBROWSE_UPGRADE_STEP (seed hoặc verify).")
        }
        return step
        #endif
    }

    /// Kho thật của app: `UserDefaults.standard` và `Application Support/DuoBrowse`, đúng như khi app chạy thường.
    private var liveDefaults: UserDefaults { .standard }
    private var liveLibraryDirectory: URL { AppEnvironment.applicationSupportDirectory(named: "DuoBrowse") }

    private func cookieValues(in store: WKWebsiteDataStore) async -> [String] {
        await store.httpCookieStore.allCookies()
            .filter { $0.name == Sample.cookieName && $0.domain.hasSuffix(Sample.cookieDomain) }
            .map(\.value)
    }

    // MARK: Chờ dữ liệu xuống đĩa

    /// Tiến trình host bị dừng ngay khi bài kết thúc, còn UserDefaults (qua cfprefsd) và cookie (qua tiến trình
    /// mạng của WebKit) được ghi xuống đĩa không đồng bộ. Bước nạp chỉ xong khi dữ liệu đã nằm trên đĩa, như dữ
    /// liệu của người dùng sau một lúc dùng app; nếu không, bước kiểm tra sau khi cài đè đo nhầm dữ liệu chưa
    /// từng được lưu. Chờ theo điều kiện, có giới hạn thời gian.
    private func waitUntilOnDisk(_ what: String, timeout: TimeInterval = 60, _ condition: () -> Bool) async {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !condition() {
            guard Date.now < deadline else {
                return XCTFail("\(what) chưa được ghi xuống đĩa sau \(Int(timeout)) giây")
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    /// Tệp UserDefaults của app trong thư mục dữ liệu (bài chạy bên trong tiến trình app).
    private func preferencesOnDisk() -> [String: Any] {
        guard let bundleID = Bundle.main.bundleIdentifier,
              let data = try? Data(contentsOf: URL.libraryDirectory.appending(path: "Preferences/\(bundleID).plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return [:] }
        return plist
    }

    /// Có tệp nào trong thư mục dữ liệu WebKit của hồ sơ chứa tên cookie thử chưa. Không dựa vào tên tệp nội bộ
    /// của WebKit, chỉ dựa vào việc thư mục của kho mang UUID hồ sơ.
    private func cookieIsOnDisk(for profile: UUID) -> Bool {
        let marker = Data(Sample.cookieName.utf8)
        let root = URL.libraryDirectory.appending(path: "WebKit")
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return false }
        let profileFolder = profile.uuidString.lowercased()
        for case let file as URL in files where file.path.lowercased().contains(profileFolder) {
            if let data = try? Data(contentsOf: file), data.range(of: marker) != nil { return true }
        }
        return false
    }

    func testSeedSampleData() async throws {
        guard try step() == "seed" else { throw XCTSkip("Bước này chỉ chạy khi DUOBROWSE_UPGRADE_STEP=seed.") }
        let settings = SettingsStore(defaults: liveDefaults)
        let profiles = settings.profileIDs()
        settings.saveLayout(Sample.layout)

        let libraryA = ProfileLibrary(profileID: profiles.a, rootDirectory: liveLibraryDirectory)
        let libraryB = ProfileLibrary(profileID: profiles.b, rootDirectory: liveLibraryDirectory)
        await libraryA.load()
        await libraryB.load()
        guard case .success = libraryA.saveBookmark(title: Sample.bookmarkA.title, url: Sample.bookmarkA.url),
              case .success = libraryB.saveBookmark(title: Sample.bookmarkB.title, url: Sample.bookmarkB.url)
        else { return XCTFail("Không lưu được dấu trang mẫu") }
        libraryA.setHistoryRecording(true)
        libraryA.record(CompletedNavigation(
            url: Sample.historyA, title: "Lịch sử nâng cấp A", statusCode: 200, isFormSubmission: false,
            historyToken: libraryA.historyToken
        ))
        await libraryA.flush()
        await libraryB.flush()

        let pairs = PairLibrary(profiles: profiles, rootDirectory: liveLibraryDirectory)
        await pairs.load()
        let pinned = try await pairs.save(Sample.pinnedPair, editing: nil).get()
        _ = try await pairs.save(Sample.otherPair, editing: nil).get()
        _ = try await pairs.setPinned(true, id: pinned.id).get()
        await pairs.flush()

        for (id, value) in [(profiles.a, "A"), (profiles.b, "B")] {
            let cookie = try XCTUnwrap(HTTPCookie(properties: [
                .name: Sample.cookieName, .value: value, .domain: Sample.cookieDomain, .path: "/",
                .secure: "TRUE", .expires: Date().addingTimeInterval(30 * 24 * 3600),
            ]))
            let store = WKWebsiteDataStore(forIdentifier: id)
            await store.httpCookieStore.setCookie(cookie)
            let values = await cookieValues(in: store)
            XCTAssertEqual(values, [value])
        }

        await waitUntilOnDisk("UserDefaults (UUID, thứ tự, tỉ lệ)") {
            let disk = preferencesOnDisk()
            return disk[SettingsStore.Key.profile(.a)] as? String == profiles.a.uuidString
                && disk[SettingsStore.Key.profile(.b)] as? String == profiles.b.uuidString
                && disk[SettingsStore.Key.firstSession] as? String == Sample.layout.first.rawValue
                && disk[SettingsStore.Key.firstFraction] as? Double == Sample.layout.firstFraction
        }
        await waitUntilOnDisk("Cookie thử của A và B") { cookieIsOnDisk(for: profiles.a) && cookieIsOnDisk(for: profiles.b) }
    }

    func testVerifySampleData() async throws {
        guard try step() == "verify" else { throw XCTSkip("Bước này chỉ chạy khi DUOBROWSE_UPGRADE_STEP=verify.") }
        let settings = SettingsStore(defaults: liveDefaults)
        let storedA = liveDefaults.string(forKey: SettingsStore.Key.profile(.a))
        let storedB = liveDefaults.string(forKey: SettingsStore.Key.profile(.b))
        XCTAssertNotNil(storedA, "UUID hồ sơ A của bản cũ phải còn")
        XCTAssertNotNil(storedB, "UUID hồ sơ B của bản cũ phải còn")
        let profiles = settings.profileIDs()
        XCTAssertEqual(profiles.a.uuidString, storedA, "Không được tạo UUID A mới")
        XCTAssertEqual(profiles.b.uuidString, storedB, "Không được tạo UUID B mới")
        XCTAssertEqual(settings.loadLayout(), Sample.layout, "Thứ tự và tỉ lệ giữ nguyên")

        let libraryA = ProfileLibrary(profileID: profiles.a, rootDirectory: liveLibraryDirectory)
        let libraryB = ProfileLibrary(profileID: profiles.b, rootDirectory: liveLibraryDirectory)
        await libraryA.load()
        await libraryB.load()
        XCTAssertTrue(libraryA.bookmarksHealth.allowsWriting && libraryA.historyHealth.allowsWriting)
        XCTAssertTrue(libraryB.bookmarksHealth.allowsWriting && libraryB.historyHealth.allowsWriting)
        XCTAssertEqual(libraryA.bookmarks.items.map(\.title), [Sample.bookmarkA.title])
        XCTAssertEqual(libraryA.bookmarks.items.map(\.url), [Sample.bookmarkA.url])
        XCTAssertEqual(libraryB.bookmarks.items.map(\.title), [Sample.bookmarkB.title])
        XCTAssertTrue(libraryA.history.isRecording, "Lịch sử A vẫn bật")
        XCTAssertFalse(libraryB.history.isRecording, "Lịch sử B vẫn tắt")
        XCTAssertEqual(libraryA.history.entries.map(\.url), [Sample.historyA])
        XCTAssertTrue(libraryB.history.entries.isEmpty)

        let pairs = PairLibrary(profiles: profiles, rootDirectory: liveLibraryDirectory)
        await pairs.load()
        XCTAssertEqual(pairs.skippedCount, 0)
        let names = pairs.pairs.sorted.map(\.name)
        XCTAssertEqual(names, [Sample.pinnedPair.name, Sample.otherPair.name], "Cặp ghim vẫn đứng đầu")
        let pinned = try XCTUnwrap(pairs.pairs.sorted.first)
        XCTAssertTrue(pinned.isPinned)
        XCTAssertEqual(pinned.layout, LayoutSettings(first: .b, firstFraction: 0.65))
        XCTAssertEqual(pinned.urlA, Sample.pinnedPair.urlA)
        XCTAssertEqual(pinned.urlB, Sample.pinnedPair.urlB)

        let valuesA = await cookieValuesSeenByAPage(of: profiles.a, pane: .a)
        let valuesB = await cookieValuesSeenByAPage(of: profiles.b, pane: .b)
        XCTAssertEqual(valuesA, ["A"], "Cookie còn hạn của hồ sơ A phải còn, và chỉ ở A")
        XCTAssertEqual(valuesB, ["B"], "Cookie còn hạn của hồ sơ B phải còn, và chỉ ở B")
    }

    /// Cookie của một hồ sơ đúng như trang trong app nhìn thấy. WebKit chỉ nạp cookie đã lưu của một kho bền vững
    /// khi có trang dùng kho đó. App luôn có web view ở cả hai khung, còn bài chạy trong app host thì không. Đo ở
    /// QA06-01: kho chưa có trang trả về `allCookies()` rỗng dù cookie đã nằm trên đĩa; sau khi một web view do
    /// `WebViewFactory` của app tạo tải xong một trang trống, cookie hiện ra.
    private func cookieValuesSeenByAPage(of profile: UUID, pane: SessionID) async -> [String] {
        let store = WKWebsiteDataStore(forIdentifier: profile)
        let webView = WebViewFactory(servesTestPages: false).makeWebView(for: pane, dataStore: store)
        let load = BlankPageLoad()
        webView.navigationDelegate = load
        await withCheckedContinuation { continuation in
            load.onDone = { continuation.resume() }
            webView.loadHTMLString("<p>DuoBrowse</p>", baseURL: nil)
        }
        XCTAssertTrue(load.succeeded, "Trang trống của hồ sơ \(pane.label) phải tải xong")
        let values = await cookieValues(in: store)
        withExtendedLifetime(webView) {}
        return values
    }
}

/// Báo đúng một lần khi web view tải xong hoặc lỗi.
@MainActor
private final class BlankPageLoad: NSObject, WKNavigationDelegate {
    var onDone: (() -> Void)?
    private(set) var succeeded = false

    private func done(succeeded: Bool) {
        self.succeeded = succeeded
        onDone?()
        onDone = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        done(succeeded: true)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        done(succeeded: false)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error
    ) {
        done(succeeded: false)
    }
}
