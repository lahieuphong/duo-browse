import Foundation

/// Lý do một địa chỉ (gõ tay hoặc do trang web điều hướng) không được mở.
enum AddressRejection: Equatable, Sendable {
    case insecureHTTP(secureAlternative: URL?)
    case blockedScheme(String)
    case unsupportedScheme(String)
    case containsCredentials
    case malformed

    var title: String {
        switch self {
        case .insecureHTTP: "Chỉ hỗ trợ HTTPS"
        case .blockedScheme: "Địa chỉ bị chặn"
        case .unsupportedScheme: "Không hỗ trợ liên kết này"
        case .containsCredentials: "Địa chỉ chứa thông tin đăng nhập"
        case .malformed: "Địa chỉ không hợp lệ"
        }
    }

    var message: String {
        switch self {
        case .insecureHTTP:
            "Trang dùng HTTP không mã hóa. DuoBrowse chỉ mở trang HTTPS."
        case .blockedScheme(let scheme):
            "Liên kết “\(scheme):” bị chặn để bảo vệ bạn."
        case .unsupportedScheme(let scheme):
            "DuoBrowse không mở liên kết “\(scheme):” và không tự mở ứng dụng khác."
        case .containsCredentials:
            "Địa chỉ có tên người dùng hoặc mật khẩu nên không được mở hay gửi đi tìm kiếm."
        case .malformed:
            "Kiểm tra lại địa chỉ rồi thử lại."
        }
    }
}

/// Kết quả phân loại nội dung ô địa chỉ.
enum AddressResolution: Equatable, Sendable {
    case empty
    case website(URL)
    case search(URL)
    case rejected(AddressRejection)

    /// URL sẽ được tải, nếu có.
    var destination: URL? {
        switch self {
        case .website(let url), .search(let url): url
        case .empty, .rejected: nil
        }
    }
}

/// Quyết định cho một điều hướng khung chính do trang web khởi tạo.
enum WebNavigationVerdict: Equatable, Sendable {
    case allow
    case block(AddressRejection)
}

/// Phân loại địa chỉ người dùng gõ và kiểm tra điều hướng khung chính.
///
/// Quy tắc:
/// - Chỉ mở HTTPS cho trang bên ngoài. `apple.com` trở thành `https://apple.com`.
/// - Từ khóa (ví dụ “thời tiết Huế”) thành tìm kiếm, mã hóa bằng `URLComponents`/`URLQueryItem`.
/// - Không bao giờ gửi sang công cụ tìm kiếm: URL sai, URL có thông tin đăng nhập,
///   chuỗi có scheme bị chặn (`javascript:`, `data:`, `file:`…) hoặc scheme của ứng dụng khác.
struct AddressClassifier: Sendable {
    static let defaultSearchEndpoint = URL(string: "https://www.google.com/search")!

    /// Scheme luôn bị chặn ở thanh địa chỉ và ở điều hướng khung chính từ web.
    static let blockedSchemes: Set<String> = [
        "javascript", "data", "file", "vbscript", "blob", "about", "filesystem", "view-source",
    ]

    /// Scheme của ứng dụng/dịch vụ khác: báo không hỗ trợ, không tự mở app ngoài.
    static let externalSchemes: Set<String> = [
        "mailto", "tel", "sms", "facetime", "facetime-audio", "itms-apps", "itms-services",
        "maps", "ftp", "ws", "wss", "intent", "market",
    ]

    var searchEndpoint: URL = defaultSearchEndpoint

    /// Scheme nội bộ do app kiểm soát. Mặc định rỗng; chỉ bật cho trang thử nghiệm khi chạy UI test.
    var internalSchemes: Set<String> = []

    // MARK: Ô địa chỉ

    func resolve(_ rawInput: String) -> AddressResolution {
        let input = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return .empty }
        guard !input.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            return .rejected(.malformed)
        }

        let scheme = Self.explicitScheme(in: input)
        if let scheme, isRecognized(scheme) || Self.hasAuthorityMarker(input) {
            return resolveExplicit(input, scheme: scheme)
        }
        if Self.containsUserInfo(input) {
            return .rejected(.containsCredentials)
        }

        let hasWhitespace = input.contains(where: \.isWhitespace)
        if let scheme, !hasWhitespace {
            // "abc:xyz" không có khoảng trắng: coi là scheme lạ, không gửi đi tìm kiếm.
            return .rejected(.unsupportedScheme(scheme))
        }
        if !hasWhitespace, Self.looksLikeHost(input),
           let url = URL(string: "https://" + input),
           URLComponents(url: url, resolvingAgainstBaseURL: false)?.host?.isEmpty == false {
            return .website(url)
        }
        return .search(searchURL(for: input))
    }

    func searchURL(for query: String) -> URL {
        var components = URLComponents(url: searchEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        // URLComponents để nguyên "+" trong query, nhưng máy chủ tìm kiếm hiểu "+" là dấu cách.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    // MARK: Điều hướng từ web

    /// Kiểm tra điều hướng khung chính. Tài nguyên con và khung con do WebKit/ATS kiểm soát.
    func evaluateWebNavigation(to url: URL?) -> WebNavigationVerdict {
        guard let url, let scheme = url.scheme?.lowercased() else { return .block(.malformed) }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let hasCredentials = components?.user != nil || components?.password != nil

        switch scheme {
        case "https":
            return hasCredentials ? .block(.containsCredentials) : .allow
        case "http":
            if hasCredentials { return .block(.containsCredentials) }
            return .block(.insecureHTTP(secureAlternative: Self.secureAlternative(for: components)))
        case "about":
            // about:blank / about:srcdoc không kết nối mạng; WebKit dùng cho tài liệu trống.
            let spec = url.absoluteString.lowercased()
            let isBlankDocument = spec == "about:blank" || spec == "about:srcdoc"
                || spec.hasPrefix("about:blank#") || spec.hasPrefix("about:blank?")
            return isBlankDocument ? .allow : .block(.blockedScheme(scheme))
        default:
            if internalSchemes.contains(scheme) { return .allow }
            if Self.blockedSchemes.contains(scheme) { return .block(.blockedScheme(scheme)) }
            return .block(.unsupportedScheme(scheme))
        }
    }

    // MARK: Chi tiết

    private func isRecognized(_ scheme: String) -> Bool {
        scheme == "https" || scheme == "http"
            || Self.blockedSchemes.contains(scheme)
            || Self.externalSchemes.contains(scheme)
            || internalSchemes.contains(scheme)
    }

    private func resolveExplicit(_ input: String, scheme: String) -> AddressResolution {
        if Self.blockedSchemes.contains(scheme) { return .rejected(.blockedScheme(scheme)) }
        if internalSchemes.contains(scheme) {
            guard let url = URL(string: input) else { return .rejected(.malformed) }
            return .website(url)
        }
        guard scheme == "https" || scheme == "http" else { return .rejected(.unsupportedScheme(scheme)) }

        guard let url = URL(string: input),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host, !host.isEmpty
        else { return .rejected(.malformed) }
        if components.user != nil || components.password != nil {
            return .rejected(.containsCredentials)
        }
        if scheme == "http" {
            return .rejected(.insecureHTTP(secureAlternative: Self.secureAlternative(for: components)))
        }
        components.scheme = "https"
        return .website(components.url ?? url)
    }

    private static func secureAlternative(for components: URLComponents?) -> URL? {
        guard var components, components.host?.isEmpty == false else { return nil }
        components.scheme = "https"
        if components.port == 80 { components.port = nil }
        return components.url
    }

    /// Trả về scheme nếu chuỗi thật sự bắt đầu bằng "scheme:", không phải "host:port".
    static func explicitScheme(in input: String) -> String? {
        guard let colon = input.firstIndex(of: ":") else { return nil }
        let candidate = input[..<colon]
        guard let first = candidate.first, first.isASCII, first.isLetter,
              candidate.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) })
        else { return nil }

        let scheme = candidate.lowercased()
        let rest = input[input.index(after: colon)...]
        // "apple.com:443/path" hoặc "localhost:8080" là host:port.
        if !rest.hasPrefix("//"), scheme.contains(".") || scheme == "localhost", startsWithPort(rest) {
            return nil
        }
        return scheme
    }

    private static func hasAuthorityMarker(_ input: String) -> Bool {
        guard let colon = input.firstIndex(of: ":") else { return false }
        return input[input.index(after: colon)...].hasPrefix("//")
    }

    private static func startsWithPort(_ rest: Substring) -> Bool {
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty else { return false }
        guard let next = rest.dropFirst(digits.count).first else { return true }
        return "/?#".contains(next)
    }

    /// Phần authority (host[:port], có thể kèm user@) trước "/", "?" hoặc "#".
    private static func authority(of input: String) -> Substring {
        var remainder = Substring(input)
        if let range = remainder.range(of: "://") { remainder = remainder[range.upperBound...] }
        return remainder.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
    }

    /// "user@example.com", "user:pass@example.com"…: URL có thông tin xác thực.
    static func containsUserInfo(_ input: String) -> Bool {
        let authority = authority(of: input)
        guard let at = authority.lastIndex(of: "@") else { return false }
        return looksLikeHost(String(authority[authority.index(after: at)...]))
    }

    /// Chuỗi có dạng tên miền, localhost hoặc IPv4 (kèm cổng tùy chọn) hay không.
    static func looksLikeHost(_ input: String) -> Bool {
        var host = authority(of: input)
        guard !host.isEmpty, !host.contains("@") else { return false }

        if let colon = host.lastIndex(of: ":") {
            let port = host[host.index(after: colon)...]
            guard port.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let number = Int(port), (1...65_535).contains(number)
            else { return false }
            host = host[..<colon]
        }

        let lowered = host.lowercased()
        if lowered == "localhost" || isIPv4Address(lowered) { return true }

        let labels = lowered.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        for label in labels {
            guard !label.isEmpty, label.count <= 63, label.first != "-", label.last != "-",
                  label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" })
            else { return false }
        }
        guard let tld = labels.last, tld.count >= 2,
              tld.allSatisfy(\.isLetter) || tld.hasPrefix("xn--")
        else { return false }
        return true
    }

    private static func isIPv4Address(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { part in
            (1...3).contains(part.count)
                && part.allSatisfy { $0.isASCII && $0.isNumber }
                && (Int(part) ?? 256) <= 255
        }
    }
}
