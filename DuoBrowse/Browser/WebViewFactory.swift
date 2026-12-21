import WebKit

/// Tạo cấu hình và WKWebView cho một tab.
///
/// Kho dữ liệu được gán vào cấu hình TRƯỚC khi khởi tạo web view và không bao giờ đổi sau đó:
/// tab thường dùng kho bền vững theo UUID hồ sơ của khung (`WKWebsiteDataStore(forIdentifier:)`),
/// tab riêng tư dùng kho tạm `nonPersistent()` riêng của khung. Không dùng kho mặc định và không
/// dùng WKProcessPool để giả lập tách hồ sơ.
struct WebViewFactory: Sendable {
    /// Chỉ bật khi chạy UI test ở bản DEBUG: phục vụ các trang HTML cục bộ.
    let servesTestPages: Bool

    @MainActor
    func makeConfiguration(dataStore: WKWebsiteDataStore) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.allowsInlineMediaPlayback = true
        // Âm thanh chỉ phát khi người dùng chủ động; phần còn lại theo chính sách của trang.
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        #if DEBUG
        if servesTestPages {
            configuration.setURLSchemeHandler(TestPageSchemeHandler(), forURLScheme: TestPages.scheme)
        }
        #endif
        return configuration
    }

    /// `webView.A`/`webView.B`: chỉ web view của tab đang hiển thị nằm trong cây giao diện, nên UI test
    /// luôn tìm được đúng một đối tượng cho mỗi khung.
    @MainActor
    func makeWebView(for pane: SessionID, dataStore: WKWebsiteDataStore) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: makeConfiguration(dataStore: dataStore))
        webView.accessibilityIdentifier = "webView.\(pane.rawValue)"
        webView.allowsBackForwardNavigationGestures = true
        #if DEBUG
        webView.isInspectable = true
        #endif
        PerfProbe.count(.webViewCreated)
        PerfProbe.track(webView)
        return webView
    }
}

/// Xóa dữ liệu website của đúng một hồ sơ, không chạm tới hồ sơ khác.
@MainActor
enum WebsiteDataCleaner {
    enum Outcome: Equatable, Sendable {
        /// Kho theo định danh đã bị xóa hẳn khỏi đĩa.
        case storeRemoved
        /// WebKit báo kho còn được giữ, nên toàn bộ dữ liệu trong kho đó đã được xóa.
        case dataRemoved
    }

    /// Chỉ gọi sau khi mọi web view dùng hồ sơ này đã được dừng và gỡ bỏ. Không dùng để đóng nhóm
    /// riêng tư: kho tạm chỉ cần được thả hết tham chiếu.
    ///
    /// `WKWebsiteDataStore.remove(forIdentifier:)` từ chối khi kho còn được dùng, nên thành công
    /// đồng nghĩa không còn trang nào của hồ sơ đang chạy để tạo lại cookie trong lúc xóa.
    static func clear(profileID: UUID, attempts: Int = 4) async -> Outcome {
        for attempt in 0..<max(1, attempts) {
            do {
                try await WKWebsiteDataStore.remove(forIdentifier: profileID)
                return .storeRemoved
            } catch {
                if attempt < attempts - 1 { try? await Task.sleep(for: .milliseconds(150)) }
            }
        }
        let store = WKWebsiteDataStore(forIdentifier: profileID)
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        return .dataRemoved
    }
}
