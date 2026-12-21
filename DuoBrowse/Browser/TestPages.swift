#if DEBUG
import WebKit

/// Trang HTML cục bộ chỉ dùng cho chế độ kiểm thử. Không có trong bản Release.
///
/// Trang 1 và 2 có bài dài với các mốc đọc, liên kết sang trang kia, ô nhập cố định sát đáy
/// và một mã `DOC-P<số trang>-<ngẫu nhiên>` đổi mỗi lần tài liệu được tải mới. Nếu mã giữ
/// nguyên sau các thao tác bố cục thì trang không bị tải lại. Ngoài ra có trang tải chậm,
/// trang lỗi và trang tự chuyển hướng để kiểm tra tiến độ, lỗi và bản nháp địa chỉ.
enum TestPages {
    static let scheme = "duobrowse-test"
    static let first = URL(string: "duobrowse-test://local/page1")!
    static let second = URL(string: "duobrowse-test://local/page2")!
    /// Trả về trang 3 sau `slowDelay` giây.
    static let slow = URL(string: "duobrowse-test://local/slow")!
    /// Luôn thất bại với lỗi “không kết nối được máy chủ”.
    static let failing = URL(string: "duobrowse-test://local/fail")!
    /// Tự chuyển sang trang 2 sau `redirectDelay` giây bằng `location.replace`, đủ lâu để
    /// UI test kịp gõ vào ô địa chỉ trước khi trang đổi.
    static let redirecting = URL(string: "duobrowse-test://local/redirect")!
    static let slowDelay: TimeInterval = 3
    static let redirectDelay: TimeInterval = 8
    /// Địa chỉ HTTPS giả dùng cho cặp website trong UI test (tên miền dành riêng `.test`, không có máy chủ).
    static let pairAddressPrefix = "https://duobrowse.test/thu"

    private static let pagePrefix = "\(scheme)://local"

    /// Trang thử cục bộ đang hiển thị → địa chỉ HTTPS giả tương ứng để lưu cặp (giữ đường dẫn, query, fragment).
    static func pairAddress(forPage url: URL) -> URL? {
        let text = url.absoluteString
        guard text.hasPrefix(pagePrefix + "/"), isKnownPage(url) else { return nil }
        return URL(string: pairAddressPrefix + text.dropFirst(pagePrefix.count))
    }

    /// Địa chỉ HTTPS giả đã lưu trong cặp → trang thử cục bộ để hiển thị.
    static func page(forPairAddress url: URL) -> URL? {
        let text = url.absoluteString
        guard text.hasPrefix(pairAddressPrefix + "/"),
              let page = URL(string: pagePrefix + text.dropFirst(pairAddressPrefix.count)), isKnownPage(page)
        else { return nil }
        return page
    }

    private static func isKnownPage(_ url: URL) -> Bool {
        html(for: url) != nil || url.path() == failing.path()
    }

    static func html(for url: URL) -> String? {
        switch url.path() {
        case "/page1": page(number: 1, next: second)
        case "/page2": page(number: 2, next: first)
        case "/slow": page(number: 3, next: first)
        case "/redirect": redirectPage(to: second)
        default: nil
        }
    }

    private static func redirectPage(to target: URL) -> String {
        """
        <!doctype html>
        <html lang="vi">
        <head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Đang chuyển hướng</title>
        <style>:root { color-scheme: light dark; } body { font: -apple-system-body; padding: 16px; }</style>
        </head>
        <body>
        <h1>Đang chuyển hướng</h1>
        <p>Trang này tự chuyển sang trang thử nghiệm 2.</p>
        <script>setTimeout(() => location.replace('\(target.absoluteString)'), \(Int(redirectDelay * 1000)));</script>
        </body>
        </html>
        """
    }

    private static func page(number: Int, next: URL) -> String {
        let sections = (1...40).map { index in
            """
            <h2 id="muc-\(index)">Mục \(index)</h2>
            <p>Đây là đoạn \(index) của trang thử nghiệm \(number). Nội dung dài giúp kiểm tra vị trí đọc \
            khi kéo thanh chia, đổi chỗ, phóng to và xoay màn hình. Trang này không kết nối Internet.</p>
            """
        }.joined(separator: "\n")

        return """
        <!doctype html>
        <html lang="vi">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Trang thử nghiệm \(number)</title>
        <style>
        :root { color-scheme: light dark; }
        body { font: -apple-system-body; line-height: 1.5; margin: 0; padding: 16px 16px 96px; }
        #code { position: fixed; top: 8px; right: 8px; margin: 0; padding: 4px 8px; border-radius: 8px;
                font: 600 13px ui-monospace, monospace; background: rgba(127, 127, 127, .25); }
        #composer { position: fixed; left: 0; right: 0; bottom: 0; display: flex; gap: 8px; padding: 8px;
                    background: Canvas; border-top: 1px solid rgba(127, 127, 127, .4); }
        #draft { flex: 1; font-size: 17px; padding: 8px; }
        button { font-size: 17px; }
        </style>
        </head>
        <body>
        <p id="code">DOC-P\(number)-…</p>
        <h1>Trang thử nghiệm \(number)</h1>
        <p><a id="next" href="\(next.absoluteString)">Sang trang tiếp theo</a></p>
        <p><button id="confirm" type="button" onclick="document.getElementById('confirmResult').textContent = \
        confirm('Xác nhận thử nghiệm?') ? 'CONFIRM-OK' : 'CONFIRM-CANCEL';">Hộp xác nhận</button>
        <span id="confirmResult"></span></p>
        <p><a id="blank" href="\(next.absoluteString)" target="_blank">Mở liên kết target blank</a></p>
        <p><button id="popup" type="button" onclick="window.open('\(next.absoluteString)', 'popup');">Mở cửa sổ bằng script</button></p>
        <p>Thử tải: <a id="slow" href="\(slow.absoluteString)">Trang tải chậm</a> ·
        <a id="fail" href="\(failing.absoluteString)">Trang lỗi</a> ·
        <a id="redirect" href="\(redirecting.absoluteString)">Trang chuyển hướng</a></p>
        \(sections)
        <p><a href="\(next.absoluteString)">Sang trang tiếp theo (cuối bài)</a></p>
        <p id="sent" aria-live="polite"></p>
        <form id="composer" onsubmit="event.preventDefault(); \
        document.getElementById('sent').textContent = 'Đã ghi nhận, không gửi đi đâu';">
          <input id="draft" type="text" aria-label="Ô nhập thử nghiệm" placeholder="Nhập nội dung chưa gửi"
                 autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false">
          <button type="submit">Gửi</button>
        </form>
        <script>
          const bytes = new Uint8Array(4);
          crypto.getRandomValues(bytes);
          const code = Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('').toUpperCase();
          document.getElementById('code').textContent = 'DOC-P\(number)-' + code;
        </script>
        </body>
        </html>
        """
    }
}

/// Phục vụ trang thử nghiệm qua scheme nội bộ `duobrowse-test:` (trang do app kiểm soát).
@MainActor
final class TestPageSchemeHandler: NSObject, WKURLSchemeHandler {
    /// Tác vụ trang chậm đang chờ trả lời. WebKit dừng tác vụ (người dùng bấm Dừng hoặc điều hướng
    /// mới) thì tác vụ bị bỏ khỏi đây và không được gọi tiếp.
    private var pendingSlowTasks = Set<ObjectIdentifier>()

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        if url.path() == TestPages.failing.path() {
            urlSchemeTask.didFailWithError(URLError(.cannotConnectToHost, userInfo: [NSURLErrorFailingURLErrorKey: url]))
            return
        }
        guard let html = TestPages.html(for: url) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        guard url.path() == TestPages.slow.path() else {
            respond(to: urlSchemeTask, url: url, html: html)
            return
        }
        let key = ObjectIdentifier(urlSchemeTask)
        pendingSlowTasks.insert(key)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(TestPages.slowDelay))
            guard let self, self.pendingSlowTasks.remove(key) != nil else { return }
            self.respond(to: urlSchemeTask, url: url, html: html)
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        pendingSlowTasks.remove(ObjectIdentifier(urlSchemeTask))
    }

    private func respond(to task: any WKURLSchemeTask, url: URL, html: String) {
        let data = Data(html.utf8)
        let headers = [
            "Content-Type": "text/html; charset=utf-8",
            "Content-Length": String(data.count),
            "Cache-Control": "no-store",
        ]
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)
        else {
            task.didFailWithError(URLError(.badServerResponse))
            return
        }
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }
}
#endif
