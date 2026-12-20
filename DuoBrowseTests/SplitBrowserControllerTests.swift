import UIKit
import XCTest
@testable import DuoBrowse

/// Kiểm tra màn hình hai khung trong app host, không cần UI test: trợ năng của thanh chia,
/// nhóm menu, tên lệnh xóa sau khi đổi chỗ và khung đang dùng. Mỗi test dùng hồ sơ và
/// cài đặt mới, dọn sạch khi kết thúc. Không tải trang nào.
@MainActor
final class SplitBrowserControllerTests: XCTestCase {
    private var window: UIWindow?

    private func makeController() throws -> (SplitBrowserViewController, UserDefaults) {
        let name = "DuoBrowseTests.controller.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let profiles = SettingsStore(defaults: defaults).profileIDs()
        addTeardownBlock { @MainActor in
            self.window?.isHidden = true
            self.window?.rootViewController = nil
            self.window = nil
            for id in SessionID.allCases {
                _ = await WebsiteDataCleaner.clear(profileID: profiles[id], attempts: 2)
            }
            UserDefaults.standard.removePersistentDomain(forName: name)
        }

        let environment = AppEnvironment(defaults: defaults, isUITesting: false, isHostedUnitTest: true)
        let controller = SplitBrowserViewController(environment: environment)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 440, height: 956)
        window.rootViewController = controller
        window.isHidden = false
        controller.view.layoutIfNeeded()
        self.window = window
        return (controller, defaults)
    }

    private func pane(_ id: SessionID, in controller: SplitBrowserViewController) throws -> PaneView {
        try XCTUnwrap(controller.view.descendants(of: PaneView.self).first { $0.session.id == id })
    }

    private func badgeValue(_ id: SessionID, in controller: SplitBrowserViewController) -> String? {
        controller.view.descendants(of: UILabel.self)
            .first { $0.accessibilityIdentifier == "badge.\(id.rawValue)" }?
            .accessibilityValue
    }

    private func perform(_ name: String, on divider: DividerView) throws {
        let action = try XCTUnwrap(divider.accessibilityCustomActions?.first { $0.name == name })
        XCTAssertEqual(action.actionHandler?(action), true)
    }

    func testVoiceOverStepsFivePercentAndSwapKeepsNamesAndRatio() throws {
        let (controller, defaults) = try makeController()
        let divider = try XCTUnwrap(controller.view.descendants(of: DividerView.self).first)
        XCTAssertEqual(divider.accessibilityValue, "Khung trên A 50%, khung dưới B 50%")
        XCTAssertTrue(divider.accessibilityTraits.contains(.adjustable))

        divider.accessibilityIncrement()
        XCTAssertEqual(divider.accessibilityValue, "Khung trên A 55%, khung dưới B 45%")
        divider.accessibilityDecrement()
        divider.accessibilityDecrement()
        XCTAssertEqual(divider.accessibilityValue, "Khung trên A 45%, khung dưới B 55%")
        XCTAssertEqual(SettingsStore(defaults: defaults).loadLayout().firstFraction, 0.45, accuracy: 0.005)

        // Quy ước 01: mỗi phiên mang phần diện tích của mình sang vị trí mới.
        try perform("Đổi chỗ hai khung", on: divider)
        XCTAssertEqual(divider.accessibilityValue, "Khung trên B 55%, khung dưới A 45%")
        XCTAssertEqual(SettingsStore(defaults: defaults).loadLayout().first, .b)

        try perform("Chia đều", on: divider)
        XCTAssertEqual(divider.accessibilityValue, "Khung trên B 50%, khung dưới A 50%")

        // Không vượt giới hạn 25–75%.
        for _ in 0..<12 { divider.accessibilityIncrement() }
        XCTAssertEqual(divider.accessibilityValue, "Khung trên B 75%, khung dưới A 25%")
    }

    func testMenuIsGroupedAndClearDataNamesTheRightProfileAfterSwap() throws {
        let (controller, _) = try makeController()
        let divider = try XCTUnwrap(controller.view.descendants(of: DividerView.self).first)
        try perform("Đổi chỗ hai khung", on: divider)

        for id in SessionID.allCases {
            let groups = controller.paneViewMenuElements(try pane(id, in: controller)).compactMap { $0 as? UIMenu }
            XCTAssertEqual(groups.count, 4, "Điều hướng, bố cục, chia sẻ, xóa dữ liệu")
            XCTAssertTrue(groups.allSatisfy { $0.options.contains(.displayInline) })
            let titles = groups.map { $0.children.compactMap { ($0 as? UIAction)?.title } }
            XCTAssertEqual(titles[0], ["Tiến"])
            XCTAssertEqual(titles[1], ["Phóng to", "Đổi chỗ", "Chia đều"])
            XCTAssertEqual(titles[2], ["Chia sẻ", "Mở liên kết bên ngoài"])
            XCTAssertEqual(titles[3], ["Xóa dữ liệu khung \(id.label)"], "Lệnh xóa ở cuối, đúng hồ sơ sau đổi chỗ")
            let clear = try XCTUnwrap(groups[3].children.first as? UIAction)
            XCTAssertTrue(clear.attributes.contains(.destructive))
        }
    }

    func testOnlyUserInteractionChangesTheActivePane() throws {
        let (controller, _) = try makeController()
        XCTAssertEqual(badgeValue(.a, in: controller), "đang chọn")
        XCTAssertNil(badgeValue(.b, in: controller))

        let paneB = try pane(.b, in: controller)
        controller.paneViewDidReceiveInteraction(paneB)
        XCTAssertEqual(badgeValue(.b, in: controller), "đang chọn")
        XCTAssertNil(badgeValue(.a, in: controller))

        // Trạng thái tải thay đổi ở khung A (tải nền, chuyển hướng) không lấy trạng thái đang dùng.
        let paneA = try pane(.a, in: controller)
        controller.browserSessionDidChangeState(paneA.session)
        XCTAssertEqual(badgeValue(.b, in: controller), "đang chọn")
    }

    func testControllerAndSessionsAreReleasedWithTheScreen() throws {
        weak var weakController: SplitBrowserViewController?
        weak var weakSession: BrowserSession?
        weak var weakPane: PaneView?
        try autoreleasepool {
            let (controller, _) = try makeController()
            weakController = controller
            let pane = try pane(.a, in: controller)
            weakPane = pane
            weakSession = pane.session
            window?.isHidden = true
            window?.rootViewController = nil
            window = nil
        }
        // UIKit có thể giải phóng cửa sổ ở vòng chạy kế tiếp: chờ theo điều kiện, tối đa 3 giây.
        let deadline = Date().addingTimeInterval(3)
        while weakController != nil || weakSession != nil, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertNil(weakController, "Màn hình hai khung bị giữ lại (vòng tham chiếu)")
        XCTAssertNil(weakPane)
        XCTAssertNil(weakSession)
    }
}

private extension UIView {
    func descendants<T: UIView>(of type: T.Type) -> [T] {
        subviews.flatMap { subview -> [T] in
            (subview as? T).map { [$0] + subview.descendants(of: type) } ?? subview.descendants(of: type)
        }
    }
}
