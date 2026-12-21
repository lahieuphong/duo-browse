import Foundation

/// Trạng thái hiển thị của một tab, đọc từ WKWebView qua KVO và các callback điều hướng.
struct BrowserState: Equatable, Sendable {
    var url: URL?
    var title: String?
    var canGoBack = false
    var canGoForward = false
    var isLoading = false
    var progress: Double = 0
    var showsStartPage = true
    var issue: PageIssue?

    /// Hai trạng thái chỉ khác nhau ở giá trị tiến độ tải.
    func differsOnlyInProgress(from other: BrowserState) -> Bool {
        guard progress != other.progress else { return false }
        var aligned = other
        aligned.progress = progress
        return aligned == self
    }

    /// Host thật của trang (không phải tiêu đề do trang tự đặt).
    var displayAddress: String? { Self.displayAddress(for: url) }

    var isSecure: Bool { url?.scheme?.lowercased() == "https" }

    /// Chỉ chia sẻ hoặc mở bên ngoài địa chỉ HTTPS thật.
    var externalURL: URL? { isSecure ? url : nil }

    static func displayAddress(for url: URL?) -> String? {
        guard let url else { return nil }
        if url.scheme?.lowercased() == "https", let host = url.host(), !host.isEmpty {
            return host
        }
        // Trang nội bộ (chỉ ở chế độ thử nghiệm): kèm đường dẫn để phân biệt từng trang.
        if let host = url.host(), !host.isEmpty {
            return host + url.path()
        }
        return url.absoluteString
    }
}

/// Thông báo gọn hiển thị trong đúng khung gặp sự cố, kèm hành động người dùng chủ động chọn.
struct PageIssue: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        case retry(URL)
        case openSecureAlternative(URL)
        case openExternally(URL)
        /// Xóa lại danh sách lịch sử của khung sau khi lần xóa dữ liệu trước chưa ghi được xuống máy.
        case retryClearingHistory

        var title: String {
            switch self {
            case .retry, .retryClearingHistory: "Thử lại"
            case .openSecureAlternative: "Thử HTTPS"
            case .openExternally: "Mở bên ngoài"
            }
        }
    }

    var symbolName: String
    var title: String
    var message: String
    var action: Action?

    static func rejected(_ reason: AddressRejection) -> PageIssue {
        var action: Action?
        if case .insecureHTTP(let alternative?) = reason { action = .openSecureAlternative(alternative) }
        return PageIssue(symbolName: "hand.raised", title: reason.title, message: reason.message, action: action)
    }

    /// Ánh xạ lỗi điều hướng. Trả về `nil` khi không nên báo lỗi (người dùng dừng tải,
    /// điều hướng bị thay bằng điều hướng mới, hoặc chính app đã hủy và đã báo riêng).
    static func navigationFailure(_ error: any Error, wasFormSubmission: Bool) -> PageIssue? {
        let error = error as NSError
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return nil }
        // WebKitErrorFrameLoadInterruptedByPolicyChange: app đã hủy điều hướng trong decidePolicy.
        if error.domain == "WebKitErrorDomain", error.code == 102 { return nil }

        let failingURL = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        // Không bao giờ tự gửi lại biểu mẫu POST: khi đó không có nút Thử lại.
        let retry = wasFormSubmission ? nil : failingURL.map(Action.retry)
        let formNote = wasFormSubmission ? " Biểu mẫu không được tự gửi lại." : ""

        switch (error.domain, error.code) {
        case (NSURLErrorDomain, NSURLErrorNotConnectedToInternet),
             (NSURLErrorDomain, NSURLErrorNetworkConnectionLost),
             (NSURLErrorDomain, NSURLErrorDataNotAllowed),
             (NSURLErrorDomain, NSURLErrorInternationalRoamingOff),
             (NSURLErrorDomain, NSURLErrorCallIsActive):
            return PageIssue(symbolName: "wifi.slash", title: "Không có kết nối mạng",
                             message: "Kiểm tra Wi‑Fi hoặc dữ liệu di động rồi thử lại." + formNote, action: retry)
        case (NSURLErrorDomain, NSURLErrorTimedOut):
            return PageIssue(symbolName: "clock", title: "Hết thời gian chờ",
                             message: "Máy chủ phản hồi quá chậm." + formNote, action: retry)
        case (NSURLErrorDomain, NSURLErrorCannotFindHost),
             (NSURLErrorDomain, NSURLErrorDNSLookupFailed):
            return PageIssue(symbolName: "questionmark.circle", title: "Không tìm thấy máy chủ",
                             message: "Kiểm tra lại tên miền hoặc kết nối mạng." + formNote, action: retry)
        case (NSURLErrorDomain, NSURLErrorCannotConnectToHost):
            return PageIssue(symbolName: "questionmark.circle", title: "Không kết nối được máy chủ",
                             message: "Máy chủ không phản hồi." + formNote, action: retry)
        case (NSURLErrorDomain, NSURLErrorSecureConnectionFailed),
             (NSURLErrorDomain, NSURLErrorServerCertificateHasBadDate),
             (NSURLErrorDomain, NSURLErrorServerCertificateUntrusted),
             (NSURLErrorDomain, NSURLErrorServerCertificateHasUnknownRoot),
             (NSURLErrorDomain, NSURLErrorServerCertificateNotYetValid),
             (NSURLErrorDomain, NSURLErrorClientCertificateRejected),
             (NSURLErrorDomain, NSURLErrorClientCertificateRequired):
            return PageIssue(symbolName: "lock.slash", title: "Kết nối bảo mật thất bại",
                             message: "Không xác minh được kết nối an toàn. DuoBrowse không bỏ qua lỗi bảo mật.",
                             action: retry)
        case (NSURLErrorDomain, NSURLErrorAppTransportSecurityRequiresSecureConnection):
            return PageIssue(symbolName: "lock.slash", title: "Chỉ hỗ trợ HTTPS",
                             message: "Trang yêu cầu kết nối HTTP không mã hóa.", action: nil)
        case (NSURLErrorDomain, NSURLErrorHTTPTooManyRedirects):
            return PageIssue(symbolName: "arrow.triangle.2.circlepath", title: "Chuyển hướng quá nhiều lần",
                             message: "Trang tự chuyển hướng liên tục nên đã dừng.", action: nil)
        case ("WebKitErrorDomain", 100), ("WebKitErrorDomain", 101):
            return PageIssue(symbolName: "doc.questionmark", title: "Không hiển thị được nội dung",
                             message: "Khung này không hiển thị được loại nội dung đó.", action: nil)
        default:
            return PageIssue(symbolName: "exclamationmark.triangle", title: "Không tải được trang",
                             message: "Đã xảy ra lỗi (mã \(error.code))." + formNote, action: retry)
        }
    }

    /// Sau khi tiến trình WebContent dừng, `WKWebView.url` có thể đã về `nil`, nên Thử lại
    /// mở lại địa chỉ cuối cùng bằng GET (không bao giờ gửi lại biểu mẫu).
    static func processTerminated(lastURL: URL?) -> PageIssue {
        PageIssue(symbolName: "bolt.horizontal.circle", title: "Trang đã dừng",
                  message: "Tiến trình hiển thị web của khung này đã bị hệ thống kết thúc. Trang không tự tải lại.",
                  action: lastURL.map(Action.retry))
    }

    static func popupBlocked(externalURL: URL?) -> PageIssue {
        PageIssue(symbolName: "macwindow.badge.plus", title: "Đã chặn cửa sổ bật lên",
                  message: "Trang muốn mở cửa sổ mới (thường dùng cho đăng nhập). "
                      + "Nếu mở bên ngoài, phiên đăng nhập ở đó có thể khác khung này.",
                  action: externalURL.map(Action.openExternally))
    }

    /// Kết quả xóa dữ liệu khung, hiện trong tab trống mới của khung đó.
    static func dataCleared(pane: SessionID) -> PageIssue {
        PageIssue(symbolName: "checkmark.circle", title: "Đã xóa dữ liệu khung \(pane.label)",
                  message: "Đã đóng mọi tab, xóa cookie, dữ liệu đăng nhập, bộ nhớ đệm và lịch sử của khung "
                      + "\(pane.label). Dấu trang và cặp website được giữ.",
                  action: nil)
    }

    static func historyNotCleared(pane: SessionID) -> PageIssue {
        PageIssue(symbolName: "exclamationmark.triangle", title: "Chưa xóa xong dữ liệu khung \(pane.label)",
                  message: "Đã đóng mọi tab và xóa dữ liệu website, nhưng chưa xóa được danh sách lịch sử trên máy.",
                  action: .retryClearingHistory)
    }

    static func unsupportedContent(externalURL: URL?) -> PageIssue {
        PageIssue(symbolName: "arrow.down.doc", title: "Chưa hỗ trợ tải xuống",
                  message: "Nội dung này không hiển thị được trong khung.",
                  action: externalURL.map(Action.openExternally))
    }
}
