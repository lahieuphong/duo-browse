import XCTest

/// Truy cập các phần tử của màn hình hai khung qua accessibilityIdentifier.
/// Mọi bước chờ đều là chờ theo điều kiện, không có sleep cố định.
@MainActor
struct BrowserScreen {
    let app: XCUIApplication

    static func launch() -> BrowserScreen {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-DuoBrowseUITesting"]
        app.launch()
        let screen = BrowserScreen(app: app)
        XCTAssertTrue(screen.button("more.A").waitForExistence(timeout: 15), "App chưa hiện hai khung")
        return screen
    }

    // MARK: Phần tử

    func webView(_ pane: String) -> XCUIElement { app.webViews["webView.\(pane)"] }
    func button(_ identifier: String) -> XCUIElement { app.buttons[identifier] }
    func address(_ pane: String) -> XCUIElement { app.textFields["address.\(pane)"] }
    func pageInput(_ pane: String) -> XCUIElement { webView(pane).textFields.firstMatch }
    func bannerTitle(_ pane: String) -> XCUIElement { app.staticTexts["banner.title.\(pane)"] }
    var divider: XCUIElement { app.descendants(matching: .any).matching(identifier: "divider").firstMatch }
    var keyboard: XCUIElement { app.keyboards.firstMatch }
    /// Nút Xong/Done trên thanh phụ kiện biểu mẫu của WebKit (tên theo ngôn ngữ hệ thống).
    var keyboardDoneButton: XCUIElement {
        app.toolbars.buttons.matching(NSPredicate(format: "label IN %@", ["Xong", "Done"])).firstMatch
    }

    func heading(_ text: String, in pane: String) -> XCUIElement {
        webView(pane).staticTexts[text].firstMatch
    }

    // MARK: Thao tác

    func open(testPage page: Int, in pane: String, file: StaticString = #filePath, line: UInt = #line) {
        let shortcut = button("shortcut.test\(page).\(pane)")
        XCTAssertTrue(shortcut.waitForExistence(timeout: 10), "Thiếu lối tắt trang thử nghiệm", file: file, line: line)
        shortcut.tap()
        _ = documentCode(in: pane, page: page, file: file, line: line)
    }

    /// Mã `DOC-P<trang>-XXXXXXXX` do trang tạo mỗi lần tài liệu được tải mới.
    func documentCode(in pane: String, page: Int, file: StaticString = #filePath, line: UInt = #line) -> String {
        let predicate = NSPredicate(format: "label MATCHES %@", "DOC-P\(page)-[0-9A-F]{8}")
        let element = webView(pane).staticTexts.matching(predicate).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 15),
                      "Không thấy mã tài liệu trang \(page) ở khung \(pane)", file: file, line: line)
        return element.label
    }

    func menu(_ pane: String, choose title: String, file: StaticString = #filePath, line: UInt = #line) {
        button("more.\(pane)").tap()
        let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Menu không có “\(title)”", file: file, line: line)
        item.tap()
    }

    /// Chạm ô địa chỉ và chờ tới khi ô thật sự nhận bàn phím (nút Hủy chỉ hiện khi đang sửa).
    /// Ngay sau khi app khởi động, lần chạm đầu có thể chưa được nhận, nên thử lại đúng một lần.
    func beginEditingAddress(_ pane: String, file: StaticString = #filePath, line: UInt = #line) {
        let cancel = button("cancel.\(pane)")
        for _ in 0..<2 where !cancel.exists {
            address(pane).tap()
            _ = cancel.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(cancel.exists, "Ô địa chỉ khung \(pane) chưa vào chế độ sửa", file: file, line: line)
    }

    func dragDivider(by offset: CGFloat) {
        let start = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let isVertical = webView("A").exists && webView("B").exists
            ? abs(webView("A").frame.minX - webView("B").frame.minX) < 1
            : true
        let end = start.withOffset(isVertical ? CGVector(dx: 0, dy: offset) : CGVector(dx: offset, dy: 0))
        start.press(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    func typeInPageInput(_ pane: String, text: String, file: StaticString = #filePath, line: UInt = #line) {
        let input = pageInput(pane)
        XCTAssertTrue(input.waitForExistence(timeout: 10), file: file, line: line)
        input.tap()
        waitUntil("ô nhập ở khung \(pane) chưa nhận bàn phím", file: file, line: line) {
            keyboard.exists || keyboardDoneButton.exists
        }
        input.typeText(text)
    }

    /// Đóng bàn phím bằng nút Xong/Done của thanh phụ kiện biểu mẫu WebKit.
    func dismissWebKeyboard(file: StaticString = #filePath, line: UInt = #line) {
        let done = keyboardDoneButton
        XCTAssertTrue(done.waitForExistence(timeout: 5), "Không thấy nút Xong/Done", file: file, line: line)
        done.tap()
        waitUntil("bàn phím chưa đóng", file: file, line: line) { !done.exists && !keyboard.exists }
    }

    func waitUntil(
        timeout: TimeInterval = 10, _ message: String,
        file: StaticString = #filePath, line: UInt = #line,
        _ condition: () -> Bool
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("Hết thời gian chờ: \(message)", file: file, line: line)
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }

    /// Tỉ lệ của khung A trên tổng chiều cao hai khung (mỗi khung = hàng điều khiển + web).
    func shareOfA(headerHeight: CGFloat = 44) -> CGFloat {
        let a = webView("A").frame.height + headerHeight
        let b = webView("B").frame.height + headerHeight
        return a / (a + b)
    }

    func isAOnTop() -> Bool { webView("A").frame.minY < webView("B").frame.minY }
}
