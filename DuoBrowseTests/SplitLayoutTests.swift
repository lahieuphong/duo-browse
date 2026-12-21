import XCTest
@testable import DuoBrowse

final class SplitLayoutTests: XCTestCase {
    /// Vùng chứa dọc tiêu biểu (đã trừ safe area); các số không gắn với một thiết bị cụ thể.
    private let portrait = CGRect(x: 0, y: 0, width: 440, height: 812)
    private let landscape = CGRect(x: 0, y: 0, width: 838, height: 409)
    /// Vùng chứa dọc khi bàn phím mở (đáy vùng chứa = mép trên bàn phím).
    private let typing = CGRect(x: 0, y: 0, width: 440, height: 490)

    private func layout(
        _ arrangement: SplitArrangement,
        bounds: CGRect? = nil,
        axis: SplitAxis = .vertical,
        keyboard: KeyboardContext? = nil,
        restingLength: CGFloat? = nil
    ) -> SplitLayoutResult {
        SplitLayoutEngine.layout(SplitLayoutInput(
            bounds: bounds ?? portrait, axis: axis, arrangement: arrangement, keyboard: keyboard,
            restingLength: restingLength
        ))
    }

    private func layout(_ state: SplitScreenState, bounds: CGRect, restingLength: CGFloat? = nil) -> SplitLayoutResult {
        layout(state.arrangement, bounds: bounds, keyboard: state.keyboard, restingLength: restingLength)
    }

    // MARK: Chia và giới hạn

    func testBalancedSplitUsesSpaceAfterDivider() {
        let result = layout(SplitArrangement())
        XCTAssertEqual(result.first.frame, CGRect(x: 0, y: 0, width: 440, height: 402))
        XCTAssertEqual(result.divider, CGRect(x: 0, y: 402, width: 440, height: 8))
        XCTAssertEqual(result.second.frame, CGRect(x: 0, y: 410, width: 440, height: 402))
        XCTAssertEqual(result.appliedFirstFraction, 0.5, accuracy: 0.001)
    }

    /// Kéo thanh chia bỏ qua bước cho kết quả y hệt bố cục đang hiển thị. Điều đó an toàn vì độ dài được làm
    /// tròn tới điểm và tỉ lệ áp dụng suy ra từ chính độ dài ấy: cùng kết quả nghĩa là cùng frame và cùng phần trăm.
    func testSubPointAndClampedDragStepsGiveIdenticalLayouts() {
        let base = layout(SplitArrangement(firstFraction: 0.5))
        XCTAssertEqual(layout(SplitArrangement(firstFraction: 0.5 + 0.3 / 804)), base, "Bước 0,3 pt")
        XCTAssertEqual(layout(SplitArrangement(firstFraction: 0.2)), layout(SplitArrangement(firstFraction: 0.25)))
        XCTAssertEqual(layout(SplitArrangement(firstFraction: 0.8)), layout(SplitArrangement(firstFraction: 0.75)))
        XCTAssertNotEqual(layout(SplitArrangement(firstFraction: 0.5 + 1.5 / 804)), base, "Bước 1,5 pt")
    }

    func testUserRatioIsClampedBetween25And75Percent() {
        XCTAssertEqual(SplitRatio.clamped(0.1), 0.25)
        XCTAssertEqual(SplitRatio.clamped(0.9), 0.75)
        XCTAssertEqual(SplitRatio.clamped(.nan), 0.5)
        XCTAssertEqual(SplitRatio.clamped(.infinity), 0.5)

        var arrangement = SplitArrangement()
        arrangement.setFirstFraction(0.05)
        XCTAssertEqual(arrangement.firstFraction, 0.25)
        XCTAssertEqual(layout(SplitArrangement(firstFraction: 0.95)).first.frame.height, 603)
        XCTAssertEqual(layout(SplitArrangement(firstFraction: 0.01)).first.frame.height, 201)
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
        // 400 pt dùng được: mỗi khung cần ≥156 pt nên khoảng cho phép hẹp lại còn 39–61%.
        let medium = CGRect(x: 0, y: 0, width: 440, height: 408)
        let narrowed = layout(SplitArrangement(firstFraction: 0.25), bounds: medium)
        XCTAssertEqual(narrowed.first.frame.height, 156)
        XCTAssertEqual(narrowed.second.frame.height, 244)

        // Quá nhỏ cho cả hai: chia đều, không có khung âm.
        let tiny = CGRect(x: 0, y: 0, width: 440, height: 250)
        let result = layout(SplitArrangement(firstFraction: 0.25), bounds: tiny)
        XCTAssertEqual(result.appliedFirstFraction, 0.5, accuracy: 0.01)
        XCTAssertEqual(result.first.frame.height + result.second.frame.height + 8, 250)
        XCTAssertGreaterThanOrEqual(result.second.frame.height, 0)

        let empty = layout(SplitArrangement(), bounds: .zero)
        XCTAssertEqual(empty.first.frame.height, 0)
        XCTAssertEqual(empty.second.frame.height, 0)
    }

    func testHorizontalAxisSplitsLeftAndRight() {
        let result = layout(SplitArrangement(), bounds: landscape, axis: .horizontal)
        XCTAssertEqual(result.first.frame, CGRect(x: 0, y: 0, width: 415, height: 409))
        XCTAssertEqual(result.divider, CGRect(x: 415, y: 0, width: 8, height: 409))
        XCTAssertEqual(result.second.frame, CGRect(x: 423, y: 0, width: 415, height: 409))
    }

    func testAxisFollowsWindowSizeNotKeyboardArea() {
        XCTAssertEqual(SplitAxis(windowSize: CGSize(width: 440, height: 956)), .vertical)
        XCTAssertEqual(SplitAxis(windowSize: CGSize(width: 956, height: 440)), .horizontal)
    }

    // MARK: Tỉ lệ hiển thị và căn giữa

    func testRatioLabelFollowsVisualOrderAndAlwaysSumsTo100() {
        XCTAssertEqual(SplitRatio.label(firstFraction: 0.35), "35/65")
        XCTAssertEqual(SplitRatio.label(firstFraction: 0.5), "50/50")
        XCTAssertEqual(SplitRatio.label(firstFraction: 0.746), "75/25")
        for value in stride(from: 0.0, through: 1.0, by: 0.013) {
            let percent = SplitRatio.percentages(firstFraction: value)
            XCTAssertEqual(percent.first + percent.second, 100)
        }
        XCTAssertEqual(SplitRatio.percentages(firstFraction: .nan).first, 50)
    }

    func testReleaseWithinTwoPointsOfCenterSnapsToBalance() {
        for value in [0.48, 0.49, 0.51, 0.52] {
            var state = SplitScreenState(arrangement: SplitArrangement(firstFraction: 0.35))
            state.beginDividerDrag()
            state.dragDivider(toFirstFraction: value)
            XCTAssertTrue(state.endDividerDrag(), "\(value) phải căn về 50/50")
            XCTAssertEqual(state.arrangement.firstFraction, 0.5)
            XCTAssertFalse(state.isDraggingDivider)
        }
        for value in [0.25, 0.35, 0.47, 0.53, 0.65, 0.75] {
            var state = SplitScreenState(arrangement: SplitArrangement())
            state.beginDividerDrag()
            state.dragDivider(toFirstFraction: value)
            XCTAssertFalse(state.endDividerDrag(), "\(value) không được căn giữa")
            XCTAssertEqual(state.arrangement.firstFraction, value, accuracy: 0.0001)
        }
        // Thả đúng 50/50: không tính là một lần căn giữa (không rung lặp).
        var exact = SplitScreenState(arrangement: SplitArrangement(firstFraction: 0.4))
        exact.beginDividerDrag()
        exact.dragDivider(toFirstFraction: 0.5)
        XCTAssertFalse(exact.endDividerDrag())
    }

    func testCancelledDragRestoresLayoutBeforeDrag() {
        var state = SplitScreenState(arrangement: SplitArrangement(first: .b, firstFraction: 0.35))
        state.keyboardDidAppear(focused: .a)
        state.beginDividerDrag()
        XCTAssertTrue(state.isDraggingDivider)
        state.dragDivider(toFirstFraction: 0.7)
        XCTAssertEqual(state.keyboard?.userAdjusted, true)

        state.cancelDividerDrag()
        XCTAssertFalse(state.isDraggingDivider)
        XCTAssertEqual(state.arrangement, SplitArrangement(first: .b, firstFraction: 0.35))
        XCTAssertEqual(state.keyboard?.userAdjusted, false)
        XCTAssertEqual(state.persistedLayout, LayoutSettings(first: .b, firstFraction: 0.35))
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

    func testTwentyDragSwapMaximizeCyclesStayWithinBounds() {
        var state = SplitScreenState(arrangement: SplitArrangement())
        for index in 0..<20 {
            state.beginDividerDrag()
            state.dragDivider(toFirstFraction: index.isMultiple(of: 2) ? 0.1 : 0.9)
            state.endDividerDrag()
            state.swapPositions()
            state.toggleMaximize(index.isMultiple(of: 3) ? .a : .b)
            XCTAssertNil(layout(state, bounds: portrait).divider)
            state.toggleMaximize(index.isMultiple(of: 3) ? .a : .b)
            let result = layout(state, bounds: portrait)
            XCTAssertGreaterThanOrEqual(result.appliedFirstFraction, 0.25 - 0.001)
            XCTAssertLessThanOrEqual(result.appliedFirstFraction, 0.75 + 0.001)
            XCTAssertEqual(result.first.frame.height + result.second.frame.height + 8, portrait.height)
            XCTAssertNil(state.arrangement.maximized)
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

    func testEqualizeClearsMaximizeAndCountsAsUserChoice() {
        var state = SplitScreenState(arrangement: SplitArrangement(first: .b, firstFraction: 0.7, maximized: .a))
        state.keyboardDidAppear(focused: .a)
        state.equalize()
        XCTAssertNil(state.arrangement.maximized)
        XCTAssertEqual(state.arrangement.firstFraction, 0.5)
        XCTAssertEqual(state.keyboard?.userAdjusted, true)
        XCTAssertEqual(state.persistedLayout, LayoutSettings(first: .b, firstFraction: 0.5))
    }

    // MARK: Bàn phím

    func testWebInputInLowerPaneGrowsItWithoutChangingSavedRatio() {
        let state = SplitScreenState(arrangement: SplitArrangement(), keyboard: KeyboardContext(focused: .b))
        let result = layout(state, bounds: typing, restingLength: portrait.height)
        XCTAssertEqual(result.second.frame.height, 286)
        XCTAssertEqual(result.first.frame.height, 196)
        XCTAssertEqual(result.first.presentation, .full)
        XCTAssertEqual(result.second.presentation, .full)
        XCTAssertEqual(state.persistedLayout, LayoutSettings(first: .a, firstFraction: 0.5))
    }

    func testEditingAddressDoesNotShiftWebContent() {
        // Ô địa chỉ của khung dưới vẫn nằm trên bàn phím: không dời thanh chia, nội dung không dịch.
        let resting = layout(SplitArrangement())
        let editingLower = layout(SplitArrangement(), bounds: typing,
                                  keyboard: KeyboardContext(focused: .b, field: .address),
                                  restingLength: portrait.height)
        XCTAssertEqual(editingLower.first.frame, resting.first.frame)
        XCTAssertEqual(editingLower.second.frame.minY, resting.second.frame.minY)
        XCTAssertEqual(editingLower.second.presentation, .full)

        // Khung trên: mép trên giữ nguyên, khung dưới bị bàn phím che thu thành hàng nhận diện.
        let editingUpper = layout(SplitArrangement(), bounds: typing,
                                  keyboard: KeyboardContext(focused: .a, field: .address),
                                  restingLength: portrait.height)
        XCTAssertEqual(editingUpper.first.frame.minY, resting.first.frame.minY)
        XCTAssertGreaterThanOrEqual(editingUpper.first.frame.height, resting.first.frame.height)
        XCTAssertEqual(editingUpper.second.presentation, .compact)
        XCTAssertEqual(editingUpper.second.frame.height, 50, "Nhãn A/B của khung kia vẫn nhìn thấy")
    }

    func testKeyboardCollapsesOtherPaneToIdentificationRowWhenShort() {
        // iPhone nhỏ: không đủ chỗ cho cả trường đang gõ lẫn khung kia.
        let short = CGRect(x: 0, y: 0, width: 375, height: 380)
        let result = layout(SplitArrangement(), bounds: short, keyboard: KeyboardContext(focused: .b),
                            restingLength: 647)
        XCTAssertEqual(result.first.presentation, .compact)
        XCTAssertEqual(result.first.frame.height, 50)
        XCTAssertEqual(result.second.frame.height, 322)

        let focusedTop = layout(SplitArrangement(), bounds: short, keyboard: KeyboardContext(focused: .a),
                                restingLength: 647)
        XCTAssertEqual(focusedTop.second.presentation, .compact)
        XCTAssertEqual(focusedTop.first.frame.height, 322)
    }

    func testKeyboardKeepsRestingPositionWhenFocusedPaneHasEnoughRoom() {
        let arrangement = SplitArrangement(first: .a, firstFraction: 0.25)
        let resting = layout(arrangement)
        let result = layout(arrangement, bounds: CGRect(x: 0, y: 0, width: 440, height: 500),
                            keyboard: KeyboardContext(focused: .b), restingLength: portrait.height)
        XCTAssertEqual(result.first.frame, resting.first.frame)
        XCTAssertEqual(result.second.frame.minY, resting.second.frame.minY, "Mép trên khung đang gõ không dịch")
        XCTAssertGreaterThanOrEqual(result.second.frame.height, 286)
    }

    func testLandscapeKeyboardKeepsUserRatio() {
        let arrangement = SplitArrangement(first: .a, firstFraction: 0.3)
        let short = CGRect(x: 0, y: 0, width: 838, height: 180)
        XCTAssertEqual(layout(arrangement, bounds: short, axis: .horizontal, keyboard: KeyboardContext(focused: .b)),
                       layout(arrangement, bounds: short, axis: .horizontal))
    }

    func testMaximizedPaneStaysMaximizedWithKeyboard() {
        var state = SplitScreenState(arrangement: SplitArrangement(first: .a, firstFraction: 0.35, maximized: .b))
        state.keyboardDidAppear(focused: .b)
        let result = layout(state, bounds: typing, restingLength: portrait.height)
        XCTAssertEqual(result.layout(for: .b, in: state.arrangement), PaneLayout(frame: typing, presentation: .full))
        state.keyboardDidDisappear()
        XCTAssertEqual(state.arrangement.maximized, .b)
    }

    func testClosingKeyboardRestoresChosenLayoutAndNeverSavesAvoidance() {
        var state = SplitScreenState(arrangement: SplitArrangement(first: .a, firstFraction: 0.7))
        let before = layout(state, bounds: portrait)

        state.keyboardDidAppear(focused: .b)
        XCTAssertEqual(layout(state, bounds: typing, restingLength: portrait.height).second.frame.height, 286)
        XCTAssertEqual(state.persistedLayout, LayoutSettings(first: .a, firstFraction: 0.7))

        state.keyboardDidDisappear()
        XCTAssertNil(state.keyboard)
        XCTAssertEqual(layout(state, bounds: portrait), before)
        XCTAssertEqual(state.persistedLayout, LayoutSettings(first: .a, firstFraction: 0.7))
    }

    func testDraggingWhileTypingIsKeptAfterKeyboardCloses() {
        var state = SplitScreenState(arrangement: SplitArrangement(first: .a, firstFraction: 0.7))
        state.keyboardDidAppear(focused: .b)
        state.beginDividerDrag()
        state.dragDivider(toFirstFraction: 0.4)
        state.endDividerDrag()
        // Người dùng chủ động chọn: hiện đúng tỉ lệ đó thay vì điều chỉnh tránh bàn phím.
        let typingLayout = layout(state, bounds: typing, restingLength: portrait.height)
        XCTAssertEqual(typingLayout.appliedFirstFraction, 0.4, accuracy: 0.01)
        XCTAssertEqual(state.persistedLayout, LayoutSettings(first: .a, firstFraction: 0.4))

        state.keyboardDidDisappear()
        XCTAssertEqual(layout(state, bounds: portrait), layout(SplitArrangement(first: .a, firstFraction: 0.4)))
    }

    func testSwitchingFocusedFieldRecomputesAvoidanceWithoutTouchingChoice() {
        var state = SplitScreenState(arrangement: SplitArrangement(first: .a, firstFraction: 0.35))
        state.keyboardDidAppear(focused: .a)
        state.dragDivider(toFirstFraction: 0.6)
        XCTAssertEqual(state.keyboard?.userAdjusted, true)

        // Cùng trường: giữ lựa chọn vừa kéo.
        state.keyboardDidAppear(focused: .a)
        XCTAssertEqual(state.keyboard?.userAdjusted, true)

        // Chuyển sang ô nhập của B: bàn phím vẫn mở, tính lại vùng tránh cho B, tỉ lệ đã chọn giữ nguyên.
        state.keyboardDidAppear(focused: .b)
        XCTAssertEqual(state.keyboard, KeyboardContext(focused: .b, field: .webContent, userAdjusted: false))
        XCTAssertEqual(state.arrangement.firstFraction, 0.6, accuracy: 0.0001)
        let result = layout(state, bounds: typing, restingLength: portrait.height)
        XCTAssertGreaterThanOrEqual(result.second.frame.height, 286)
    }

    func testDraggingWithoutKeyboardUpdatesSavedRatio() {
        var state = SplitScreenState(arrangement: SplitArrangement())
        state.beginDividerDrag()
        state.dragDivider(toFirstFraction: 0.62)
        state.endDividerDrag()
        XCTAssertEqual(state.persistedLayout, LayoutSettings(first: .a, firstFraction: 0.62))
    }
}
