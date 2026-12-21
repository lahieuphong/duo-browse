import Foundation

/// Cấu hình phụ thuộc tiến trình: nơi lưu cài đặt và chế độ kiểm thử.
struct AppEnvironment {
    /// Đối số khởi chạy do UI test truyền vào. Chỉ có tác dụng ở bản DEBUG.
    static let uiTestingArgument = "-DuoBrowseUITesting"
    static let uiTestingDefaultsSuite = "io.github.lahieuphong.DuoBrowse.uitesting"
    /// Các đối số sau chỉ có tác dụng cùng `uiTestingArgument` ở bản DEBUG.
    static let keepLayoutArgument = "-DuoBrowseKeepLayout"
    static let reduceMotionArgument = "-DuoBrowseReduceMotion"
    static let darkAppearanceArgument = "-DuoBrowseDarkAppearance"
    /// Giữ dấu trang/lịch sử của lần chạy UI test trước (kiểm tra việc mở lại app).
    static let keepLibraryArgument = "-DuoBrowseKeepLibrary"

    let defaults: UserDefaults
    /// UI test: dùng hồ sơ và cài đặt riêng, phục vụ trang HTML cục bộ.
    let isUITesting: Bool
    /// App chỉ đóng vai trò host cho unit test: không tạo WKWebView với hồ sơ người dùng.
    let isHostedUnitTest: Bool
    /// UI test kiểm tra nhánh Reduce Motion mà không cần đổi cài đặt của simulator.
    var forcesReducedMotion = false
    /// UI test chụp giao diện tối (simulator không phải lúc nào cũng áp dụng giao diện hệ thống cho app).
    var forcesDarkAppearance = false
    /// Thư mục dấu trang và lịch sử (theo UUID hồ sơ). Mặc định là một thư mục tạm riêng, để môi trường
    /// tạo trong unit test không bao giờ chạm dữ liệu thật; `make` đặt thư mục Application Support.
    var libraryDirectory = FileManager.default.temporaryDirectory
        .appending(path: "DuoBrowse-\(UUID().uuidString)", directoryHint: .isDirectory)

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

    /// `Application Support/<tên>`: không đồng bộ iCloud; thư mục được loại khỏi bản sao lưu khi ghi lần đầu.
    static func applicationSupportDirectory(named name: String) -> URL {
        URL.applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory)
    }

    static func make(arguments: [String], environment: [String: String]) -> AppEnvironment {
        let isHostedUnitTest = environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
        #if DEBUG
        if arguments.contains(uiTestingArgument), let suite = UserDefaults(suiteName: uiTestingDefaultsSuite) {
            // UUID hồ sơ thử nghiệm được giữ giữa các lần chạy (không tích tụ kho rác),
            // còn bố cục bắt đầu từ A ở trên, 50/50, trừ khi test kiểm tra việc mở lại app.
            if !arguments.contains(keepLayoutArgument) {
                SettingsStore.resetLayout(in: suite)
            }
            // Dấu trang và lịch sử thử nghiệm nằm riêng, bắt đầu trống trừ khi test kiểm tra việc mở lại app.
            let library = applicationSupportDirectory(named: "DuoBrowse-UITesting")
            if !arguments.contains(keepLibraryArgument) {
                try? FileManager.default.removeItem(at: library)
            }
            var environment = AppEnvironment(defaults: suite, isUITesting: true, isHostedUnitTest: false)
            environment.forcesReducedMotion = arguments.contains(reduceMotionArgument)
            environment.forcesDarkAppearance = arguments.contains(darkAppearanceArgument)
            environment.libraryDirectory = library
            return environment
        }
        #endif
        var result = AppEnvironment(defaults: .standard, isUITesting: false, isHostedUnitTest: isHostedUnitTest)
        if !isHostedUnitTest {
            result.libraryDirectory = applicationSupportDirectory(named: "DuoBrowse")
        }
        return result
    }
}
