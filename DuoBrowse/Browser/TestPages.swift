#if DEBUG
import WebKit

/// Hai trang HTML cục bộ chỉ dùng cho chế độ kiểm thử. Không có trong bản Release.
///
/// Mỗi trang có bài dài, liên kết sang trang kia, ô nhập cố định sát đáy và một mã
/// `DOC-P<số trang>-<ngẫu nhiên>` đổi mỗi lần tài liệu được tải mới. Nếu mã giữ nguyên
/// sau các thao tác bố cục thì trang không bị tải lại.
enum TestPages {
    static let scheme = "duobrowse-test"
    static let first = URL(string: "duobrowse-test://local/page1")!
    static let second = URL(string: "duobrowse-test://local/page2")!

    static func html(for url: URL) -> String? {
        switch url.path() {
        case "/page1": page(number: 1, next: second)
        case "/page2": page(number: 2, next: first)
        default: nil
        }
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
    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, let html = TestPages.html(for: url) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let data = Data(html.utf8)
        let headers = [
            "Content-Type": "text/html; charset=utf-8",
            "Content-Length": String(data.count),
            "Cache-Control": "no-store",
        ]
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)
        else {
            urlSchemeTask.didFailWithError(URLError(.badServerResponse))
            return
        }
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}
#endif
