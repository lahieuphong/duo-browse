import XCTest
@testable import DuoBrowse

final class AddressClassifierTests: XCTestCase {
    private let classifier = AddressClassifier()

    private func website(_ input: String, file: StaticString = #filePath, line: UInt = #line) -> String? {
        let result = classifier.resolve(input)
        guard case .website(let url) = result else {
            XCTFail("“\(input)” phải là website, nhận được \(result)", file: file, line: line)
            return nil
        }
        return url.absoluteString
    }

    private func search(_ input: String, file: StaticString = #filePath, line: UInt = #line) -> URL? {
        let result = classifier.resolve(input)
        guard case .search(let url) = result else {
            XCTFail("“\(input)” phải là tìm kiếm, nhận được \(result)", file: file, line: line)
            return nil
        }
        return url
    }

    // MARK: Website

    func testBareDomainBecomesHTTPS() {
        XCTAssertEqual(website("apple.com"), "https://apple.com")
        XCTAssertEqual(website("  vi.wikipedia.org  "), "https://vi.wikipedia.org")
        XCTAssertEqual(website("developer.apple.com/documentation/webkit"),
                       "https://developer.apple.com/documentation/webkit")
    }

    func testHTTPSURLKeepsPathQueryAndFragment() {
        let input = "https://example.com/tim-kiem?q=swift&lang=vi&page=2#ket-qua"
        XCTAssertEqual(website(input), input)
        XCTAssertEqual(website("HTTPS://Example.com/Path?A=1&b=%20x"), "https://Example.com/Path?A=1&b=%20x")
    }

    func testHostWithPortAndIPAddresses() {
        XCTAssertEqual(website("apple.com:8443/dev?x=1"), "https://apple.com:8443/dev?x=1")
        XCTAssertEqual(website("localhost:3000"), "https://localhost:3000")
        XCTAssertEqual(website("192.168.1.10"), "https://192.168.1.10")
    }

    func testVietnameseCharactersInURLArePercentEncoded() {
        XCTAssertEqual(website("https://vi.wikipedia.org/wiki/Huế"), "https://vi.wikipedia.org/wiki/Hu%E1%BA%BF")
        XCTAssertEqual(website("huế.vn"), "https://xn--hu-07s.vn")
    }

    // MARK: Tìm kiếm

    func testVietnameseKeywordsBecomeEncodedGoogleSearch() throws {
        let url = try XCTUnwrap(search("thời tiết Huế"))
        XCTAssertEqual(url.absoluteString,
                       "https://www.google.com/search?q=th%E1%BB%9Di%20ti%E1%BA%BFt%20Hu%E1%BA%BF")
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.queryItems?.first { $0.name == "q" }?.value, "thời tiết Huế")
    }

    func testSearchEncodesReservedCharactersIncludingPlus() throws {
        let url = try XCTUnwrap(search("C++ & Swift = vui"))
        let query = try XCTUnwrap(url.query(percentEncoded: true))
        XCTAssertEqual(query, "q=C%2B%2B%20%26%20Swift%20%3D%20vui")
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.queryItems?.count, 1)
        XCTAssertEqual(components.queryItems?.first?.value, "C++ & Swift = vui")
    }

    func testSingleWordsAndSentencesWithColonAreSearches() {
        XCTAssertNotNil(search("Huế"))
        XCTAssertNotNil(search("swift"))
        XCTAssertNotNil(search("3.14"))
        XCTAssertNotNil(search("Lưu ý: mua sữa"))
        XCTAssertNotNil(search("Note: buy milk"))
        XCTAssertNotNil(search("@duobrowse"))
    }

    // MARK: Chuỗi nguy hiểm

    func testDangerousSchemesAreBlockedAndNeverSearched() {
        let inputs = [
            "javascript:alert(1)", "JavaScript:alert(document.cookie)", " javascript: alert(1) ",
            "data:text/html,<script>alert(1)</script>", "file:///etc/passwd", "vbscript:msgbox",
            "about:blank", "blob:https://example.com/123",
        ]
        for input in inputs {
            let result = classifier.resolve(input)
            guard case .rejected(.blockedScheme) = result else {
                XCTFail("“\(input)” phải bị chặn, nhận được \(result)")
                continue
            }
            XCTAssertNil(result.destination, input)
        }
    }

    func testInsecureHTTPIsReportedWithHTTPSAlternative() {
        XCTAssertEqual(classifier.resolve("http://example.com/a?b=1"),
                       .rejected(.insecureHTTP(secureAlternative: URL(string: "https://example.com/a?b=1"))))
        XCTAssertEqual(classifier.resolve("http://example.com:80/"),
                       .rejected(.insecureHTTP(secureAlternative: URL(string: "https://example.com/"))))
    }

    func testCredentialsAreRejectedAndNeverSearched() {
        let inputs = [
            "https://user:pass@example.com", "https://user@example.com/path", "http://user:pass@example.com",
            "user:pass@example.com", "user@example.com",
        ]
        for input in inputs {
            XCTAssertEqual(classifier.resolve(input), .rejected(.containsCredentials), input)
        }
    }

    func testOtherAppSchemesAreUnsupported() {
        XCTAssertEqual(classifier.resolve("mailto:someone@example.com"), .rejected(.unsupportedScheme("mailto")))
        XCTAssertEqual(classifier.resolve("tel:+84123456789"), .rejected(.unsupportedScheme("tel")))
        XCTAssertEqual(classifier.resolve("ftp://example.com"), .rejected(.unsupportedScheme("ftp")))
        XCTAssertEqual(classifier.resolve("myapp://callback?token=1"), .rejected(.unsupportedScheme("myapp")))
        XCTAssertEqual(classifier.resolve("abc:xyz"), .rejected(.unsupportedScheme("abc")))
    }

    func testMalformedAndEmptyInputs() {
        XCTAssertEqual(classifier.resolve(""), .empty)
        XCTAssertEqual(classifier.resolve("   \n"), .empty)
        XCTAssertEqual(classifier.resolve("https://"), .rejected(.malformed))
        XCTAssertEqual(classifier.resolve("https:///chi-co-duong-dan"), .rejected(.malformed))
        XCTAssertEqual(classifier.resolve("apple.com\u{0}evil"), .rejected(.malformed))
    }

    func testInternalSchemeIsOnlyAllowedWhenEnabled() {
        let input = "duobrowse-test://local/page1"
        XCTAssertEqual(classifier.resolve(input), .rejected(.unsupportedScheme("duobrowse-test")))
        var testing = AddressClassifier()
        testing.internalSchemes = ["duobrowse-test"]
        XCTAssertEqual(testing.resolve(input), .website(URL(string: input)!))
        XCTAssertEqual(testing.evaluateWebNavigation(to: URL(string: input)), .allow)
        XCTAssertEqual(classifier.evaluateWebNavigation(to: URL(string: input)),
                       .block(.unsupportedScheme("duobrowse-test")))
    }

    // MARK: Điều hướng từ web

    func testMainFrameNavigationPolicy() {
        func verdict(_ string: String) -> WebNavigationVerdict {
            classifier.evaluateWebNavigation(to: URL(string: string))
        }
        XCTAssertEqual(verdict("https://vi.wikipedia.org/wiki/Hu%E1%BA%BF"), .allow)
        XCTAssertEqual(verdict("about:blank"), .allow)
        XCTAssertEqual(verdict("http://example.com/x"),
                       .block(.insecureHTTP(secureAlternative: URL(string: "https://example.com/x"))))
        XCTAssertEqual(verdict("javascript:void(0)"), .block(.blockedScheme("javascript")))
        XCTAssertEqual(verdict("data:text/html,hi"), .block(.blockedScheme("data")))
        XCTAssertEqual(verdict("file:///tmp/x.html"), .block(.blockedScheme("file")))
        XCTAssertEqual(verdict("about:settings"), .block(.blockedScheme("about")))
        XCTAssertEqual(verdict("tel:123"), .block(.unsupportedScheme("tel")))
        XCTAssertEqual(verdict("itms-apps://apps.apple.com/app/id1"), .block(.unsupportedScheme("itms-apps")))
        XCTAssertEqual(verdict("https://user:pw@example.com"), .block(.containsCredentials))
        XCTAssertEqual(classifier.evaluateWebNavigation(to: nil), .block(.malformed))
    }
}

final class PageIssueTests: XCTestCase {
    private let url = URL(string: "https://example.com/trang")!

    func testUserCancelAndAppPolicyCancelAreNotReported() {
        XCTAssertNil(PageIssue.navigationFailure(URLError(.cancelled), wasFormSubmission: false))
        XCTAssertNil(PageIssue.navigationFailure(NSError(domain: "WebKitErrorDomain", code: 102),
                                                 wasFormSubmission: false))
    }

    func testOfflineErrorOffersRetryOnlyForNonFormNavigation() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet,
                            userInfo: [NSURLErrorFailingURLErrorKey: url])
        let issue = PageIssue.navigationFailure(error, wasFormSubmission: false)
        XCTAssertEqual(issue?.title, "Không có kết nối mạng")
        XCTAssertEqual(issue?.action, .retry(url))
        // Không bao giờ tự gửi lại POST.
        XCTAssertNil(PageIssue.navigationFailure(error, wasFormSubmission: true)?.action)
    }

    func testHostAndSecurityErrors() {
        let host = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost,
                           userInfo: [NSURLErrorFailingURLErrorKey: url])
        XCTAssertEqual(PageIssue.navigationFailure(host, wasFormSubmission: false)?.title, "Không tìm thấy máy chủ")
        let tls = NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted)
        XCTAssertEqual(PageIssue.navigationFailure(tls, wasFormSubmission: false)?.title, "Kết nối bảo mật thất bại")
    }

    func testRejectionAndTerminationIssues() {
        let alternative = URL(string: "https://example.com")!
        XCTAssertEqual(PageIssue.rejected(.insecureHTTP(secureAlternative: alternative)).action,
                       .openSecureAlternative(alternative))
        XCTAssertNil(PageIssue.rejected(.blockedScheme("javascript")).action)
        let url = URL(string: "https://developer.apple.com/documentation/")!
        XCTAssertEqual(PageIssue.processTerminated(lastURL: url).action, .retry(url))
        XCTAssertNil(PageIssue.processTerminated(lastURL: nil).action)
        XCTAssertEqual(PageIssue.popupBlocked(externalURL: url).action, .openExternally(url))
    }

    func testDisplayAddressShowsRealHost() {
        XCTAssertEqual(BrowserState.displayAddress(for: URL(string: "https://vi.wikipedia.org/wiki/Hu%E1%BA%BF")),
                       "vi.wikipedia.org")
        XCTAssertEqual(BrowserState.displayAddress(for: URL(string: "duobrowse-test://local/page2")), "local/page2")
        XCTAssertNil(BrowserState.displayAddress(for: nil))
    }
}
