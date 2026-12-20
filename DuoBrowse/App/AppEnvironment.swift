import Foundation

/// Cấu hình phụ thuộc tiến trình: nơi lưu cài đặt và chế độ kiểm thử.
struct AppEnvironment {
    /// Đối số khởi chạy do UI test truyền vào. Chỉ có tác dụng ở bản DEBUG.
    static let uiTestingArgument = "-DuoBrowseUITesting"
    static let uiTestingDefaultsSuite = "io.github.lahieuphong.DuoBrowse.uitesting"

    let defaults: UserDefaults
    /// UI test: dùng hồ sơ và cài đặt riêng, phục vụ trang HTML cục bộ.
    let isUITesting: Bool
    /// App chỉ đóng vai trò host cho unit test: không tạo WKWebView với hồ sơ người dùng.
    let isHostedUnitTest: Bool

    var servesTestPages: Bool { isUITesting }

    var addressClassifier: AddressClassifier {
        var classifier = AddressClassifier()
        #if DEBUG
        if isUITesting { classifier.internalSchemes = [TestPages.scheme] }
        #endif
        return classifier
    }

    @MainActor static let current = AppEnvironment.make(
        arguments: ProcessInfo.processInfo.arguments,
        environment: ProcessInfo.processInfo.environment
    )

    static func make(arguments: [String], environment: [String: String]) -> AppEnvironment {
        let isHostedUnitTest = environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
        #if DEBUG
        if arguments.contains(uiTestingArgument), let suite = UserDefaults(suiteName: uiTestingDefaultsSuite) {
            // UUID hồ sơ thử nghiệm được giữ giữa các lần chạy (không tích tụ kho rác),
            // còn bố cục luôn bắt đầu từ A ở trên, 50/50.
            SettingsStore.resetLayout(in: suite)
            return AppEnvironment(defaults: suite, isUITesting: true, isHostedUnitTest: false)
        }
        #endif
        return AppEnvironment(defaults: .standard, isUITesting: false, isHostedUnitTest: isHostedUnitTest)
    }
}
