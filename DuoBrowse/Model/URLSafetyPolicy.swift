import Foundation

/// Lý do một địa chỉ không được lưu vào dấu trang hay lịch sử.
enum StorageRejection: Error, Equatable, Sendable {
    /// Không phải HTTPS (kể cả trang bắt đầu, trang thử nghiệm và trang nội bộ).
    case notHTTPS
    case malformed
    case containsCredentials
    /// Có dấu hiệu chứa bí mật: mã OAuth, token, chữ ký tạm, liên kết đặt lại mật khẩu…
    case looksSensitive

    var message: String {
        switch self {
        case .notHTTPS: "Chỉ lưu được địa chỉ HTTPS."
        case .malformed: "Địa chỉ không hợp lệ. Kiểm tra lại rồi thử lại."
        case .containsCredentials: "Địa chỉ có tên người dùng hoặc mật khẩu nên không được lưu."
        case .looksSensitive: "Địa chỉ có dấu hiệu chứa mã đăng nhập hoặc token tạm nên không được lưu."
        }
    }
}

/// Chính sách dùng chung cho dấu trang và lịch sử: địa chỉ nào được lưu và so trùng ra sao.
///
/// Nhận diện URL nhạy cảm là heuristic: tên tham số (ở query hoặc fragment) thường dùng cho bí mật,
/// đường dẫn đặt lại mật khẩu / đăng nhập một lần / callback OAuth, giá trị dạng JWT hoặc chuỗi
/// ngẫu nhiên rất dài. Nó không thể nhận ra mọi bí mật (ví dụ token nằm trong đường dẫn ngắn
/// không theo mẫu nào), nên app chỉ lưu khi người dùng chủ động lưu dấu trang hoặc bật lịch sử.
enum URLSafetyPolicy {
    /// Tên tham số (đã bỏ dấu gạch, chữ thường) thường mang bí mật.
    static let sensitiveParameterNames: Set<String> = [
        "code", "token", "accesstoken", "idtoken", "refreshtoken", "authtoken", "auth", "authorization",
        "authcode", "oauthtoken", "oauthverifier", "session", "sessionid", "sessiontoken", "sid",
        "password", "passwd", "pwd", "pass", "secret", "clientsecret", "apikey", "key", "accesskey",
        "secretkey", "privatekey", "signature", "sig", "hmac", "xamzsignature", "xamzcredential",
        "xamzsecuritytoken", "xgoogsignature", "xgoogcredential", "otp", "totp", "mfa", "reset",
        "resettoken", "verificationcode", "verifytoken", "verify", "magic", "magiclink", "ticket",
        "samlresponse", "samlrequest", "jwt", "assertion", "csrf", "csrftoken", "xsrf", "nonce",
        "credential", "credentials", "invite", "invitation", "invitecode",
    ]

    /// Phần tên (đã chuẩn hóa) mà nằm ở đâu trong tên cũng coi là bí mật, để bắt tên ghép như
    /// `api_token`, `PHPSESSID`, `jsessionid`, `auth_key`, `access_key_id`.
    static let sensitiveNameFragments: [String] = [
        "token", "secret", "passw", "pwd", "credential", "signature", "sessid", "sessionid",
        "apikey", "authkey", "accesskey", "privatekey",
    ]

    /// Đoạn đường dẫn gắn với đăng nhập tạm, callback hoặc đặt lại mật khẩu.
    static let sensitivePathSegments: Set<String> = [
        "oauth", "oauth2", "saml", "saml2", "callback", "magic-link", "magic_link", "magiclink",
        "reset-password", "reset_password", "resetpassword", "password-reset", "password_reset",
        "passwordreset", "forgot-password", "verify-email", "confirm-email", "email-verification",
        "unsubscribe", "token", "tokens",
    ]

    // MARK: Lưu được hay không

    static func rejection(for url: URL) -> StorageRejection? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased()
        else { return .malformed }
        guard scheme == "https" else { return .notHTTPS }
        guard let host = components.host, !host.isEmpty else { return .malformed }
        if components.user != nil || components.password != nil { return .containsCredentials }
        if looksSensitive(components) { return .looksSensitive }
        return nil
    }

    static func isStorable(_ url: URL) -> Bool { rejection(for: url) == nil }

    /// Đọc địa chỉ người dùng gõ trong ô sửa dấu trang. Không bao giờ biến chuỗi sai thành tìm kiếm.
    static func parseUserURL(_ text: String, classifier: AddressClassifier = AddressClassifier()) -> Result<URL, StorageRejection> {
        switch classifier.resolve(text) {
        case .website(let url):
            if let rejection = rejection(for: url) { return .failure(rejection) }
            return normalized(url).map(Result.success) ?? .failure(.malformed)
        case .search, .empty:
            return .failure(.malformed)
        case .rejected(.containsCredentials):
            return .failure(.containsCredentials)
        case .rejected(.insecureHTTP), .rejected(.blockedScheme), .rejected(.unsupportedScheme):
            return .failure(.notHTTPS)
        case .rejected(.malformed):
            return .failure(.malformed)
        }
    }

    // MARK: Chuẩn hóa

    /// Chuẩn hóa thận trọng để so trùng: chữ thường cho scheme và host, bỏ cổng mặc định,
    /// đường dẫn rỗng thành "/". Giữ nguyên đường dẫn, query và fragment.
    static func normalized(_ url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              let host = components.percentEncodedHost, !host.isEmpty
        else { return nil }
        components.scheme = scheme
        components.percentEncodedHost = host.lowercased()
        if (scheme == "https" && components.port == 443) || (scheme == "http" && components.port == 80) {
            components.port = nil
        }
        if components.percentEncodedPath.isEmpty { components.percentEncodedPath = "/" }
        return components.url
    }

    /// Tiêu đề trang gọn để lưu: bỏ khoảng trắng thừa, giới hạn độ dài.
    static func cleanedTitle(_ title: String?) -> String? {
        guard let title else { return nil }
        let collapsed = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return String(collapsed.prefix(200))
    }

    // MARK: Nhận diện bí mật

    private static func looksSensitive(_ components: URLComponents) -> Bool {
        let pairs = queryPairs(components.percentEncodedQuery) + queryPairs(components.percentEncodedFragment)
        for (name, value) in pairs {
            if isSensitiveName(name) { return true }
            if looksLikeSecretValue(value) { return true }
        }
        if let fragment = components.percentEncodedFragment, looksLikeSecretValue(fragment) { return true }

        for segment in components.percentEncodedPath.split(separator: "/").map(String.init) {
            // Tham số trong đoạn đường dẫn, ví dụ `/cart;jsessionid=…`.
            let pieces = segment.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
            for piece in pieces.dropFirst() {
                let parts = piece.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let name = String(parts[0]).removingPercentEncoding ?? String(parts[0])
                if isSensitiveName(name) { return true }
                if parts.count > 1, looksLikeSecretValue(String(parts[1])) { return true }
            }
            if sensitivePathSegments.contains(pieces[0].lowercased()) { return true }
            // JWT phân biệt hoa thường: kiểm tra trên đoạn gốc.
            if isJWT(pieces[0]) { return true }
        }
        let path = components.percentEncodedPath.lowercased()
        if path.contains("reset"), path.contains("password") { return true }
        return false
    }

    private static func queryPairs(_ encoded: String?) -> [(String, String)] {
        guard let encoded, !encoded.isEmpty else { return [] }
        return encoded.split(separator: "&").map { item in
            let parts = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let name = String(parts[0]).removingPercentEncoding ?? String(parts[0])
            let value = parts.count > 1 ? (String(parts[1]).removingPercentEncoding ?? String(parts[1])) : ""
            return (name, value)
        }
    }

    private static func isSensitiveName(_ name: String) -> Bool {
        let normalized = String(name.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        return sensitiveParameterNames.contains(normalized)
            || sensitiveNameFragments.contains { normalized.contains($0) }
    }

    /// JWT hoặc chuỗi ngẫu nhiên rất dài (≥ 64 ký tự base64/hex, có cả chữ lẫn số).
    private static func looksLikeSecretValue(_ value: String) -> Bool {
        if isJWT(value) { return true }
        guard value.count >= 64 else { return false }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_+/=.%")
        guard value.unicodeScalars.allSatisfy(allowed.contains) else { return false }
        return value.contains(where: \.isNumber) && value.contains(where: \.isLetter)
    }

    private static func isJWT(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].hasPrefix("eyJ"), parts[0].count >= 10, parts[1].count >= 10 else {
            return false
        }
        let base64URL = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        return parts.allSatisfy { $0.unicodeScalars.allSatisfy(base64URL.contains) }
    }
}
