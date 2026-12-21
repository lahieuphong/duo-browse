import XCTest

/// QA05 ở mức giao diện. Chạy riêng, không nằm trong bộ hồi quy hằng ngày: `TEST_RUNNER_DUOBROWSE_PERF=1`.
///
/// Thời gian của cả bài XCUITest không phải độ trễ thao tác: độ trễ kéo lấy từ signpost “DividerFollow”
/// (`XCTOSSignpostMetric`), kèm CPU và bộ nhớ của riêng tiến trình app. Hai bài đo chỉ dùng trang bắt đầu
/// nên chạy được cả bản Release (bản Release bỏ qua mọi cờ kiểm thử, không phục vụ trang thử).
@MainActor
final class QA05UITests: XCTestCase {
    private static let subsystem = "io.github.lahieuphong.DuoBrowse"

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DUOBROWSE_PERF"] == "1",
                          "Nhóm đo dài: chạy với TEST_RUNNER_DUOBROWSE_PERF=1")
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func options(_ iterations: Int) -> XCTMeasureOptions {
        let options = XCTMeasureOptions()
        options.iterationCount = iterations
        return options
    }

    /// Kéo tâm thanh chia tới tọa độ dọc `y` (điểm, theo cửa sổ), giữ một nhịp để không có quán tính.
    private func dragDivider(_ screen: BrowserScreen, toY y: CGFloat) {
        let divider = screen.divider
        let origin = screen.app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        let start = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = origin.withOffset(CGVector(dx: divider.frame.midX, dy: y))
        start.press(forDuration: 0.2, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.1)
    }

    /// Một chu kỳ 25% → 75% → 50% (vượt quá 25/75% để chạm phần bị kẹp; 50% lấy giữa hai đầu đã đo).
    private func dragCycle(_ screen: BrowserScreen) {
        let height = screen.app.windows.firstMatch.frame.height
        dragDivider(screen, toY: height * 0.12)
        screen.waitForFirstPercent(25...25, "chưa tới 25%")
        let top = screen.divider.frame.midY
        dragDivider(screen, toY: height * 0.9)
        screen.waitForFirstPercent(75...75, "chưa tới 75%")
        let bottom = screen.divider.frame.midY
        dragDivider(screen, toY: (top + bottom) / 2)
        screen.waitForFirstPercent(48...52, "chưa về giữa")
    }

    // MARK: Đo (Debug và Release)

    func testLaunchMetric() {
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options(5)) {
            let app = XCUIApplication()
            app.launchArguments += ["-DuoBrowseUITesting"]
            app.launch()
        }
    }

    /// QA05-03 (đo): 5 lượt × 4 chu kỳ = 20 chu kỳ kéo trên trang bắt đầu.
    func testDividerDragMetrics() {
        let screen = BrowserScreen.launch()
        let app = screen.app
        var metrics: [any XCTMetric] = [
            XCTOSSignpostMetric(subsystem: Self.subsystem, category: "PointsOfInterest", name: "DividerFollow"),
            XCTOSSignpostMetric(subsystem: Self.subsystem, category: "PointsOfInterest", name: "LayoutPass"),
            XCTCPUMetric(application: app),
            XCTMemoryMetric(application: app),
            XCTClockMetric(),
        ]
        if #available(iOS 26.0, *) {
            metrics.append(XCTHitchMetric(application: app))
        }
        measure(metrics: metrics, options: options(5)) {
            for _ in 0..<4 { dragCycle(screen) }
        }
    }

    /// QA05-04: 6 tab trống mở qua giao diện. Mỗi mốc giữ 6 giây để công cụ ngoài (`footprint`) lấy mẫu các
    /// tiến trình WebContent; chạy được cả bản Release (web view không bật kiểm tra từ xa).
    func testEmptyTabsMemoryWindows() {
        let screen = BrowserScreen.launch()
        func mark(_ stage: String) {
            print("PERF|qa05-04ui|round=1|stage=\(stage)|t=\(String(format: "%.3f", Date().timeIntervalSince1970))|window=6")
            RunLoop.current.run(until: Date().addingTimeInterval(6))
        }
        mark("start")
        for index in 0..<6 {
            let pane = index.isMultiple(of: 2) ? "A" : "B"
            screen.openTabList(pane)
            screen.button("tabs.new.\(pane)").tap()
            screen.waitUntil("danh sách tab chưa đóng") { !screen.tabList(pane).exists }
        }
        mark("empty6")
    }

    // MARK: Chức năng (Debug, trang thử cục bộ)

    /// QA05-03: 20 chu kỳ kéo xen đổi chỗ, phóng to, xoay và bàn phím. Mã tài liệu, bản nháp và vị trí đọc
    /// không đổi, không trang nào bị tải lại.
    func testTwentyDragCyclesWithSwapMaximizeRotateAndKeyboardKeepPages() throws {
        let screen = BrowserScreen.launch()
        screen.open(testPage: 1, in: "A")
        screen.open(testPage: 2, in: "B")
        let codeA = screen.documentCode(in: "A", page: 1)
        let codeB = screen.documentCode(in: "B", page: 2)
        let draft = "nhap-qa05"
        screen.typeInPageInput("B", text: draft)
        screen.dismissWebKeyboard()
        let topA = screen.heading("Trang thử nghiệm 1", in: "A")
        XCTAssertTrue(topA.waitForExistence(timeout: 5))
        for _ in 0..<3 { screen.webView("A").swipeUp(velocity: .slow) }
        screen.waitUntil("A chưa cuộn khỏi đầu bài") { !topA.isHittable }

        for cycle in 1...20 {
            screen.dragDivider(toFirstFraction: 0.2)
            screen.waitForFirstPercent(25...25, "chu kỳ \(cycle): chưa tới 25%")
            screen.dragDivider(toFirstFraction: 0.8)
            screen.waitForFirstPercent(75...75, "chu kỳ \(cycle): chưa tới 75%")
            screen.dragDivider(toFirstFraction: 0.5)
            screen.waitForFirstPercent(48...52, "chu kỳ \(cycle): chưa về giữa")
            switch cycle % 5 {
            case 1:
                let wasAOnTop = screen.isAOnTop()
                screen.menu("A", choose: "Đổi chỗ")
                screen.waitUntil("chu kỳ \(cycle): chưa đổi chỗ") { screen.isAOnTop() != wasAOnTop }
            case 2:
                screen.menu("B", choose: "Phóng to")
                screen.waitUntil("chu kỳ \(cycle): B chưa phóng to") { !screen.divider.exists }
                screen.button("restore.B").tap()
                screen.waitUntil("chu kỳ \(cycle): chưa chia lại") { screen.divider.exists }
            case 3:
                XCUIDevice.shared.orientation = .landscapeLeft
                screen.waitUntil("chu kỳ \(cycle): chưa xoay ngang") { !screen.isVertical }
                XCUIDevice.shared.orientation = .portrait
                screen.waitUntil("chu kỳ \(cycle): chưa xoay dọc") { screen.isVertical }
            case 4:
                screen.beginEditingAddress("A")
                screen.button("cancel.A").tap()
                screen.waitUntil("chu kỳ \(cycle): bàn phím chưa đóng") { !screen.button("cancel.A").exists }
            default:
                break
            }
        }

        XCTAssertEqual(screen.documentCode(in: "A", page: 1), codeA, "A bị tải lại")
        XCTAssertEqual(screen.documentCode(in: "B", page: 2), codeB, "B bị tải lại")
        XCTAssertEqual(screen.pageInput("B").value as? String, draft, "Mất bản nháp của B")
        XCTAssertFalse(topA.isHittable, "Vị trí đọc của A bị đưa về đầu trang")
    }
}
