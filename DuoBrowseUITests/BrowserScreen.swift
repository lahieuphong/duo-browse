import XCTest

/// Truy cập các phần tử của màn hình hai khung qua accessibilityIdentifier.
/// Mọi bước chờ đều là chờ theo điều kiện, không có sleep cố định.
@MainActor
struct BrowserScreen {
    /// Chiều cao thanh công cụ (hàng 48 pt + đường tiến độ 2 pt) ở cỡ chữ mặc định.
    static let headerHeight: CGFloat = 50
    static let dividerThickness: CGFloat = 8

    let app: XCUIApplication

    /// Mở app ở chế độ kiểm thử. `keepLayout`: giữ tỉ lệ đã lưu từ lần chạy trước (kiểm tra mở lại app).
    static func launch(
        keepLayout: Bool = false, keepLibrary: Bool = false, reduceMotion: Bool = false, dark: Bool = false,
        extraArguments: [String] = []
    ) -> BrowserScreen {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-DuoBrowseUITesting"]
        if keepLayout { app.launchArguments.append("-DuoBrowseKeepLayout") }
        if keepLibrary { app.launchArguments.append("-DuoBrowseKeepLibrary") }
        if reduceMotion { app.launchArguments.append("-DuoBrowseReduceMotion") }
        if dark { app.launchArguments.append("-DuoBrowseDarkAppearance") }
        app.launchArguments += extraArguments
        app.launch()
        let screen = BrowserScreen(app: app)
        XCTAssertTrue(screen.button("more.A").waitForExistence(timeout: 15), "App chưa hiện hai khung")
        return screen
    }

    // MARK: Phần tử

    func webView(_ pane: String) -> XCUIElement { app.webViews["webView.\(pane)"] }
    func button(_ identifier: String) -> XCUIElement { app.buttons[identifier] }
    func address(_ pane: String) -> XCUIElement { app.textFields["address.\(pane)"] }
    func badge(_ pane: String) -> XCUIElement { app.staticTexts["badge.\(pane)"] }
    func progress(_ pane: String) -> XCUIElement { app.progressIndicators["progress.\(pane)"] }
    func pageInput(_ pane: String) -> XCUIElement { webView(pane).textFields.firstMatch }
    func bannerTitle(_ pane: String) -> XCUIElement { app.staticTexts["banner.title.\(pane)"] }
    var divider: XCUIElement { app.descendants(matching: .any).matching(identifier: "divider").firstMatch }
    var keyboard: XCUIElement { app.keyboards.firstMatch }
    /// Nút Xong/Done trên thanh phụ kiện biểu mẫu của WebKit (tên theo ngôn ngữ hệ thống).
    /// Sau khi con trỏ chuyển từ web view này sang web view kia, thanh phụ kiện cũ có thể còn trong
    /// cây trợ năng nhưng không nhìn thấy, nên ưu tiên nút đang chạm được.
    var keyboardDoneButton: XCUIElement {
        let candidates = doneButtonCandidates
        return candidates.allElementsBoundByIndex.first { $0.isHittable } ?? candidates.firstMatch
    }

    /// Có nút Xong/Done đang nhìn thấy (bàn phím của trang web đang mở).
    var hasVisibleKeyboardDoneButton: Bool {
        doneButtonCandidates.allElementsBoundByIndex.contains { $0.isHittable }
    }

    private var doneButtonCandidates: XCUIElementQuery {
        app.toolbars.buttons.matching(NSPredicate(format: "label IN %@", ["Xong", "Done"]))
    }

    func heading(_ text: String, in pane: String) -> XCUIElement {
        webView(pane).staticTexts[text].firstMatch
    }

    func link(_ text: String, in pane: String) -> XCUIElement {
        webView(pane).links[text].firstMatch
    }

    /// Nhãn A/B của khung vừa nhận tương tác có giá trị trợ năng “đang chọn”.
    func isActive(_ pane: String) -> Bool { (badge(pane).value as? String) == "đang chọn" }

    // MARK: Thao tác

    /// Mở trang thử nghiệm bằng lối tắt. Đây là bước chuẩn bị, không phải phép kiểm tra chạm đầu tiên
    /// (QA02 kiểm tra riêng): trên simulator, chạm tổng hợp ngay sau khi app mở hoặc khi WebKit vừa
    /// khởi động tiến trình đôi khi không tới app, nên thử lại đúng một lần nếu trang chưa mở.
    func open(testPage page: Int, in pane: String, file: StaticString = #filePath, line: UInt = #line) {
        let shortcut = button("shortcut.test\(page).\(pane)")
        XCTAssertTrue(shortcut.waitForExistence(timeout: 10), "Thiếu lối tắt trang thử nghiệm", file: file, line: line)
        shortcut.tap()
        if !documentCodeElement(in: pane, page: page).waitForExistence(timeout: 6), shortcut.exists {
            shortcut.tap()
        }
        _ = documentCode(in: pane, page: page, file: file, line: line)
    }

    /// Trang thử nghiệm có thanh nhập cố định ở đáy. Trên iPhone nhỏ, khung thấp nên liên kết hoặc nút
    /// ở cuối phần đầu trang có thể nằm dưới thanh đó: cuộn trang từng đoạn ngắn cho tới khi phần tử
    /// nằm hẳn phía trên thanh nhập. Trên màn hình đủ cao thì không cuộn.
    func revealAbovePageInput(_ element: XCUIElement, in pane: String) {
        let web = webView(pane)
        for _ in 0..<4 {
            let input = pageInput(pane)
            guard element.exists, input.exists, element.frame.maxY > input.frame.minY - 12 else { return }
            web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
                .press(forDuration: 0.05, thenDragTo: web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        }
    }

    /// Chạm một liên kết hoặc nút trong trang, sau khi chắc chắn nó không bị thanh nhập che.
    func tapInPage(_ element: XCUIElement, in pane: String) {
        revealAbovePageInput(element, in: pane)
        element.tap()
    }

    /// Theo một liên kết để chuẩn bị trạng thái (thử lại một lần như `open(testPage:in:)`).
    func follow(_ linkText: String, in pane: String, toPage page: Int, file: StaticString = #filePath, line: UInt = #line) {
        let target = link(linkText, in: pane)
        tapInPage(target, in: pane)
        if !documentCodeElement(in: pane, page: page).waitForExistence(timeout: 6), target.exists {
            target.tap()
        }
        _ = documentCode(in: pane, page: page, file: file, line: line)
    }

    /// Mã `DOC-P<trang>-XXXXXXXX` do trang tạo mỗi lần tài liệu được tải mới.
    func documentCode(
        in pane: String, page: Int, timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line
    ) -> String {
        let element = documentCodeElement(in: pane, page: page)
        XCTAssertTrue(element.waitForExistence(timeout: timeout),
                      "Không thấy mã tài liệu trang \(page) ở khung \(pane)", file: file, line: line)
        return element.label
    }

    func documentCodeElement(in pane: String, page: Int) -> XCUIElement {
        let predicate = NSPredicate(format: "label MATCHES %@", "DOC-P\(page)-[0-9A-F]{8}")
        return webView(pane).staticTexts.matching(predicate).firstMatch
    }

    func menu(_ pane: String, choose title: String, file: StaticString = #filePath, line: UInt = #line) {
        showMenu(pane)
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

    /// Chạm một ô nhập của app và chờ bàn phím hiện trước khi gõ. Ngay sau khi một màn hình vừa trình bày
    /// (gặp trên simulator iOS 26.3), lần chạm đầu có thể không tới ô; chỉ khi bàn phím chưa hiện mới chạm lại,
    /// đúng một lần. Ô sau trong cùng màn hình thì bàn phím đã có sẵn nên chỉ chạm một lần.
    func tapToType(_ field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        field.tap()
        if !keyboard.waitForExistence(timeout: 3) {
            field.tap()
        }
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Ô “\(field.identifier)” chưa nhận bàn phím",
                      file: file, line: line)
    }

    func typeInPageInput(_ pane: String, text: String, file: StaticString = #filePath, line: UInt = #line) {
        let input = pageInput(pane)
        XCTAssertTrue(input.waitForExistence(timeout: 10), file: file, line: line)
        input.tap()
        if !keyboard.waitForExistence(timeout: 4), !hasVisibleKeyboardDoneButton {
            // Cùng lý do với `open(testPage:in:)`: chạm tổng hợp có thể không tới khi trang vừa tải.
            input.tap()
        }
        waitUntil("ô nhập ở khung \(pane) chưa nhận bàn phím", file: file, line: line) {
            keyboard.exists || hasVisibleKeyboardDoneButton
        }
        input.typeText(text)
    }

    /// Đóng bàn phím bằng nút Xong/Done của thanh phụ kiện biểu mẫu WebKit.
    func dismissWebKeyboard(file: StaticString = #filePath, line: UInt = #line) {
        waitUntil(timeout: 5, "Không thấy nút Xong/Done", file: file, line: line) { hasVisibleKeyboardDoneButton }
        keyboardDoneButton.tap()
        waitUntil("bàn phím chưa đóng", file: file, line: line) { !hasVisibleKeyboardDoneButton && !keyboard.exists }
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

    /// Mở lại app (kết thúc tiến trình rồi khởi chạy), giữ tỉ lệ đã lưu.
    func relaunchKeepingLayout() -> BrowserScreen {
        app.terminate()
        return BrowserScreen.launch(keepLayout: true)
    }

    /// Mở lại app, giữ tỉ lệ cùng dấu trang và lịch sử của lần chạy trước.
    func relaunchKeepingLibrary() -> BrowserScreen {
        app.terminate()
        return BrowserScreen.launch(keepLayout: true, keepLibrary: true)
    }

    /// Đóng thanh tìm của một danh sách (`UISearchController` của hệ thống) như người dùng: iOS 18 có nút Hủy trên
    /// thanh điều hướng; iOS 26 đặt ô tìm ngay trên bàn phím, cạnh một nút tròn “đóng”. Tên theo ngôn ngữ hệ thống.
    func closeSearch(file: StaticString = #filePath, line: UInt = #line) {
        let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Hủy", "Close", "Đóng", "đóng"]))
            .firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Không thấy nút đóng thanh tìm", file: file, line: line)
        close.tap()
    }

    // MARK: Vị trí đọc

    /// Một mốc “Mục n” của trang thử nghiệm và khoảng cách từ mép trên web view tới mốc đó.
    struct ReadingPoint: Equatable {
        let marker: String
        let offset: CGFloat
    }

    private struct MarkerFrame: Equatable {
        let label: String
        let frame: CGRect
    }

    /// Đưa khung tới một điểm đọc giữa bài: đầu bài (`heading`) đã khuất và có một mốc nằm trọn trong nửa
    /// trên của web view.
    ///
    /// Trang được kéo từng đoạn bằng 30% chiều cao web view, giữ tay lại trước khi thả nên không có quán
    /// tính. Mỗi đoạn ngắn hơn vùng nhận mốc (nửa web view trừ chiều cao một mốc), nên mốc đang đi lên
    /// không thể nhảy qua vùng đó. Cách này không phụ thuộc số lần vuốt hay độ dài cú vuốt. Trên iPhone SE,
    /// hai mốc cách nhau khoảng 181 pt, lớn hơn nửa web view (135 pt), nên ba cú vuốt có quán tính có thể
    /// dừng ở chỗ nửa trên không có mốc nào.
    func scrollToReadingPoint(
        in pane: String, pastHeading heading: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) -> ReadingPoint? {
        let web = webView(pane)
        for _ in 0..<16 {
            web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(
                forDuration: 0.05,
                thenDragTo: web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)),
                withVelocity: .slow,
                thenHoldForDuration: 0.2
            )
            if let point = settledReadingPoint(in: pane, file: file, line: line), !heading.isHittable {
                return point
            }
        }
        XCTFail("Không đặt được điểm đọc ở khung \(pane) sau 16 đoạn kéo", file: file, line: line)
        return nil
    }

    /// Mốc trên cùng nằm trọn trong nửa trên của web view, đọc sau khi vị trí các mốc giống nhau ở hai lần
    /// đọc liên tiếp (trang đã thôi cuộn). `nil` nếu nửa trên không có mốc nào.
    private func settledReadingPoint(in pane: String, file: StaticString, line: UInt) -> ReadingPoint? {
        var previous: (web: CGRect, markers: [MarkerFrame])?
        var settled: (web: CGRect, markers: [MarkerFrame])?
        waitUntil(timeout: 5, "trang ở khung \(pane) chưa thôi cuộn", file: file, line: line) {
            guard let current = markerFrames(in: pane) else { return false }
            defer { previous = current }
            guard let previous, previous.web == current.web, previous.markers == current.markers else { return false }
            settled = current
            return true
        }
        guard let settled else { return nil }
        let web = settled.web
        guard let mark = settled.markers.first(where: { mark in
            mark.frame.minY >= web.minY && mark.frame.maxY <= web.minY + web.height / 2
        }) else { return nil }
        guard webView(pane).staticTexts[mark.label].firstMatch.isHittable else { return nil }
        return ReadingPoint(marker: mark.label, offset: mark.frame.minY - web.minY)
    }

    /// Khung của web view và mọi mốc “Mục n”, lấy trong một lần chụp cây trợ năng nên các số đo cùng một
    /// thời điểm. Mốc xếp từ trên xuống.
    private func markerFrames(in pane: String) -> (web: CGRect, markers: [MarkerFrame])? {
        guard let root = try? webView(pane).snapshot() else { return nil }
        var markers: [MarkerFrame] = []
        var pending = [root]
        while let node = pending.popLast() {
            if node.elementType == .staticText, node.label.range(of: "^Mục [0-9]+$", options: .regularExpression) != nil {
                markers.append(MarkerFrame(label: node.label, frame: node.frame))
            }
            pending.append(contentsOf: node.children)
        }
        markers.sort { $0.frame.minY < $1.frame.minY }
        return (root.frame, markers)
    }

    /// Kiểm tra đúng mốc đã ghi vẫn ở chỗ cũ: chạm được và cách mép trên web view như lúc ghi (sai số 2 pt).
    /// Chỉ dùng khi khung có cùng chiều rộng như lúc ghi; đổi chiều rộng (xoay máy) thì chữ dàn lại.
    /// Trả về khoảng cách đo được để test ghi lại làm bằng chứng.
    @discardableResult
    func assertReadingPoint(
        _ point: ReadingPoint, in pane: String, _ message: String, file: StaticString = #filePath, line: UInt = #line
    ) -> CGFloat {
        let web = webView(pane)
        let marker = web.staticTexts[point.marker].firstMatch
        XCTAssertTrue(marker.isHittable, "\(message): không thấy \(point.marker)", file: file, line: line)
        let offset = marker.frame.minY - web.frame.minY
        XCTAssertEqual(offset, point.offset, accuracy: 2, "\(message): \(point.marker) lệch khỏi chỗ cũ",
                       file: file, line: line)
        return offset
    }

    // MARK: Tab

    func tabsButton(_ pane: String) -> XCUIElement { button("tabs.\(pane)") }
    func tabList(_ pane: String) -> XCUIElement { app.tables["tabList.\(pane)"] }
    func tabRow(_ pane: String, _ index: Int) -> XCUIElement { app.cells["tab.row.\(pane).\(index)"] }
    func tabRows(_ pane: String) -> XCUIElementQuery {
        app.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tab.row.\(pane)."))
    }
    func privateIndicator(_ pane: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "private.\(pane)").firstMatch
    }

    /// Số tab của nhóm đang xem, đọc từ giá trị trợ năng của nút Các tab, ví dụ “2 tab thường”.
    func tabCountValue(_ pane: String) -> String? { tabsButton(pane).value as? String }

    /// Khung đủ rộng: nút Các tab ở thanh đầu. Khung hẹp: nút bị ẩn (không còn trong cây trợ năng) và lệnh nằm
    /// trong menu Thêm thành “Các tab (n)”. Nút có mặt mà chưa chạm được nghĩa là menu hoặc sheet trước đó còn đang
    /// thu lại: chờ nút, không đổi sang menu (khi đó tiền tố “Các tab” còn khớp nhầm nút ở thanh đầu).
    func openTabList(_ pane: String, file: StaticString = #filePath, line: UInt = #line) {
        let tabs = tabsButton(pane)
        if tabs.exists {
            waitUntil("nút Các tab khung \(pane) chưa chạm được", file: file, line: line) { tabs.isHittable }
            tabs.tap()
        } else {
            menu(pane, choose: "Các tab (", file: file, line: line)
        }
        XCTAssertTrue(tabList(pane).waitForExistence(timeout: 5), "Danh sách tab chưa mở", file: file, line: line)
    }

    func closeTabList(_ pane: String) {
        button("tabs.done.\(pane)").tap()
        waitUntil("danh sách tab chưa đóng") { !tabList(pane).exists }
    }

    /// Nút chọn nhóm nằm trong đầu bảng; XCUITest thấy từng đoạn là một nút theo tiêu đề
    /// “Thường (n)” / “Riêng tư (n)”, không thấy định danh của cả bộ chọn.
    func selectTabGroup(_ pane: String, private isPrivate: Bool) {
        let title = isPrivate ? "Riêng tư" : "Thường"
        tabList(pane).buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch.tap()
    }

    /// Mở tab mới (danh sách tự đóng) và chờ trang bắt đầu của tab đó.
    func newTab(_ pane: String, private isPrivate: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        openTabList(pane, file: file, line: line)
        if isPrivate {
            selectTabGroup(pane, private: true)
            let first = button("tabs.newPrivate.\(pane)")
            if first.waitForExistence(timeout: 2) {
                first.tap()
            } else {
                button("tabs.new.\(pane)").tap()
            }
        } else {
            selectTabGroup(pane, private: false)
            button("tabs.new.\(pane)").tap()
        }
        waitUntil("danh sách tab chưa đóng sau khi mở tab mới", file: file, line: line) { !tabList(pane).exists }
        XCTAssertTrue(button("shortcut.test1.\(pane)").waitForExistence(timeout: 5), "Tab mới phải ở trang bắt đầu",
                      file: file, line: line)
    }

    func selectTab(_ pane: String, _ index: Int, file: StaticString = #filePath, line: UInt = #line) {
        openTabList(pane, file: file, line: line)
        let row = tabRow(pane, index)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Thiếu tab \(index)", file: file, line: line)
        row.tap()
        waitUntil("danh sách tab chưa đóng", file: file, line: line) { !tabList(pane).exists }
    }

    // MARK: Dấu trang và lịch sử

    /// Thêm dấu trang qua màn hình sửa: gõ tên và địa chỉ rồi bấm Lưu.
    func addBookmark(
        _ pane: String, title: String, url: String, expectSaved: Bool = true,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        menu(pane, choose: "Thêm dấu trang", file: file, line: line)
        let titleField = app.textFields["bookmark.title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5), file: file, line: line)
        tapToType(titleField, file: file, line: line)
        titleField.clearAndType(title)
        let urlField = app.textFields["bookmark.url"]
        urlField.tap()
        urlField.clearAndType(url)
        button("bookmark.save").tap()
        if expectSaved {
            waitUntil("màn hình sửa dấu trang chưa đóng", file: file, line: line) { !titleField.exists }
        }
    }

    func bookmarkRows(_ pane: String) -> XCUIElementQuery {
        app.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", "bookmark.row.\(pane)."))
    }

    func openBookmarks(_ pane: String, file: StaticString = #filePath, line: UInt = #line) {
        menu(pane, choose: "Dấu trang", file: file, line: line)
        XCTAssertTrue(app.tables["bookmarks.\(pane)"].waitForExistence(timeout: 5), file: file, line: line)
    }

    func openHistory(_ pane: String, file: StaticString = #filePath, line: UInt = #line) {
        menu(pane, choose: "Lịch sử", file: file, line: line)
        XCTAssertTrue(app.tables["history.\(pane)"].waitForExistence(timeout: 5), file: file, line: line)
    }

    /// Đóng màn hình đang trình bày bằng nút Xong có định danh cho trước.
    func dismissSheet(doneButton identifier: String) {
        let done = button(identifier)
        done.tap()
        waitUntil("màn hình chưa đóng") { !done.exists }
    }

    // MARK: Cặp website

    /// Địa chỉ HTTPS giả của trang thử nghiệm (chỉ ánh xạ sang trang cục bộ trong UI test bản Debug).
    static func pairAddress(page: Int) -> String { "https://duobrowse.test/thu/page\(page)" }

    var pairList: XCUIElement { app.tables["pairs"] }
    var pairEditor: XCUIElement { app.tables["pairEditor"] }
    func pairRow(_ index: Int) -> XCUIElement { app.cells["pair.row.\(index)"] }
    var pairRows: XCUIElementQuery {
        app.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pair.row."))
    }

    func openPairs(from pane: String, file: StaticString = #filePath, line: UInt = #line) {
        menu(pane, choose: "Cặp website", file: file, line: line)
        XCTAssertTrue(pairList.waitForExistence(timeout: 5), "Danh sách cặp chưa mở", file: file, line: line)
    }

    func closePairs() {
        dismissSheet(doneButton: "pairs.done")
    }

    /// Điền trình sửa cặp đang mở. `nil` thì giữ nguyên ô đó.
    func fillPairEditor(name: String? = nil, urlA: String? = nil, urlB: String? = nil) {
        for (identifier, text) in [("pair.name", name), ("pair.url.A", urlA), ("pair.url.B", urlB)] {
            guard let text else { continue }
            let field = app.textFields[identifier]
            tapToType(field)
            field.clearAndType(text)
        }
    }

    /// Đóng bàn phím (phím Xong của ô địa chỉ B) và cuộn tới phần thứ tự và tỉ lệ để thấy hình xem trước.
    func revealPairLayout(file: StaticString = #filePath, line: UInt = #line) {
        let urlB = app.textFields["pair.url.B"]
        urlB.tap()
        urlB.typeText("\n")
        waitUntil("bàn phím của trình sửa chưa đóng", file: file, line: line) { !keyboard.exists }
        let preview = app.descendants(matching: .any)["pair.preview"]
        // Màn hình thấp (iPhone SE) có thể cần vuốt hơn một lần; dừng ngay khi đã thấy.
        for _ in 0..<4 where !preview.isHittable { pairEditor.swipeUp(velocity: .slow) }
        waitUntil("chưa thấy hình xem trước", file: file, line: line) { preview.isHittable }
    }

    /// Bấm Lưu; mặc định chờ trình sửa đóng.
    func savePairEditor(expectClosed: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        button("pair.save").tap()
        if expectClosed {
            waitUntil("trình sửa cặp chưa đóng", file: file, line: line) { !pairEditor.exists }
        }
    }

    /// Tạo cặp bằng tay qua danh sách (mở từ menu của `pane`), rồi đóng danh sách.
    func createPair(
        from pane: String = "A", name: String, urlA: String, urlB: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        openPairs(from: pane, file: file, line: line)
        app.cells["pairs.create"].tap()
        XCTAssertTrue(pairEditor.waitForExistence(timeout: 5), file: file, line: line)
        fillPairEditor(name: name, urlA: urlA, urlB: urlB)
        savePairEditor(file: file, line: line)
        closePairs()
    }

    /// Chọn một thao tác trong nút “…” của hàng cặp.
    func pairAction(_ index: Int, _ title: String, file: StaticString = #filePath, line: UInt = #line) {
        button("pair.more.\(index)").tap()
        let item = app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Thiếu thao tác “\(title)”", file: file, line: line)
        item.tap()
    }

    /// Mở cặp ở hàng `index` từ danh sách (mở từ menu của `pane`) và chờ danh sách đóng.
    func openPair(_ index: Int, from pane: String = "A", file: StaticString = #filePath, line: UInt = #line) {
        openPairs(from: pane, file: file, line: line)
        let row = pairRow(index)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Thiếu cặp \(index)", file: file, line: line)
        row.tap()
        waitUntil("danh sách cặp chưa đóng", file: file, line: line) { !pairList.exists }
    }

    /// Mở menu “Thêm” của một khung và chờ mục đầu tiên (Tiến), mục luôn có và nằm đầu menu kể cả khi chữ lớn
    /// làm menu phải cuộn.
    func openMenu(_ pane: String, file: StaticString = #filePath, line: UInt = #line) {
        showMenu(pane)
        XCTAssertTrue(menuFirstItem.waitForExistence(timeout: 5), "Menu chưa mở", file: file, line: line)
    }

    /// Đóng menu của một khung bằng một lần chạm sát mép trái màn hình: vùng đệm không có nút hay liên kết, luôn
    /// nằm ngoài menu (menu bám mép phải, kể cả khi chữ lớn). Chạm vào vị trí nút ⋯ thì có thể mở lại menu.
    /// Các mục menu rời cây trợ năng trước khi menu thu lại xong, nên chờ thêm đến khi nút ⋯ chạm được.
    func closeMenu(_ pane: String, file: StaticString = #filePath, line: UInt = #line) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.3)).tap()
        let anchor = button("more.\(pane)")
        waitUntil("menu chưa đóng", file: file, line: line) { !menuFirstItem.exists && anchor.isHittable }
    }

    /// Chạm nút ⋯ của một khung. Như `beginEditingAddress`: ngay sau khi app khởi động (gặp trên simulator
    /// iOS 26.3 vừa bật), lần chạm tổng hợp đầu có thể không tới app và menu không mở. Chỉ khi chưa có menu nào
    /// mở mới chạm lại, đúng một lần; người gọi vẫn kiểm tra menu và mục cần chọn.
    private func showMenu(_ pane: String) {
        let more = button("more.\(pane)")
        for _ in 0..<2 where !menuFirstItem.exists {
            more.tap()
            _ = menuFirstItem.waitForExistence(timeout: 3)
        }
    }

    private var menuFirstItem: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Tiến")).firstMatch
    }

    /// Những tiêu đề trong `titles` đang có trong menu “Thêm” của một khung (mở menu, đọc, rồi đóng menu).
    func menuItems(_ pane: String, among titles: [String]) -> Set<String> {
        openMenu(pane)
        let present = Set(titles.filter { title in
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch.exists
        })
        closeMenu(pane)
        return present
    }

    // MARK: Thanh chia và tỉ lệ

    var isVertical: Bool { app.windows.firstMatch.frame.height > app.windows.firstMatch.frame.width }

    /// Tỉ lệ theo thứ tự nhìn, đọc từ giá trị trợ năng của thanh chia,
    /// ví dụ “Khung trên A 35%, khung dưới B 65%” → ("A", 35, "B", 65).
    func dividerReading(file: StaticString = #filePath, line: UInt = #line)
        -> (first: String, firstPercent: Int, second: String, secondPercent: Int)? {
        guard let value = divider.value as? String else {
            XCTFail("Thanh chia không có giá trị trợ năng", file: file, line: line)
            return nil
        }
        let regex = /^Khung (?:trên|trái) ([AB]) (\d+)%, khung (?:dưới|phải) ([AB]) (\d+)%$/
        guard let match = value.firstMatch(of: regex) else {
            XCTFail("Giá trị thanh chia không đúng mẫu: \(value)", file: file, line: line)
            return nil
        }
        return (String(match.1), Int(match.2) ?? -1, String(match.3), Int(match.4) ?? -1)
    }

    /// Phần trăm của khung ở vị trí đầu (trên/trái) theo thanh chia.
    func firstPercent(file: StaticString = #filePath, line: UInt = #line) -> Int {
        dividerReading(file: file, line: line)?.firstPercent ?? -1
    }

    /// Chờ tới khi khung ở vị trí đầu chiếm tỉ lệ trong `expected`; nếu hết giờ, báo cả giá trị thực.
    func waitForFirstPercent(
        _ expected: ClosedRange<Int>, _ message: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let deadline = Date().addingTimeInterval(10)
        var current = firstPercent(file: file, line: line)
        while !expected.contains(current) {
            guard Date() < deadline else {
                XCTFail("Hết thời gian chờ: \(message) (đang là \(current)%)", file: file, line: line)
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            current = firstPercent(file: file, line: line)
        }
    }

    /// Vùng chứa hai khung (từ mép trên khung đầu tới mép dưới khung sau), suy ra từ hai web view.
    private func containerSpan() -> (start: CGFloat, length: CGFloat) {
        let a = webView("A").frame
        let b = webView("B").frame
        if isVertical {
            let top = min(a.minY, b.minY) - Self.headerHeight
            return (top, max(a.maxY, b.maxY) - top)
        }
        let left = min(a.minX, b.minX)
        return (left, max(a.maxX, b.maxX) - left)
    }

    /// Kéo thanh chia (cần hai trang đã mở) sao cho khung ở vị trí đầu chiếm `fraction`.
    /// Kéo từ tâm tay nắm, giữ một nhịp ở cuối để không có quán tính.
    func dragDivider(toFirstFraction fraction: CGFloat) {
        let span = containerSpan()
        let usable = span.length - Self.dividerThickness
        let target = span.start + Self.dividerThickness / 2 + usable * fraction
        let frame = divider.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY))
        let end = isVertical
            ? origin.withOffset(CGVector(dx: frame.midX, dy: target))
            : origin.withOffset(CGVector(dx: target, dy: frame.midY))
        start.press(forDuration: 0.2, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    func dragDivider(by offset: CGFloat) {
        let frame = divider.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY))
        let end = start.withOffset(isVertical ? CGVector(dx: 0, dy: offset) : CGVector(dx: offset, dy: 0))
        start.press(forDuration: 0.2, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    /// Tỉ lệ của khung A trên tổng chiều dài hai khung (mỗi khung = thanh công cụ + web khi chia dọc).
    func shareOfA() -> CGFloat {
        if isVertical {
            let a = webView("A").frame.height + Self.headerHeight
            let b = webView("B").frame.height + Self.headerHeight
            return a / (a + b)
        }
        let a = webView("A").frame.width
        let b = webView("B").frame.width
        return a / (a + b)
    }

    /// So khung chứ không so web view: tab ở trang bắt đầu chưa có web view.
    func isAOnTop() -> Bool {
        app.otherElements["pane.A"].frame.minY < app.otherElements["pane.B"].frame.minY
    }
}

extension XCUIElement {
    /// Xóa nội dung của ô đang sửa (bằng nút xóa của UITextField nếu có) rồi gõ chuỗi mới.
    func clearAndType(_ text: String) {
        let clearButton = buttons.firstMatch
        if clearButton.exists {
            clearButton.tap()
        } else if let current = value as? String, !current.isEmpty {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }
}
