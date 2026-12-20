import XCTest
@testable import DuoBrowse

final class SplitLayoutTests: XCTestCase {
    /// Vùng chứa dọc tiêu biểu (đã trừ safe area); các số không gắn với một thiết bị cụ thể.
    private let portrait = CGRect(x: 0, y: 0, width: 440, height: 812)
    private let landscape = CGRect(x: 0, y: 0, width: 838, height: 409)

    private func layout(
        _ arrangement: SplitArrangement,
        bounds: CGRect? = nil,
        axis: SplitAxis = .vertical,
        keyboard: KeyboardContext? = nil
    ) -> SplitLayoutResult {
        SplitLayoutEngine.layout(SplitLayoutInput(
            bounds: bounds ?? portrait, axis: axis, arrangement: arrangement, keyboard: keyboard
        ))
    }

    private func layout(_ state: SplitScreenState, bounds: CGRect) -> SplitLayoutResult {
        layout(state.arrangement, bounds: bounds, keyboard: state.keyboard)
    }

    // MARK: Chia và giới hạn

    func testBalancedSplitUsesSpaceAfterDivider() {
        let result = layout(SplitArrangement())
        XCTAssertEqual(result.first.frame, CGRect(x: 0, y: 0, width: 440, height: 400))
        XCTAssertEqual(result.divider, CGRect(x: 0, y: 400, width: 440, height: 12))
        XCTAssertEqual(result.second.frame, CGRect(x: 0, y: 412, width: 440, height: 400))
        XCTAssertEqual(result.appliedFirstFraction, 0.5, accuracy: 0.001)
    }

    func testUserRatioIsClampedBetween25And75Percent() {
        XCTAssertEqual(SplitRatio.clamped(0.1), 0.25)
        XCTAssertEqual(SplitRatio.clamped(0.9), 0.75)
        XCTAssertEqual(SplitRatio.clamped(.nan), 0.5)
        XCTAssertEqual(SplitRatio.clamped(.infinity), 0.5)

        var arrangement = SplitArrangement()
        arrangement.setFirstFraction(0.05)
        XCTAssertEqual(arrangement.firstFraction, 0.25)
        XCTAssertEqual(layout(SplitArrangement(firstFraction: 0.95)).first.frame.height, 600)
        XCTAssertEqual(layout(SplitArrangement(firstFraction: 0.01)).first.frame.height, 200)
    }

    func testDividerPositionMapsToClampedFraction() {
        let metrics = SplitLayoutMetrics()
        XCTAssertEqual(SplitLayoutEngine.firstFraction(forDividerCenter: 406, in: portrait, axis: .vertical,
                                                       metrics: metrics), 0.5, accuracy: 0.001)
        XCTAssertEqual(SplitLayoutEngine.firstFraction(forDividerCenter: 0, in: portrait, axis: .vertical,
                                                       metrics: metrics), 0.25, accuracy: 0.001)
        XCTAssertEqual(SplitLayoutEngine.firstFraction(forDividerCenter: 812, in: portrait, axis: .vertical,
                                                       metrics: metrics), 0.75, accuracy: 0.001)
    }

    func testSmallContainerKeepsUsefulMinimumWithoutNegativeFrames() {
        // 400 pt dùng được: mỗi khung cần ≥150 pt nên khoảng cho phép hẹp lại còn 37,5–62,5%.
        let medium = CGRect(x: 0, y: 0, width: 440, height: 412)
        let narrowed = layout(SplitArrangement(firstFraction: 0.25), bounds: medium)
        XCTAssertEqual(narrowed.first.frame.height, 150)
        XCTAssertEqual(narrowed.second.frame.height, 250)

        // Quá nhỏ cho cả hai: chia đều, không có khung âm.
        let tiny = CGRect(x: 0, y: 0, width: 440, height: 250)
        let result = layout(SplitArrangement(firstFraction: 0.25), bounds: tiny)
        XCTAssertEqual(result.appliedFirstFraction, 0.5, accuracy: 0.01)
        XCTAssertEqual(result.first.frame.height + result.second.frame.height + 12, 250)
        XCTAssertGreaterThanOrEqual(result.second.frame.height, 0)

        let empty = layout(SplitArrangement(), bounds: .zero)
        XCTAssertEqual(empty.first.frame.height, 0)
        XCTAssertEqual(empty.second.frame.height, 0)
    }

    func testHorizontalAxisSplitsLeftAndRight() {
        let result = layout(SplitArrangement(), bounds: landscape, axis: .horizontal)
        XCTAssertEqual(result.first.frame, CGRect(x: 0, y: 0, width: 413, height: 409))
        XCTAssertEqual(result.divider, CGRect(x: 413, y: 0, width: 12, height: 409))
        XCTAssertEqual(result.second.frame, CGRect(x: 425, y: 0, width: 413, height: 409))
    }

    func testAxisFollowsWindowSizeNotKeyboardArea() {
        XCTAssertEqual(SplitAxis(windowSize: CGSize(width: 440, height: 956)), .vertical)
        XCTAssertEqual(SplitAxis(windowSize: CGSize(width: 956, height: 440)), .horizontal)
    }

    // MARK: Đổi chỗ và phóng to

    func testSwapMovesEachSessionWithItsShare() {
        var arrangement = SplitArrangement(first: .a, firstFraction: 0.3)
        let before = layout(arrangement)
        let heightA = before.layout(for: .a, in: arrangement).frame.height

        arrangement.swapPositions()
        XCTAssertEqual(arrangement.first, .b)
        let after = layout(arrangement)
        let frameA = after.layout(for: .a, in: arrangement).frame
        let frameB = after.layout(for: .b, in: arrangement).frame
        XCTAssertEqual(frameA.height, heightA)
        XCTAssertGreaterThan(frameA.minY, frameB.minY, "A phải xuống dưới sau khi đổi chỗ")

        arrangement.swapPositions()
        XCTAssertEqual(layout(arrangement), before)
    }

    func testTwentyDragAndSwapCyclesStayWithinBounds() {
        var state = SplitScreenState(arrangement: SplitArrangement())
        for index in 0..<20 {
            state.dragDivider(toFirstFraction: index.isMultiple(of: 2) ? 0.1 : 0.9)
            state.swapPositions()
            let result = layout(state, bounds: portrait)
            XCTAssertGreaterThanOrEqual(result.appliedFirstFraction, 0.25 - 0.001)
            XCTAssertLessThanOrEqual(result.appliedFirstFraction, 0.75 + 0.001)
            XCTAssertEqual(result.first.frame.height + result.second.frame.height + 12, portrait.height)
        }
        XCTAssertEqual(state.arrangement.first, .a, "Số lần đổi chỗ chẵn phải đưa A về vị trí đầu")
    }

    func testMaximizeHidesOtherPaneAndRestoresSplit() {
        var arrangement = SplitArrangement(first: .a, firstFraction: 0.4)
        let split = layout(arrangement)
        arrangement.toggleMaximize(.b)
        let maximized = layout(arrangement)
        XCTAssertEqual(maximized.layout(for: .b, in: arrangement), PaneLayout(frame: portrait, presentation: .full))
        XCTAssertEqual(maximized.layout(for: .a, in: arrangement).presentation, .hidden)
        XCTAssertNil(maximized.divider)

        arrangement.toggleMaximize(.b)
        XCTAssertEqual(layout(arrangement), split)
    }

    func testEqualizeClearsMaximizeAndTemporaryRatio() {
        var state = SplitScreenState(arrangement: SplitArrangement(first: .b, firstFraction: 0.7, maximized: .a))
        state.keyboardDidAppear(focused: .a)
        state.dragDivider(toFirstFraction: 0.3)
        state.equalize()
        XCTAssertNil(state.arrangement.maximized)
        XCTAssertEqual(state.arrangement.firstFraction, 0.5)
        XCTAssertNil(state.keyboard?.temporaryFirstFraction)
    }

    // MARK: Bàn phím

    func testKeyboardTemporarilyGrowsFocusedPane() {
        let typingBounds = CGRect(x: 0, y: 0, width: 440, height: 490)
        let result = layout(SplitArrangement(), bounds: typingBounds, keyboard: KeyboardContext(focused: .b))
        XCTAssertEqual(result.second.frame.height, 280)
        XCTAssertEqual(result.first.frame.height, 198)
        XCTAssertEqual(result.first.presentation, .full)
        XCTAssertEqual(result.second.presentation, .full)
    }

    func testKeyboardCollapsesOtherPaneToIdentificationRowWhenShort() {
        let typingBounds = CGRect(x: 0, y: 0, width: 375, height: 380)
        let result = layout(SplitArrangement(), bounds: typingBounds, keyboard: KeyboardContext(focused: .b))
        XCTAssertEqual(result.first.presentation, .compact)
        XCTAssertEqual(result.first.frame.height, 44)
        XCTAssertEqual(result.second.frame.height, 324)

        let focusedTop = layout(SplitArrangement(), bounds: typingBounds, keyboard: KeyboardContext(focused: .a))
        XCTAssertEqual(focusedTop.second.presentation, .compact)
        XCTAssertEqual(focusedTop.first.frame.height, 324)
    }

    func testKeyboardLeavesLayoutAloneWhenFocusedPaneIsLargeEnough() {
        let typingBounds = CGRect(x: 0, y: 0, width: 440, height: 490)
        let arrangement = SplitArrangement(first: .a, firstFraction: 0.25)
        XCTAssertEqual(layout(arrangement, bounds: typingBounds, keyboard: KeyboardContext(focused: .b)),
                       layout(arrangement, bounds: typingBounds))
    }

    func testLandscapeKeyboardKeepsUserRatio() {
        let arrangement = SplitArrangement(first: .a, firstFraction: 0.3)
        let short = CGRect(x: 0, y: 0, width: 838, height: 180)
        XCTAssertEqual(layout(arrangement, bounds: short, axis: .horizontal, keyboard: KeyboardContext(focused: .b)),
                       layout(arrangement, bounds: short, axis: .horizontal))
    }

    func testLayoutAndSavedRatioAreRestoredAfterKeyboard() {
        var state = SplitScreenState(arrangement: SplitArrangement(first: .a, firstFraction: 0.7))
        let before = layout(state, bounds: portrait)
        let typingBounds = CGRect(x: 0, y: 0, width: 440, height: 490)

        state.keyboardDidAppear(focused: .b)
        XCTAssertEqual(layout(state, bounds: typingBounds).second.frame.height, 280)

        // Kéo thanh chia khi bàn phím mở chỉ tạo tỉ lệ tạm.
        state.dragDivider(toFirstFraction: 0.4)
        XCTAssertEqual(state.keyboard?.temporaryFirstFraction, 0.4)
        XCTAssertEqual(state.persistedLayout, LayoutSettings(first: .a, firstFraction: 0.7))

        state.keyboardDidDisappear()
        XCTAssertNil(state.keyboard)
        XCTAssertEqual(layout(state, bounds: portrait), before)
        XCTAssertEqual(state.persistedLayout, LayoutSettings(first: .a, firstFraction: 0.7))
    }

    func testDraggingWithoutKeyboardUpdatesSavedRatio() {
        var state = SplitScreenState(arrangement: SplitArrangement())
        state.dragDivider(toFirstFraction: 0.62)
        XCTAssertEqual(state.persistedLayout, LayoutSettings(first: .a, firstFraction: 0.62))
    }
}
