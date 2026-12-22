# DUOBROWSE-06 — Tổng kiểm thử và bản ứng viên phát hành đầu tiên (RC1)

Báo cáo kiểm thử bản ứng viên phát hành đầu tiên của DuoBrowse. “RC1” chỉ là nhãn của báo cáo này: app vẫn là **1.0 (1)**, Bundle ID `io.github.lahieuphong.DuoBrowse`, Team để trống.

Cách cài lên iPhone, archive và hồ sơ gửi Apple nằm trong [DUOBROWSE-06-DISTRIBUTION.md](DUOBROWSE-06-DISTRIBUTION.md).

Cách ghi kết quả:

- **PASS**: đã chạy và đạt trên đúng máy và cấu hình ghi bên cạnh.
- **FAIL**: đã chạy và trượt.
- **CHƯA CHẠY**: có thể chạy nhưng chưa làm.
- **BỊ CHẶN**: không thể chạy ở môi trường này, kèm lý do.

Mọi PASS dưới đây là trên **simulator**, trừ khi ghi khác. Chưa có lượt nào chạy trên iPhone thật.

## 1. Năm kết luận

**RC1 chưa hoàn tất: còn thiếu toàn bộ phần thử trên iPhone thật (QA06-09).**

1. **Simulator: ĐẠT.** Trên mã cuối, bộ hồi quy 219 bài đạt trên cả bốn simulator, 0 trượt: iPhone 16 Pro Max iOS 18.5, iPhone SE iOS 18.1, iPhone 17 Pro Max iOS 26.3 (runtime mới nhất), iPhone 16 Pro Max iOS 18.0 (runtime thấp nhất). Các nhóm sau cũng đạt (mục 6.1): đo dài, QA03-01 lặp lại (10/10 trên SE, 3/3 trên Pro Max), app Release với trang HTTPS thật, nâng cấp từ bản 05 và ảnh QA. Bản 06 sửa một lỗi hiển thị của app (mục 4, ý 2). Còn hai giới hạn:
   - Trên iOS 26.3, vuốt từ mép trái để quay lại trang trước chưa kiểm được bằng UI test (mục 13, ý 3).
   - iOS 17 chưa chạy lần nào vì Mac không có runtime đó (mục 13, ý 4).
2. **Cài cá nhân lên iPhone: CHƯA LÀM. Ở môi trường kiểm thử này thì BỊ CHẶN.** Mac kiểm thử không có Team, chứng chỉ ký hay iPhone kết nối. Về mã, không có trở ngại nào đã biết: build Release cho iphoneos (không ký) và archive không ký đều thành công. Bạn tự cài bằng Xcode với Personal Team, theo [DUOBROWSE-06-DISTRIBUTION.md](DUOBROWSE-06-DISTRIBUTION.md), mục 2.
3. **Archive cục bộ: BỊ CHẶN ở bước ký.** `xcodebuild archive` dừng với lỗi “Signing for "DuoBrowse" requires a development team”. Archive không ký (`CODE_SIGNING_ALLOWED=NO`) thành công, có app arm64 và dSYM khớp UUID, nhưng không cài và không phân phối được (mục 9). Sau khi chọn Team, chạy lại lệnh archive trên đúng mã đã kiểm thử.
4. **Sẵn sàng gửi TestFlight: CHƯA.** Thiếu Team trong Apple Developer Program, chữ ký phân phối, bản ghi app trong App Store Connect, câu trả lời về mã hóa, và lượt thử trên iPhone thật. Lượt thử đó cần có phần chọn tệp trong form web (mục 13, ý 2).
5. **Sẵn sàng nộp App Review: CHƯA.** Ngoài các điều ở ý 4, còn thiếu: URL chính sách quyền riêng tư công khai và liên kết tới nó trong app, URL hỗ trợ, khai báo App Privacy, phân loại tuổi, ảnh App Store và mô tả. Bản nháp các văn bản nằm trong DISTRIBUTION.

## 2. Môi trường

| Mục | Giá trị |
| --- | --- |
| Mac | Apple M2, RAM 8 GB, macOS 15.6 (24G5074c) |
| Ổ đĩa | 460 GiB, còn trống khoảng 11 GiB lúc ghi lại môi trường |
| Xcode | 26.3 (17C529), `/Applications/Xcode.app/Contents/Developer` |
| SDK | iOS 26.2 và iOS Simulator 26.2 |
| Runtime simulator đã cài | iOS 18.0, 18.1, 18.5, 26.3 (26.3.1). Không có iOS 17 |
| Simulator dùng để kiểm thử | iPhone 16 Pro Max (iOS 18.5), iPhone SE thế hệ 3 (iOS 18.1), iPhone 17 Pro Max (iOS 26.3, runtime mới nhất), iPhone 16 Pro Max (iOS 18.0, runtime thấp nhất). UDID: `CE8F13B6…`, `48EDF0B4…`, `384CF044…`, `ABE49002…` |
| iPhone thật | Không có máy nào kết nối (`devicectl list devices`: không có thiết bị) |
| Chữ ký | 0 danh tính ký hợp lệ, 0 provisioning profile trên Mac (chỉ đếm, không đọc nội dung) |
| Mạng | Có. Hai trang HTTPS công khai dùng cho QA06-10 tải được |

Project, đọc từ `xcodebuild -showBuildSettings` của bản Release (không có `.xcconfig` hay override trong `xcuserdata`):

- `MARKETING_VERSION` 1.0, `CURRENT_PROJECT_VERSION` 1.
- `PRODUCT_BUNDLE_IDENTIFIER` `io.github.lahieuphong.DuoBrowse`.
- `CODE_SIGN_STYLE` Automatic, `CODE_SIGN_IDENTITY` Apple Development, `DEVELOPMENT_TEAM` trống.
- `IPHONEOS_DEPLOYMENT_TARGET` 17.0, `TARGETED_DEVICE_FAMILY` 1 (iPhone), `SWIFT_VERSION` 6.0.
- Release: `ENABLE_TESTABILITY` NO, `VALIDATE_PRODUCT` YES, `DEBUG_INFORMATION_FORMAT` dwarf-with-dsym.

Bản 06 không đổi bất kỳ giá trị nào ở trên.

## 3. Mốc mã

- **Gốc:** `426755e2e93e8de8685ee8c37f3eac18122c108c` trên `main` (bản 05). Lúc bắt đầu 06, cây làm việc sạch. Chỉ có các tệp yêu cầu `DuoBrowse-0x-…txt` chưa theo dõi; chúng không được commit.
- **Mọi lượt chạy của 06 dùng 426755e cộng các thay đổi chưa commit của 06**, không phải một SHA sạch. `summary.txt` của mỗi lượt ghi rõ “426755e… + thay đổi chưa commit”.
- Mỗi `summary.txt` còn ghi **băm mã nguồn**: băm nội dung mọi tệp trong `DuoBrowse`, hai target test, project và `scripts`. Xem lại bằng `scripts/qa06.sh --digest`.
  - Mã cuối có băm **`187e08c5b927fffd`**. Các lượt ở mục 6.1 đều chạy trên mã này.
  - Commit của bản 06 trên `main` (ngay sau 426755e) chứa đúng mã này. Chạy `scripts/qa06.sh --digest` trên commit đó cho cùng giá trị; đã kiểm tra trước khi push.
  - Các lượt ở mục 6.2 chạy trên mã trước đó. Chúng là lịch sử: ghi để thấy lỗi nào đã gặp và sửa ra sao, không dùng để kết luận.

## 4. Thay đổi trong bản 06

**App** (hai thay đổi):

1. Menu Thêm có mục mới **Quyền riêng tư**, ở cả tab thường lẫn tab riêng tư. Mục nằm trong nhóm cuối, ngay trước **Xóa dữ liệu khung A/B**; lệnh xóa vẫn là mục cuối cùng.
   - Mục này mở `PrivacyInfoViewController`: một bảng chỉ đọc, nội dung (`PrivacyNotice`) nằm sẵn trong app, gồm 7 phần: tóm tắt, khi nào app kết nối mạng, dữ liệu lưu trên iPhone, tab riêng tư, chia sẻ và mở bên ngoài, xóa dữ liệu, quyền trên iPhone.
   - Mở màn hình này không tải trang, không kết nối mạng, không ghi lịch sử và không rời chế độ riêng tư.
   - Không có URL, email hay tên pháp nhân nào: DuoBrowse chưa có trang chính sách công khai (xem mục 8).
2. **Sửa lỗi hiển thị ở danh sách Cặp website khi chưa có cặp nào.** Lời nhắc “Chưa có cặp website nào…” (và “Không có cặp khớp…” khi tìm) từng là nền của bảng, nên luôn nằm giữa bảng. Bảng này luôn có hàng “Lưu cặp hiện tại” và “Tạo cặp” ở trên, nên khi trang tính ở nửa màn hình, chữ đè lên hàng “Tạo cặp” (thấy trong video của một lượt QA04-01 trên iPhone 17 Pro Max, iOS 26.3). Lời nhắc giờ là chân của phần danh sách, ngay dưới hai hàng thao tác, và cuộn cùng bảng. QA04-01 kiểm tra thêm: lời nhắc nằm hoàn toàn dưới hàng “Tạo cặp”. Không kiểm lại được trên iOS 18 xem lỗi cũ có xuất hiện không, vì các lượt đạt không lưu video.

**Test và công cụ:**

3. **QA03-01 chập chờn trên SE**: nguyên nhân nằm ở cách test đặt điểm đọc, không phải app (mục 5). Điểm đọc giờ được đặt bằng `BrowserScreen.scrollToReadingPoint`, và sau khi đổi tab chỉ được kiểm tra bằng `assertReadingPoint`, không cuộn tìm lại.
4. QA01 (`QAUITests`) và QA04-03 dùng chung cách này, thay cho ba bản sao `visibleMarker` riêng của từng tệp.
5. `SplitBrowserControllerTests`: kiểm tra thứ tự menu mới. Ở cả tab thường và tab riêng tư, nhóm cuối là [Quyền riêng tư, Xóa dữ liệu], và mục cuối cùng phải là lệnh xóa (kiểu destructive). Tab riêng tư vẫn không có mục nào về cặp.
6. `QA06UITests` (mới):
   - Bài chạy trong bộ thường: mở Quyền riêng tư từ khung A (tab thường) và khung B (tab riêng tư), đọc được tới đoạn cuối, trang không bị tải lại, không rời chế độ riêng tư, lịch sử vẫn tắt.
   - Ba bài chỉ chạy khi có biến môi trường: ảnh QA, app Release với trang HTTPS thật, màn hình đầu sau khi cài mới hoặc cài đè.
7. `UpgradeCheckTests` (mới, chỉ chạy khi có biến môi trường): bản cũ nạp dữ liệu mẫu vào kho thật của app trên simulator riêng; bản mới đọc lại sau khi cài đè. Bước nạp chỉ xong khi UserDefaults và cookie đã thực sự nằm trên đĩa (mục 7, QA06-01).
8. `BrowserScreen.openTabList`: khi nút Các tab có trên thanh đầu mà chưa chạm được (menu trước đó còn đang thu lại), test chờ nút đó thay vì chuyển sang menu. Lối dự phòng qua menu khớp đúng mục “Các tab (n)”, không khớp nhầm nút “Các tab, khung B” trên thanh đầu. Lỗi này lộ ra ở lượt chạy trên Pro Max (mục 6.2).
9. Hai lỗi chỉ gặp trên iOS 26.3 (mục 6.2), không do app:
   - `BrowserScreen.closeSearch`: trên iOS 26, ô tìm của danh sách cặp nằm trên bàn phím và đóng bằng nút tròn “đóng”, không còn nút Hủy trên thanh điều hướng như iOS 18. QA04-01 dùng helper này cho cả hai đời iOS.
   - `QAUITests.testQA02_…`: trên simulator iOS 26.3, cú vuốt từ mép trái do XCUITest tổng hợp không làm `WKWebView` quay lại trang trước. Một app thử chỉ có một `WKWebView` trơn cũng vậy: 1/4 lần được khi vuốt nhanh cả màn hình, 0/3 ở nửa dưới, 0 ở tốc độ mặc định và chậm; trên iOS 18.5 cùng app thử được 6/6. Vì thế bước “quay lại bằng vuốt” trên iOS 26 được ghi là lỗi dự kiến (`XCTExpectFailure`, không bắt buộc phải trượt). Kiểm tra quan trọng hơn của bài, vuốt gần mép không kéo thanh chia, vẫn bắt buộc. Vuốt quay lại trên iOS 26 cần thử bằng tay (QA06-02).
10. Chạm đầu tiên không tới app, gặp trên simulator iOS 26.3 vừa khởi động: menu ⋯ không mở sau lần chạm đầu ngay khi app vừa mở, và ô “Tên cặp” chưa nhận bàn phím mà test đã gõ. `BrowserScreen.showMenu` (dùng trong `menu` và `openMenu`) và `tapToType` (ô nhập của trình sửa dấu trang và trình sửa cặp) chỉ chạm lại **đúng một lần**, và chỉ khi trạng thái cho thấy lần chạm trước chưa tới: chưa có menu nào mở, hoặc bàn phím chưa hiện. Đây là cách `beginEditingAddress` đã làm từ bản 03. Sau đó test vẫn kiểm tra menu, mục cần chọn và bàn phím như cũ. Không có vòng lặp chạy lại tới khi đạt.
11. `scripts/qa06.sh` (mới): chạy lại toàn bộ kiểm thử RC1 theo nhóm (mục 6). App Release (QA06-10) và kiểm tra nâng cấp (QA06-01) chạy trên simulator tạm mới tạo, cùng loại với simulator được chọn, rồi bị xóa. App Release không có cờ kiểm thử nên ghi vào kho dữ liệu thật của app; chạy trên máy mới cài thì kết quả không phụ thuộc dữ liệu cũ (mục 6.2). Dòng tóm tắt ghi riêng số lỗi dự kiến (`XCTExpectFailure`) nếu có.
12. Tài liệu: README, báo cáo này và [DUOBROWSE-06-DISTRIBUTION.md](DUOBROWSE-06-DISTRIBUTION.md).

Không đổi Bundle ID, Team, version, build, deployment target, quyền, Info.plist, privacy manifest hay icon.

## 5. QA03-01 chập chờn trên iPhone SE

**Lịch sử (bản 05, giữ nguyên).** Lần chạy đầy đủ thứ nhất trên SE trượt một bài, `QA03UITests.testQA03_01_TabsKeepPagesDraftsReadingPositionAndLayout`. Sau ba lần vuốt chậm, khung A không còn mốc “Mục N” nào nằm trọn trong nửa trên, ở bước chạy trước mọi lần đổi tab. Lần chạy đầy đủ thứ hai đạt.

**Điều tra.** Tôi chạy riêng bài này 5 lượt trên SE (`-test-iterations 5`, tải máy lúc bắt đầu 57,5), với một bản test tạm có ghi chẩn đoán. Bản tạm này không được commit.

- Kết quả: 5/5 đạt. Lỗi không tái hiện trong 5 lượt.
- Khung A cao 270 pt (y 70–340), nên nửa trên cao 135 pt.
- Hai mốc “Mục n” liên tiếp cách nhau khoảng 181 pt. Một mốc nằm trọn trong nửa trên chỉ khi mép trên của nó ở trong khoảng y 70–172, tức một cửa sổ 102 pt.
- Sau ba lần vuốt chậm, mốc tìm thấy (Mục 8) có mép trên ở y = 154, 140, 109, 113, 156 qua 5 lượt. Độ lệch giữa các lượt là 47 pt, và có lượt chỉ còn cách giới hạn 16 pt.
- Ở mỗi lượt, khung của các mốc giống hệt nhau ở hai lần đọc liên tiếp. Trang đã đứng yên, không nhảy.

**Kết luận: lỗi do hình học của test, không phải do app.**

- Với khoảng cách 181 pt và cửa sổ 102 pt, khoảng 79/181 vị trí cuộn (44%) không có mốc nào nằm trọn trong nửa trên.
- Vị trí dừng sau ba lần vuốt thay đổi theo tốc độ vuốt thực tế, mà tốc độ này phụ thuộc tải của Mac. Rơi vào khoảng trống thì bài trượt.
- Trên Pro Max, nửa trên cao hơn 181 pt nên luôn chứa trọn một mốc. Vì thế lỗi chỉ xuất hiện trên SE.
- Không có dấu hiệu app tự nhảy trang: khung mốc đứng yên và các bước đổi tab sau đó đều giữ đúng vị trí.

**Sửa (chỉ trong test).** `scrollToReadingPoint` thay cho “vuốt ba lần”:

- Kéo từng đoạn ngắn, từ 60% xuống 30% chiều cao web view (81 pt trên SE), tốc độ chậm và giữ tay trước khi nhả, nên không có quán tính. Tối đa 16 đoạn.
- Sau mỗi đoạn, chờ tới khi khung của mọi mốc giống nhau ở hai lần đọc liên tiếp.
- Chọn mốc đầu tiên nằm trọn trong nửa trên và chạm được. Chỉ dừng khi tiêu đề trang đã khuất.
- Mỗi đoạn kéo (81 pt) ngắn hơn cửa sổ (102 pt), nên không mốc nào có thể nhảy qua cửa sổ mà không bị thấy.
- Ghi lại mốc và khoảng cách từ mép trên web view **trước** khi đổi tab.
- Sau khi quay lại, `assertReadingPoint` kiểm tra đúng mốc đó chạm được và khoảng cách không đổi, sai số 2 pt. Test không cuộn lại để tìm mốc.

Tiêu chí mới chặt hơn cũ. Trước đây, sau khi quay lại, test chỉ kiểm tra mốc đã ghi vẫn chạm được. Nay mốc đó còn phải ở đúng khoảng cách cũ. Các kiểm tra bản nháp, lịch sử, mã tài liệu và tỉ lệ giữ nguyên.

**Kết quả sau khi sửa.**

| Lượt | Máy | Mã | Kết quả | Lần trượt đầu tiên |
| --- | --- | --- | --- | --- |
| 10 lượt liên tiếp (`-test-iterations 10`) | iPhone SE (iOS 18.1) | bản sửa QA03-01, trước các sửa khác của mục 6.2 | **10/10 đạt** (78–88 s mỗi lượt). Cả 10 lượt dừng ở “Mục 1”, cách mép trên 86,0 pt, trước và sau khi đổi tab | không có |
| 3 lượt liên tiếp | iPhone 16 Pro Max (iOS 18.5) | như trên | **3/3 đạt**. Cả 3 lượt ở “Mục 1”, 71,0 pt trước và sau | không có |
| 10 lượt liên tiếp (`qa03-loop`) | iPhone SE (iOS 18.1) | chuỗi lần 2 (`a206920f64c581bd`, mục 6.2, dòng 12) | **10/10 đạt** (79–83 s mỗi lượt). 9 lượt dừng ở “Mục 1” cách mép trên 86,0 pt, lượt 7 ở 90,0 pt; ở cả 10 lượt, khoảng cách sau khi quay lại bằng đúng lúc trước | không có |
| 3 lượt liên tiếp (`qa03-loop`) | iPhone 16 Pro Max (iOS 18.5) | như trên | **3/3 đạt**. “Mục 1”, 71,0 pt trước và sau | không có |
| 10 lượt liên tiếp (`qa03-loop`) | iPhone SE (iOS 18.1) | **mã cuối** | **10/10 đạt** (80–82 s mỗi lượt). 9 lượt dừng ở “Mục 1” cách mép trên 86,0 pt, lượt 6 ở 90,0 pt; ở cả 10 lượt, khoảng cách sau khi quay lại bằng đúng lúc trước | không có |
| 3 lượt liên tiếp (`qa03-loop`) | iPhone 16 Pro Max (iOS 18.5) | **mã cuối** | **3/3 đạt** (80–88 s mỗi lượt). “Mục 1”: 71,0 pt ở lượt 1 và 2, 75,0 pt ở lượt 3; trước và sau như nhau | không có |
| 1 lượt trong bộ hồi quy | SE 18.1, Pro Max 18.5, iPhone 17 Pro Max 26.3, Pro Max 18.0 | **mã cuối** | **4/4 đạt**. “Mục 1”, trước và sau như nhau: SE 86,0 pt, Pro Max 18.5 71,0 pt, iPhone 17 Pro Max 26.3 71,0 pt, Pro Max 18.0 75,0 pt | không có |

Trên mã cuối, QA03-01 chạy 17 lượt: 13 lượt lặp và 4 lượt trong bộ hồi quy. Kết quả: 17 đạt, 0 trượt, 0 lỗi hạ tầng. Ở mọi lượt, khoảng cách của mốc sau khi đổi tab lệch 0 pt so với lúc trước. Sai số cho phép là 2 pt.

Điều tra chỉ dựa trên 5 lượt không trượt cộng phân tích hình học. Lỗi gốc chưa được tái hiện trực tiếp, nhưng cơ chế gây lỗi đã đo được và bị loại bỏ khỏi test.

## 6. Các lượt chạy

Mỗi máy chạy một mình, lần lượt; simulator được tắt sau mỗi máy. Song song bị tắt (`-parallel-testing-enabled NO`).

### 6.1 Các lượt trên mã cuối (băm `187e08c5b927fffd`)

Chạy một mạch theo thứ tự dưới đây, ngày 23/12/2026, từ 02:57 tới 06:26 (`final/status.txt`). Cột “Bài” đếm theo `.xcresult`: phát hiện · đạt · trượt · bỏ qua, và lỗi dự kiến nếu có. Lỗi hạ tầng (simulator không khởi động, tiến trình test chết) là 0 ở mọi lượt.

| Bước | Lượt | Máy | Nhóm | Bài | Kết quả |
| --- | --- | --- | --- | --- | --- |
| 1 | `promax-18.5-b` | iPhone 16 Pro Max, iOS 18.5 | `release` | 2 bản build Release, kiểm tra gói; QA06-10 trên simulator tạm: 1 · 1 · 0 · 0 | **ĐẠT** |
| | | | `screenshots` | 1 · 1 · 0 · 0, 10 ảnh | **ĐẠT** |
| | | 2 simulator tạm cùng loại | `upgrade` | cài mới 1 · 1; nạp bằng 426755e 1 · 1; màn hình đầu sau cài đè 1 · 1; đọc lại 1 · 1; 4/4 khóa UserDefaults của bản cũ còn nguyên | **ĐẠT** |
| 2 | `archive` | — | archive có ký | — | **BỊ CHẶN** (mã 65, thiếu Team; mục 9) |
| | | | archive không ký | — | ARCHIVE SUCCEEDED |
| 3 | `promax-18.5-final` | iPhone 16 Pro Max, iOS 18.5 | `regression` | 219 · 204 · 0 · 15. Unit 182 · 174 · 0 · 8; UI 37 · 30 · 0 · 7 | **ĐẠT** |
| | | | `perf` | 10 · 10 · 0 · 0 (6 bài đo trong tiến trình, 4 bài QA05 UI) | **ĐẠT** |
| | | | `qa03-loop` ×3 | 3 lượt: 3 đạt, 0 trượt (mục 5) | **ĐẠT** |
| 4 | `se-18.1-final` | iPhone SE thế hệ 3, iOS 18.1 | `regression` | 219 · 204 · 0 · 15. Unit 182 · 174 · 0 · 8; UI 37 · 30 · 0 · 7 | **ĐẠT** |
| | | | `qa03-loop` ×10 | 10 lượt: 10 đạt, 0 trượt (mục 5) | **ĐẠT** |
| | | | `screenshots` | 1 · 1 · 0 · 0, 10 ảnh | **ĐẠT** |
| 5 | `ip17-26.3` | iPhone 17 Pro Max, iOS 26.3 | `regression` | 219 · 203 · 0 · 15 và **1 lỗi dự kiến**: bước vuốt quay lại của QA02 (mục 7, QA06-02). Unit 182 · 174 · 0 · 8; UI 37 · 29 · 0 · 7 và 1 lỗi dự kiến | **ĐẠT** (`.xcresult`: Passed) |
| | `ip17-26.3-hitch` | | `QA05UITests.testDividerDragMetrics` | 1 · 1 · 0 · 0, 5 lượt đo, không có giá trị hitch (mục 10) | **ĐẠT** |
| 6 | `promax-18.0` | iPhone 16 Pro Max, iOS 18.0 | `regression` | 219 · 204 · 0 · 15. Unit 182 · 174 · 0 · 8; UI 37 · 30 · 0 · 7. Bài từng trượt ở chuỗi lần 2 (mục 6.2, dòng 15) đạt | **ĐẠT** |
| 7 | — | — | build Debug, `git diff --check` | — | BUILD SUCCEEDED; không có lỗi khoảng trắng |

Chạm lại trong UI test (mục 4, ý 10): trong log hồi quy của cả bốn máy, khoảng 676 lần chạm mỗi máy, không có lần nào phải chạm lại nút ⋯ hay ô nhập. Trên mã cuối, không bài nào đạt nhờ lần chạm thứ hai.

15 bài bỏ qua trong bộ thường: 6 bài đo dài và 4 bài QA05 UI (chạy ở `perf`), 2 bài nâng cấp (chạy ở `upgrade`), 3 bài QA06 UI cần biến môi trường (chạy ở `release`, `screenshots`, `upgrade`). Không bài nào bị bỏ qua mà không được chạy ở nhóm khác.

### 6.2 Các lượt trước đó

Các lượt này chạy trên mã cũ hơn mã cuối. Chúng không dùng để kết luận, chỉ ghi lại để thấy lỗi nào đã gặp, nguyên nhân là gì và đã sửa ra sao. Mọi lượt đều trên 426755e cộng thay đổi chưa commit.

| # | Lượt | Máy | Kết quả | Nguyên nhân và xử lý |
| --- | --- | --- | --- | --- |
| 1 | QA03-01 bản gốc, 5 lượt, có ghi chẩn đoán | SE 18.1 | 5/5 đạt | Không tái hiện lỗi. Số đo hình học dẫn tới cách sửa ở mục 5 |
| 2 | QA03-01 sau khi sửa, 10 lượt | SE 18.1 | 10/10 đạt | Mục 5 |
| 3 | Chạy chọn lọc các bài đã sửa: `SplitBrowserControllerTests` (15), QA01, QA04-03, QA06 Quyền riêng tư | SE 18.1 | 23 phát hiện · 18 đạt · 0 trượt · 5 bỏ qua (3 bài QA06 và 2 bài nâng cấp chỉ chạy khi có biến môi trường) | — |
| 4 | Ảnh QA, lần 1 | SE 18.1 | **Trượt**: “Danh sách tab chưa mở” | Ảnh ngang được chụp khi máy còn đang xoay. Test chờ xoay xong rồi mới thao tác |
| 5 | Ảnh QA, lần 2 | SE 18.1 | **Trượt**: “Menu không có Quyền riêng tư” | Với cỡ chữ lớn, menu dài hơn màn hình SE nên mục cuối nằm dưới phần phải cuộn. Test cuộn menu tới mục đó. Không phải lỗi app: menu cuộn được bình thường |
| 6 | Ảnh QA, lần 3 | SE 18.1 | **Trượt**: không thấy nút thao tác của cặp khi dọn dẹp ở cỡ chữ lớn | Bỏ bước dọn cặp: kho thư viện của chế độ UI test được xóa mỗi lần app khởi động trong chế độ đó |
| 7 | Ảnh QA, lần 4 | SE 18.1 | Đạt, 10 ảnh | Đã xem từng ảnh (mục 11) |
| 8 | `release screenshots qa03-loop` | Pro Max 18.5 | release: hai bản build và kiểm tra gói đạt, nhưng script đọc sai khóa hướng màn hình (`UISupportedInterfaceOrientations~iphone`). **QA06-10 trượt**: “chưa đóng tab riêng tư cuối”. **Ảnh QA trượt**: “Danh sách tab chưa mở”. QA03-01: 3/3 đạt | (a) Script đọc khóa `~iphone` trước, khóa chung sau, và báo lỗi nếu thiếu cả hai. (b) Test QA06-10 kỳ vọng sai: sau khi đóng tab riêng tư cuối, danh sách tab ở lại nhóm Riêng tư trống, đúng như QA03-06 đã kiểm. Test giờ kiểm tra đúng hành vi đó. (c) `openTabList`: nút Các tab chưa chạm được khi menu trước còn đang thu lại, nên test chuyển sang lối menu, rồi khớp nhầm nút “Các tab, khung B” trên thanh đầu. Giờ test chờ nút đó; lối menu khớp đúng mục “Các tab (n)” (mục 4, ý 8) |
| 9 | `upgrade` lần 1 | Pro Max 18.5, 2 simulator tạm | Cài mới đạt. **Màn hình đầu sau nâng cấp và bước đọc lại trượt**: bố cục 50/50 thay vì B 65%, cookie rỗng | Lỗi của bộ kiểm tra, không phải mất dữ liệu: (a) tiến trình test bị dừng ngay khi bài nạp xong, trước khi UserDefaults và cookie kịp ghi xuống đĩa; bài nạp giờ chờ tới khi dữ liệu thật sự nằm trên đĩa. (b) Script đọc UserDefaults bằng `simctl spawn defaults`, vốn không đọc miền của app, nên dòng “UserDefaults giống nhau” khi đó là **đạt giả** (hai lần đọc đều rỗng). Script giờ đọc tệp plist trong thư mục dữ liệu của app và kiểm tra từng bước |
| 10 | `upgrade` lần 2 | Pro Max 18.5, 2 simulator tạm | Cài mới, nạp, màn hình đầu sau nâng cấp đạt; 4 khóa UserDefaults còn nguyên. **Đọc lại trượt ở cookie** (`[]`) dù cả hai kho đều có cookie thử trên đĩa | WebKit chỉ nạp cookie đã lưu của một kho sau khi có web view dùng kho đó tải trang (đo trên simulator tạm: có cookie trên đĩa, `allCookies()` vẫn trả `[]` cho tới khi một web view của kho tải xong). App luôn có web view ở cả hai khung nên người dùng không gặp. Bài đọc lại giờ dùng một web view của app tải một trang trống rồi mới đọc cookie. Chạy lại riêng bài đọc lại trên simulator nâng cấp đó: đạt |
| 11 | `release screenshots upgrade` (băm `b684db08c1d0de61`) | Pro Max 18.5 | **QA06-10 trượt**: “trình sửa cặp chưa đóng”. Ảnh QA: đạt. `upgrade` bị dừng giữa chừng để sửa | Ảnh quay màn hình cho thấy hộp thoại “Đã có cặp giống hệt”: cặp “QA06 Release” còn sót trong kho thật từ lượt 8, vì lượt đó trượt trước bước dọn. App từ chối lưu trùng là đúng. Nhóm release giờ chạy app Release trên một simulator tạm mới cài; cặp sót đã được xóa khỏi simulator Pro Max |
| 12 | Chuỗi cuối lần 2 (băm `a206920f64c581bd`), 22:44–01:50 ngày 22–23/12, đủ 7 bước như mục 6.1 | Pro Max 18.5, SE 18.1, iPhone 17 Pro Max 26.3, Pro Max 18.0 | Pro Max 18.5 và SE: mọi nhóm đạt (hồi quy 219 · 204 · 0 · 15 trên mỗi máy; perf 10/10; QA03-01 3/3 và 10/10; release, ảnh, nâng cấp đạt). Archive có ký dừng ở lỗi thiếu Team, archive không ký thành công. **iOS 26.3: 219 · 202 · 2 trượt · 15. iOS 18.0: 219 · 203 · 1 trượt · 15** | Ba lượt trượt ở dòng 13–15. Vì mã đã sửa sau chuỗi này, toàn bộ chuỗi được chạy lại trên mã cuối (mục 6.1) |
| 13 | QA04-01 trong chuỗi lần 2 | iPhone 17 Pro Max 26.3 | **Trượt**: không thấy nút Cancel/Hủy trên thanh điều hướng để đóng ô tìm | iOS 26 đặt ô tìm của `UISearchController` ngay trên bàn phím, đóng bằng nút tròn “đóng”. Test dùng `closeSearch`, nhận cả hai kiểu (mục 4, ý 9) |
| 14 | QA02 trong chuỗi lần 2 | iPhone 17 Pro Max 26.3 | **Trượt**: sau cú vuốt từ mép trái, B không quay về trang 1 | 10 cách vuốt khác nhau trong DuoBrowse: 0/10. App đối chứng chỉ có một `WKWebView` trơn (`allowsBackForwardNavigationGestures`): 1/4 khi vuốt nhanh toàn màn hình, 0/3 ở nửa dưới, 0 ở tốc độ mặc định và chậm trên iOS 26.3; 6/6 trên iOS 18.5. Kết luận: giới hạn của thao tác tổng hợp trên simulator iOS 26.3, không chứng minh được là lỗi app, cũng không chứng minh được là app đúng. Bước này ghi là lỗi dự kiến trên iOS 26 và cần thử tay (mục 4, ý 9; QA06-02) |
| 15 | `DuoBrowseUITests.testClearingDataOfAAfterSwapResetsOnlyA` trong chuỗi lần 2 | Pro Max 18.0 | **Trượt**: “Không thấy nút Xong/Done” | Khung hình video cho thấy thẻ hướng dẫn một lần của hệ thống về gõ bằng cách vuốt (“Speed up your typing by sliding your finger…”, nút Continue) phủ lên thanh phụ kiện của bàn phím. Hai lần chạy thử sau đó, trên chính simulator này và trên một simulator 18.0 tạm mới tạo, không thấy thẻ này và nút Xong hiện bình thường. Không sửa mã; kết quả trên 18.0 ở mục 6.1 |
| 16 | Kiểm tra riêng QA04-01 và QA02 sau khi sửa dòng 13–14 | iPhone 17 Pro Max 26.3 (simulator vừa khởi động), Pro Max 18.5 | 26.3: QA02 đạt, có 1 lỗi dự kiến. **QA04-01 trượt ở bước đầu**: “Menu không có Thêm dấu trang”. 18.5: cả hai đạt | Cây trợ năng và video lúc trượt: menu ⋯ không mở dù test đã chạm, ngay sau khi app vừa khởi động. Test chạm lại một lần nếu chưa có menu nào mở (`showMenu`, mục 4, ý 10) |
| 17 | QA04-01 sau khi sửa dòng 16 | iPhone 17 Pro Max 26.3 | Menu mở được. **Trượt ở trình sửa cặp**: gõ vào ô “Tên cặp” khi ô chưa nhận bàn phím. Video lúc trượt còn cho thấy **lỗi app**: lời nhắc “Chưa có cặp website nào…” đè lên hàng “Tạo cặp” | (a) `tapToType`: chờ bàn phím, chạm lại một lần nếu chưa hiện (mục 4, ý 10). (b) Sửa app: lời nhắc thành chân của phần danh sách; QA04-01 kiểm thêm lời nhắc nằm dưới hàng “Tạo cặp” (mục 4, ý 2) |
| 18 | Kiểm tra riêng sau mọi sửa | 26.3: toàn bộ `QA04UITests` (8 bài) và QA02. 18.5 và SE: QA04-01 và QA04-08 | 26.3: 9/9 đạt (QA02 có 1 lỗi dự kiến). 18.5: 2/2. SE: 2/2 | Đếm trong log: `showMenu` không phải chạm lại lần nào; `tapToType` chạm lại 1 lần ở ô “Tên cặp” trên SE |

## 7. Ma trận QA06

Loại kiểm thử:

- **Unit**: logic thuần, không có web view.
- **WebKit**: unit test chạy trong app, dùng `WKWebView` và kho WebKit thật (`WebKitSessionTests`, `PaneTabsTests`, `SplitBrowserControllerTests`, `PerformanceCountingTests`, `UpgradeCheckTests`).
- **UI**: XCUITest trên simulator, bản Debug với trang thử cục bộ, trừ QA06-10 (bản Release, trang thật).
- **Tay**: người thử trực tiếp.
- **Máy thật**: iPhone thật.

Kết quả là của các lượt trên mã cuối (mục 6.1), trên **simulator**. Một mục chỉ PASS khi mọi bài liệt kê đều đạt. Phần chưa được bài nào kiểm thì ghi riêng, không gộp vào PASS. Bài có lỗi dự kiến (`XCTExpectFailure`) được `.xcresult` đếm riêng (“Expected Failure”), không vào cột đạt hay trượt; phần bị ghi là lỗi dự kiến được ghi là chưa kiểm được.

### QA06-01 · Cài mới và nâng cấp — **PASS (simulator)**

| Hạng mục | Loại | Bài | Kết quả |
| --- | --- | --- | --- |
| Mở lần đầu sau khi cài mới: hai tab thường trống ở trang bắt đầu, 50/50, A trên, không tự mở địa chỉ nào | UI | `QA06UITests.testQA06_01_FirstScreenAfterInstall` (fresh), simulator tạm mới tạo | PASS |
| Bản 05 thật (`git archive 426755e`, build ở thư mục tạm), mở một lần, nạp dữ liệu mẫu, cài đè bản 06 cùng Bundle ID, không gỡ app | script | `scripts/qa06.sh upgrade` | PASS |
| UUID A/B, thứ tự và tỉ lệ (B trên 65%), dấu trang từng hồ sơ, lịch sử A bật và B tắt, mục lịch sử đã lưu, hai cặp với cặp ghim đứng đầu, cookie thử còn hạn của A chỉ ở A và của B chỉ ở B | WebKit | `UpgradeCheckTests.testVerifySampleData` | PASS |
| Mọi khóa UserDefaults của bản cũ còn nguyên giá trị sau khi cài đè và mở bản mới | script | so sánh trước/sau trong `upgrade` | PASS |
| Màn hình đầu sau nâng cấp: B trên 65%, cặp ghim hiện trên trang bắt đầu, nhưng tab vẫn mới và trống: không khôi phục URL tab, form hay phiên riêng tư | UI | `testQA06_01_FirstScreenAfterInstall` (upgraded) | PASS |

Phạm vi: dữ liệu mẫu được nạp bằng mã lưu trữ của chính bản 05, chạy trong tiến trình test, không qua thao tác giao diện. “Không tự kết nối” được kiểm bằng việc không địa chỉ nào được mở; lưu lượng mạng không được đo.

### QA06-02 · Hai khung — **PASS (simulator)**, trừ bàn phím tiếng Việt thật và vuốt quay lại trên iOS 26

| Hạng mục | Loại | Bài | Kết quả |
| --- | --- | --- | --- |
| A đọc giữa bài, B gõ chữ tiếng Việt có dấu (“Đang soạn ở B”) vào form; 35/65, đổi chỗ, phóng to, chia lại, xoay ngang rồi dọc; không tải lại, giữ bản nháp, điểm đọc, lịch sử Quay lại/Tiến | UI | `QAUITests.testQA01_…` | PASS |
| Bản nháp ô địa chỉ giữ qua đổi tab và đổi bố cục | UI | `QA03UITests.testQA03_01_…`, `QAUITests.testQA04_…` | PASS |
| Mốc 25/35/49/50/51/65/75, kẹp ở 25% và 75%, chạm đúp chia đều, nút Chia đều, lưu tỉ lệ và mở lại app | UI | `QAUITests.testQA03_DividerMarksSnapDoubleTapAndSavedRatio` | PASS |
| Kéo bị hủy trả về bố cục trước khi kéo | Unit | `SplitLayoutTests.testCancelledDragRestoresLayoutBeforeDrag` | PASS |
| Lần chạm đầu ở khung chưa chọn có tác dụng; cử chỉ gần thanh chia, kể cả vuốt từ mép trái, không kéo thanh chia | UI | `QAUITests.testQA02_…` | PASS (cả bốn máy) |
| Vuốt từ mép trái trong web view để quay lại trang trước | UI | `QAUITests.testQA02_…` | PASS trên iOS 18.0, 18.1, 18.5. **iOS 26.3: chưa kiểm được.** Bước này ghi là lỗi dự kiến vì cú vuốt do XCUITest tổng hợp không kích hoạt được thao tác Quay lại, kể cả ở app đối chứng chỉ có một `WKWebView` (mục 6.2, dòng 14). Cần thử tay |
| B dưới 65% → đổi chỗ thành B trên 65% → xoay ngang thành B trái 65% | UI | `QA04UITests.testQA04_02_…` (qua cặp), `QAUITests.testQA01_…` | PASS |
| 20 vòng kéo, đổi chỗ, phóng to, chia lại không tải lại trang | UI, Unit | `QAUITests.testQA03_TwentyCycles…`, `SplitLayoutTests.testTwentyDragSwapMaximizeCycles…` | PASS |
| Bàn phím mở, chuyển ô nhập, chuyển hướng, xoay, phóng to giữ chữ đã gõ và tỉ lệ đã chọn | UI | `QAUITests.testQA04_…`, `DuoBrowseUITests.testKeyboardKeepsFieldVisibleAndRestoresExactLayout` | PASS |
| Chuyển nền rồi quay lại, xoay giữ trang | UI | `DuoBrowseUITests.testRotationAndBackgroundingKeepPagesAndAxisFollowsOrientation` | PASS |
| Xoay ngang phải | — | Các bài chỉ xoay sang ngang trái. Ngang phải mới có trong Info.plist (mục 8.1) | CHƯA CHẠY |
| Gõ tiếng Việt bằng bộ gõ thật (Telex/VNI, chữ đang ghép) | Máy thật | XCUITest gõ thẳng ký tự có dấu, không qua bộ gõ | BỊ CHẶN (QA06-09) |

### QA06-03 · Điều hướng thật và lỗi — **PASS (simulator)**, trừ từ khóa tiếng Việt trên mạng thật

| Hạng mục | Loại | Bài | Kết quả |
| --- | --- | --- | --- |
| Hai trang HTTPS công khai khi có mạng (example.com ở A, www.iana.org ở B), bản Release | UI | `QA06UITests.testQA06_10_…` | PASS |
| Liên kết, Quay lại/Tiến chỉ đổi đúng khung | UI | `QAUITests.testQA01_…` | PASS |
| Địa chỉ và từ khóa tiếng Việt: ký tự Việt trong URL được mã hóa, từ khóa thành tìm kiếm Google đã mã hóa | Unit | `AddressClassifierTests` (19 bài) | PASS |
| Gửi từ khóa tiếng Việt tới Google thật | — | Không gửi truy vấn thật từ test | CHƯA CHẠY |
| Chuyển hướng (server và phía client) cập nhật địa chỉ đúng | UI, WebKit | `QA04UITests.testQA04_06_…`, `PerformanceCountingTests.testClientRedirect…`, `LibraryModelTests.testAServerRedirect…` | PASS |
| Dừng, Tải lại, tải chậm, lỗi ở một khung khi khung kia đang tải | UI | `QAUITests.testQA05_ProgressStopReloadAndErrorsStayInTheirPane` | PASS |
| `target=_blank` mở một lần trong chính khung đó; popup bằng script bị chặn | UI | `DuoBrowseUITests.testTargetBlankOpensOnceInSourcePaneAndScriptPopupIsBlocked` | PASS |
| Hộp thoại JavaScript là hộp thoại gốc của đúng khung | UI | `DuoBrowseUITests.testJavaScriptConfirmUsesNativeDialogForThatPane` | PASS |
| Lỗi mạng một bên (trang thử giả lập), chỉ bên lỗi có thông báo và nút Thử lại | UI, Unit | `QA04UITests.testQA04_06_…`, `AddressClassifierTests.testOfflineError…` | PASS |
| Mất tiến trình WebContent: báo đúng tab, Thử lại mở lại trang cuối | WebKit | `PaneTabsTests.testContentProcessTermination…`, `WebKitSessionTests.testRetryAfterContentProcessTermination…` | PASS |
| POST: không tự gửi lại form; lỗi của form không có Thử lại | Unit | `AddressClassifierTests.testOfflineErrorOffersRetryOnlyForNonFormNavigation`, `LibraryModelTests.testFormSubmissions…` | PASS |
| Không mở app ngoài; scheme nguy hiểm bị chặn và không thành tìm kiếm | Unit, UI | `AddressClassifierTests.testDangerousSchemes…`, `…testOtherAppSchemes…`, `DuoBrowseUITests.testBlockedAddressesShowBannerOnlyInThatPane` | PASS |
| HTTPS, ATS, TLS: không có ngoại lệ ATS trong gói; HTTP được báo và có lối sang HTTPS; lỗi chứng chỉ được báo | Gói, Unit | mục 8.1, `AddressClassifierTests.testInsecureHTTP…`, `…testHostAndSecurityErrors` | PASS |

### QA06-04 · Tab và riêng tư — **PASS (simulator)**, trừ ảnh app switcher thật

| Hạng mục | Loại | Bài | Kết quả |
| --- | --- | --- | --- |
| Cookie giả cùng tên ở bốn kho A thường, B thường, A riêng tư, B riêng tư: tách biệt hoàn toàn | WebKit | `PaneTabsTests.testPrivateTabsShareOneStorePerPaneAndAllFourStoresStayIsolated`, `WebKitSessionTests.testSameCookieIsIsolatedPerProfile…`, `SplitBrowserControllerTests.testTheSameAddressInBothProfilesNeverSharesCookies` | PASS |
| Đóng tab đang tải, đóng tab có hộp thoại đang mở, callback muộn của tab nền | WebKit | `PaneTabsTests.testClosingABackgroundTabWhileItLoads…`, `…testClosingATabWithAnOpenDialogFinishesItOnce`, `…testBackgroundTabCallbacksNeverReachTheUI` | PASS |
| Đóng tab riêng tư cuối: rời chế độ riêng tư, về tab thường trước đó | Unit, WebKit, UI | `TabCollectionTests`, `PaneTabsTests.testClosingTheLastPrivateTab…`, `QA03UITests.testQA03_06_…`, `QA06UITests.testQA06_10_…` (Release) | PASS |
| Lớp che riêng tư khi app rời tiền cảnh: có khi còn tab riêng tư, gỡ khi quay lại | WebKit | `SplitBrowserControllerTests.testPrivacyCoverIsShownOnlyWhileAPrivateTabExistsAndRemovedOnReturn` | PASS |
| Ảnh xem trước thật trong app switcher | Máy thật | Ảnh do hệ thống chụp, XCUITest không xem được | BỊ CHẶN (QA06-09) |
| Không lộ dấu riêng tư xuống đĩa hay UserDefaults; tab riêng tư chỉ ở bộ nhớ, có dấu hiệu rõ | WebKit, UI | `SplitBrowserControllerTests.testPrivateMarkerNeverReachesDiskOrDefaults`, `QA03UITests.testQA03_06_…` | PASS |
| Log không chứa URL hay nội dung | Đọc mã | `Logger` chỉ ghi tên khung và mã lỗi (mục 8.2) | PASS (đọc mã) |

### QA06-05 · Dữ liệu — **PASS (simulator)**

| Hạng mục | Loại | Bài | Kết quả |
| --- | --- | --- | --- |
| Thêm, sửa, tìm không dấu, xóa dấu trang; chặn URL nhạy cảm | Unit | `LibraryModelTests` (25 bài) | PASS |
| Dấu trang và lịch sử từng hồ sơ trên giao diện | UI | `QA03UITests.testQA03_04_…`, `…testQA03_05_…` | PASS |
| Lịch sử mặc định tắt, bật không ghi bù, chỉ trang GET HTTPS thành công, xóa và tắt chặn callback muộn | Unit | `ProfileLibraryTests` | PASS |
| Giới hạn số mục lịch sử | Unit | `ProfileLibraryTests.testHistoryLimitIsApplied` kiểm cơ chế với giới hạn 3. Giới hạn thật 500 là hằng số `HistoryLog.defaultLimit`, không có bài ghi đủ 500 mục | PASS (cơ chế) |
| Hết dung lượng (lỗi ghi giả lập), tệp hỏng, tệp của phiên bản mới hơn: báo lỗi, không ghi đè, giữ dữ liệu trong bộ nhớ, thử lại được | Unit | `ProfileLibraryTests`, `PairLibraryTests` (thư mục thử riêng, không làm đầy ổ thật) | PASS |
| Xóa dữ liệu A giữ dấu trang, cặp và toàn bộ B, kể cả sau khi đổi chỗ | WebKit, UI | `PaneTabsTests.testClearingPaneA…`, `SplitBrowserControllerTests.testClearingAPaneKeepsSavedPairs`, `QA03UITests.testQA03_07_…`, `DuoBrowseUITests.testClearingDataOfAAfterSwapResetsOnlyA`, `QA04UITests.testQA04_07_…` | PASS |

### QA06-06 · Cặp website — **PASS (simulator)**

| Hạng mục | Loại | Bài | Kết quả |
| --- | --- | --- | --- |
| Tạo, tìm không dấu, ghim, sửa, hủy, mở lại app, xóa; lời nhắc khi chưa có cặp nằm dưới hàng “Tạo cặp”, không đè lên (lỗi đã sửa, mục 4, ý 2) | UI | `QA04UITests.testQA04_01_…` | PASS |
| Lưu hai trang đang mở với B trên 65%; mở khi A đang phóng to: thoát phóng to, B trên 65%, đúng hai hồ sơ; xoay ngang thành B trái | UI | `QA04UITests.testQA04_02_…` | PASS |
| Không ghi đè tab có bản nháp hay lịch sử | UI, Unit | `QA04UITests.testQA04_03_…`, `WebsitePairTests.testOpeningNeverOverwritesABusyOrDraftedTab` | PASS |
| Mở lại cặp đang hiển thị 20 lần và chạm đúp: số tab và lượt tải tăng 0 | UI, WebKit | `QA04UITests.testQA04_04_…`, `PerformanceCountingTests.testOpeningTheDisplayedPairAgainCreatesNoTabsOrNavigations` | PASS |
| Tab riêng tư ở bất kỳ khung nào, kể cả khung đang bị ẩn, ẩn và chặn mọi lệnh cặp | UI, WebKit | `QA04UITests.testQA04_05_…`, `SplitBrowserControllerTests.testAPrivateTabInEitherPane…` | PASS |
| Một bên lỗi sau khi mở chỉ được thử lại ở chính bên đó | UI, WebKit | `QA04UITests.testQA04_06_…`, `PaneTabsTests.testAFailedPairPageIsRetriedOnlyInItsOwnTab…` | PASS |
| Lưu, mở cặp với trang HTTPS thật trên bản Release | UI | `QA06UITests.testQA06_10_…` | PASS |

### QA06-07 · Giao diện và trợ năng — **PASS (simulator, tự động)**; VoiceOver bằng tay BỊ CHẶN

| Hạng mục | Loại | Bài | Kết quả |
| --- | --- | --- | --- |
| Giao diện tối, Reduce Motion: đổi chỗ, phóng to, chia lại đúng; khung ẩn ra khỏi thứ tự đọc | UI | `QAUITests.testQA06_DarkAppearanceAndReduceMotionKeepLayoutCorrect` | PASS |
| Cỡ chữ trợ năng lớn: thanh công cụ dùng được, nút Hủy ≥ 44 pt trong màn hình | UI | `QAUITests.testQA06_LargeDynamicTypeKeepsToolbarUsable` | PASS |
| Tối, chữ lớn, Reduce Motion: menu, danh sách cặp, trình sửa; nhãn VoiceOver đọc tên, thứ tự, phần trăm | UI | `QA04UITests.testQA04_08_…` | PASS |
| Nhãn VoiceOver của thanh chia: bước 5%, đổi chỗ giữ tên và tỉ lệ | WebKit | `SplitBrowserControllerTests.testVoiceOverStepsFivePercent…` | PASS |
| Màn hình Quyền riêng tư mở được từ cả hai khung, đọc tới đoạn cuối, không chạm tới trang | UI | `QA06UITests.testQA06_PrivacyInfo…` | PASS |
| Ô địa chỉ, thanh chia, bàn phím trên màn nhỏ (SE) và màn lớn (Pro Max) | UI | toàn bộ bộ UI chạy trên cả hai máy (mục 6.1) | PASS |
| Tự xem ảnh chụp: chữ bị cắt, nút chồng nhau, khung trắng | Tay (xem ảnh) | mục 11 | PASS, kèm ghi chú ở mục 11 |
| Thư viện (dấu trang, lịch sử) khi bàn phím mở trên màn nhỏ | — | Có bài dùng ô tìm của danh sách cặp khi bàn phím mở (QA04-01), chưa có ảnh riêng cho thư viện | CHƯA CHẠY (ảnh) |
| VoiceOver bằng tay | Máy thật | Simulator không có VoiceOver | BỊ CHẶN (QA06-09) |

### QA06-08 · Hiệu năng — **PASS (simulator)** cho các kiểm tra đếm; không có số đo máy thật

| Hạng mục | Loại | Bài | Kết quả |
| --- | --- | --- | --- |
| Chuỗi chỉ đổi tiến độ không sắp xếp lại cặp, không tra dấu trang | WebKit | `PerformanceCountingTests.testProgressOnlyUpdates…`, `…testRealLoadsStopErrorsAndRetry…WithoutResortingPairs`, `…testPairListDoesNotSearchAgainWhenTabsChange` | PASS |
| Kéo không lưu bố cục theo từng bước (chỉ lưu khi thả tay), không tải lại, không bố trí lại khi khung không đổi | WebKit | `PerformanceCountingTests.testDividerDragDoesNotRelayoutPanes…` | PASS |
| Cửa sổ nằm ngang đổi mô tả vị trí trong cặp ghim (trái/phải) | WebKit | `PerformanceCountingTests.testOnlyOneStartPageShowsTheTopThreePinnedPairs` | PASS |
| 2 → 4 → 8 → 2 tab, ba vòng; tab đã đóng được giải phóng | WebKit | `PerformanceMeasurementTests.testMemoryWithTwoFourAndEightTabsThreeRounds` (nhóm perf), `PaneTabsTests.testTwentyOpenSwitchCloseCycles…`, `PerformanceCountingTests.testMemoryWarning…ReleaseClosedTabs` | PASS |
| Bộ đo dài của bản 05 (nhàn rỗi 60 s, kéo, tiến độ, bộ nhớ, thư viện; QA05 UI) | WebKit, UI | `scripts/qa06.sh perf` | xem mục 6.1 và 10 |
| So sánh với số của bản 05 | — | Chỉ so khi cùng máy, cùng cấu hình và cùng cách chạy; xem mục 10 | — |

### QA06-09 · iPhone 16 Pro Max thật — **BỊ CHẶN**

Không có iPhone nào kết nối với Mac này (`devicectl list devices`: không có thiết bị) và Mac chưa có Team để ký. Chưa kiểm: cảm ứng thật, bàn phím tiếng Việt, xoay, lớp che riêng tư trong app switcher, chuyển nền, video nội tuyến, mạng thật, RAM của app và WebContent, hitch và ProMotion, năng lượng, trạng thái nhiệt, lượt 10 phút của bản 05, chọn tệp trong form web (mục 13, ý 2), vuốt quay lại trên iOS 26 (mục 13, ý 3), lần chạm đầu sau khi mở app (mục 13, ý 10). Danh sách thử cho người có máy nằm ở [DUOBROWSE-06-DISTRIBUTION.md](DUOBROWSE-06-DISTRIBUTION.md), mục 6.

### QA06-10 · Bản Release — **PASS trên simulator**; trên thiết bị BỊ CHẶN

| Hạng mục | Loại | Bài | Kết quả |
| --- | --- | --- | --- |
| Build Release cho simulator và cho iphoneos (không ký); kiểm tra gói, không còn phần kiểm thử | Gói | `scripts/qa06.sh release` (mục 8.1) | PASS |
| App Release khởi động thường (không cờ kiểm thử, không debugger) trên simulator mới cài; hai trang HTTPS thật; lưu và mở cặp; tab riêng tư; đóng hẳn và mở lại: không khôi phục tab, không còn phiên riêng tư; cặp đã lưu vẫn còn | UI | `QA06UITests.testQA06_10_…` | PASS |
| App Release trên iPhone thật | Máy thật | cần Team và máy | BỊ CHẶN |

## 8. Đóng gói và quyền riêng tư

### 8.1 Gói app thực tế

Kiểm tra trên gói đã build (không chỉ đọc mã nguồn), bằng `scripts/qa06.sh release`, cho cả bản Release simulator và bản Release iphoneos không ký:

| Mục | Release simulator | Release iphoneos (không ký) |
| --- | --- | --- |
| Tên, Bundle ID, phiên bản | DuoBrowse · `io.github.lahieuphong.DuoBrowse` · 1.0 (1) | như bên trái |
| iOS tối thiểu, thiết bị | 17.0 · `UIDeviceFamily` [1] (iPhone) | như bên trái, thêm `UIRequiredDeviceCapabilities` arm64 |
| Hướng (`UISupportedInterfaceOrientations~iphone`) | dọc, ngang trái, ngang phải | như bên trái |
| Launch screen | có (`UILaunchScreen`) | có |
| Icon | `CFBundleIconName` AppIcon, `Assets.car` có | như bên trái |
| `PrivacyInfo.xcprivacy` | có, `plutil -lint` hợp lệ | có, hợp lệ |
| Khóa xin quyền (`…UsageDescription`), `UIBackgroundModes` | không có | không có |
| `ITSAppUsesNonExemptEncryption`, ngoại lệ ATS | không có | không có |
| Dấu vết kiểm thử trong file chạy | không có | không có |
| Chữ ký | ad-hoc của simulator | **không ký** (không có `_CodeSignature`), không cài được lên iPhone |
| dSYM | — | `DuoBrowse.app.dSYM` được tạo |

- Ảnh gốc của icon: `AppIcon.png` 1024×1024, RGB, không có kênh alpha, một kích thước dùng chung. Đã xem: nền xanh chuyển màu với hai khung A và B. Giữ nguyên.
- Dấu vết kiểm thử được dò bằng `grep -a` trên file chạy, với các chuỗi: `duobrowse-test`, `-DuoBrowseUITesting`, `DuoBrowseKeepLayout`, `duobrowse.test`, `injectStateForTesting`, `simulateDividerDrag`, `swapForTesting`, `setInspectable`, `Trang thử nghiệm`, `DUOBROWSE_`. Không chuỗi nào có trong bản Release.
  - `TestPages.swift` nằm trọn trong `#if DEBUG`.
  - `isInspectable` chỉ bật trong `#if DEBUG`.
  - Đối số UI test chỉ có tác dụng ở bản DEBUG.
  - Signpost của `PerfProbe` (tên cố định) vẫn có ở cả hai cấu hình, đúng thiết kế của bản 05. Signpost không mang URL hay nội dung.

### 8.2 Dữ liệu đi đâu

| Loại | Ở đâu | Ra khỏi iPhone? |
| --- | --- | --- |
| UUID hai hồ sơ, thứ tự và tỉ lệ khung | UserDefaults của app | Không |
| Dấu trang, lịch sử (mặc định tắt, tối đa 500 trang HTTPS), cặp website | `Application Support/DuoBrowse`, loại khỏi bản sao lưu, không đồng bộ iCloud | Không |
| Cookie, bộ nhớ đệm, localStorage của website | Kho WebKit riêng của từng hồ sơ (A thường, B thường); tab riêng tư chỉ dùng kho trong RAM | Không, trừ khi chính website gửi đi như mọi trình duyệt |
| Chữ gõ vào ô địa chỉ không phải là địa chỉ | Thành URL tìm kiếm Google, **chỉ khi người dùng bấm Đi** | Có: gửi tới Google như một lần mở trang do người dùng chọn |
| Trang người dùng mở | Kết nối thẳng từ WebKit tới website | Có: lưu lượng duyệt web do người dùng chủ động |
| Nhật ký hệ thống (`Logger`) | Chỉ tên khung (A/B) và mã lỗi; không URL, không nội dung | Không |

- App không có SDK bên thứ ba, phân tích hành vi, quảng cáo, tài khoản hay báo cáo lỗi gửi đi.
- App không xin quyền vị trí, danh bạ, ảnh, camera hay micro. Website xin camera hoặc micro thì luôn bị từ chối (`requestMediaCapturePermission` trả về `.deny`).
- **Manifest khớp với mã.** `PrivacyInfo.xcprivacy` khai báo UserDefaults với lý do CA92.1, không tracking, danh sách dữ liệu thu thập rỗng. Rà mã nguồn không thấy API “required reason” nào khác: không đọc thời điểm tệp, dung lượng đĩa, thời gian khởi động máy hay danh sách bàn phím.
- **App Privacy trong App Store Connect là việc của chủ sở hữu.** Khai báo đó không suy ra được chỉ từ manifest. Theo tài liệu Apple, dữ liệu chỉ nằm trên máy không tính là “thu thập”, và lưu lượng tới website người dùng tự mở thuộc ngoại lệ dành cho trình duyệt. Vì vậy câu trả lời có thể là “Data Not Collected”, nhưng chủ sở hữu phải tự xác nhận, nhất là phần truy vấn gửi tới Google. Xem [DUOBROWSE-06-DISTRIBUTION.md](DUOBROWSE-06-DISTRIBUTION.md), mục 4.

### 8.3 Lối vào chính sách trong app và việc còn thiếu

- App có lối vào **Quyền riêng tư** trong menu Thêm. Nội dung là văn bản nằm trong app, đúng với hành vi thật ở bảng trên.
- **Thiếu, phải hoàn tất trước khi gửi App Review:**
  - URL chính sách quyền riêng tư công khai (bản nháp ở DISTRIBUTION mục 9).
  - Liên kết từ app tới URL đó, sau khi URL đã được xác minh.
  - URL hỗ trợ.
  - Bản 06 cố ý không chèn tên miền, email hay tên pháp nhân giả nào vào app.

## 9. Ký, archive và cài lên iPhone

Mac kiểm thử có 0 danh tính ký, 0 provisioning profile, không có Team và không có iPhone kết nối. Bản 06 không đăng nhập tài khoản, không tạo chứng chỉ, không đăng ký thiết bị và không dùng `-allowProvisioningUpdates`.

| Bước | Lệnh | Kết quả |
| --- | --- | --- |
| Archive có ký (cấu hình hiện tại: ký tự động, Team trống) | `xcodebuild archive -configuration Release -destination 'generic/platform=iOS' -archivePath …/DuoBrowse-RC1.xcarchive` | **ARCHIVE FAILED** (mã 65), đúng như dự kiến. Lỗi nguyên văn: `error: Signing for "DuoBrowse" requires a development team. Select a development team in the Signing & Capabilities editor. (in target 'DuoBrowse' from project 'DuoBrowse')`. Không có archive nào được tạo |
| Archive không ký, chỉ để xem cấu trúc | như trên, thêm `CODE_SIGNING_ALLOWED=NO`, đường dẫn `…/DuoBrowse-RC1-unsigned.xcarchive` | **ARCHIVE SUCCEEDED** |
| Build Release iphoneos không ký | `scripts/qa06.sh release` | BUILD SUCCEEDED, kiểm tra gói ở mục 8.1 |

**Nội dung archive không ký** (đã kiểm):

- `Info.plist` của archive: `io.github.lahieuphong.DuoBrowse`, 1.0 (1), kiến trúc arm64. Không có danh tính ký hay Team.
- `Products/Applications/DuoBrowse.app` (1,3 MB): file chạy arm64, `Info.plist` với iOS tối thiểu 17.0 và `UIRequiredDeviceCapabilities` arm64, `Assets.car`, ảnh icon, `PrivacyInfo.xcprivacy` (`plutil -lint` OK). Không có `_CodeSignature`, không có `embedded.mobileprovision`. Không chứa chuỗi kiểm thử nào trong danh sách ở mục 8.1.
- `dSYMs/DuoBrowse.app.dSYM` (4,4 MB): UUID `6BBD1A65-8D84-3B85-9493-0D8EA73E5B54` (arm64), trùng UUID của file chạy trong app. Đây là archive tạo ở bước 2 của mục 6.1, từ mã cuối.
- `codesign --verify --strict --verbose=2` trên app: `code object is not signed at all`. Đúng với một archive không ký.

**Phân biệt các loại sản phẩm:**

| Sản phẩm | Có trong 06? | Cài lên iPhone được? |
| --- | --- | --- |
| Build simulator (Debug, Release) | Có | Không. Chỉ chạy trên simulator |
| Build Release iphoneos không ký | Có | Không |
| Archive không ký | Có (chỉ trong thư mục kết quả, không commit) | Không. Không dùng để phân phối: sau khi chọn Team, tạo archive mới có ký từ đúng mã đó |
| Archive ký phát triển (Apple Development) | **Không**: bị chặn vì không có Team | Có, trên máy đã đăng ký trong Team. Ký lại được khi Distribute |
| Bản đã tải lên và được App Store Connect xử lý | **Không** | Qua TestFlight. Đây là bước duy nhất được Apple kiểm tra |

Không có tệp `.ipa` nào được tạo. Archive không ký không phải bản cài được.

**Cách cài lên iPhone của bạn:** theo [DUOBROWSE-06-DISTRIBUTION.md](DUOBROWSE-06-DISTRIBUTION.md), mục 2: ghép đôi iPhone, bật Developer Mode, đăng nhập Apple Account trong Xcode, chọn Team (Personal Team là đủ), giữ ký tự động, rồi Run.

## 10. Số liệu bản 05 còn thiếu

**Số đếm của bản 05, giữ nguyên làm lịch sử** (DUOBROWSE-05-PERFORMANCE.md, mục 9):

- Pro Max (iOS 18.5): 180 unit test (6 bỏ qua) và 33 UI test (4 bỏ qua), 0 lỗi.
- SE (iOS 18.1), lần 1: 1 lỗi trên 203 bài chạy (QA03-01). Lần 2: 0 lỗi.
- 10 bài bỏ qua là bộ đo dài, chỉ chạy khi có `TEST_RUNNER_DUOBROWSE_PERF=1`.

**Bản 06 thêm 6 bài:** 2 unit (`UpgradeCheckTests`) và 4 UI (`QA06UITests`). Bộ thường của 06 có 182 unit test (8 bỏ qua: 6 bài đo dài, 2 bài nâng cấp) và 37 UI test (7 bỏ qua: 4 bài QA05, 3 bài QA06 cần biến môi trường). Mọi bài bỏ qua trong bộ thường đều được chạy riêng ở nhóm `perf`, `upgrade`, `release` hoặc `screenshots` (mục 6.1).

**Phần bản 05 chưa đo được:**

| Mục của bản 05 | Bản 06 |
| --- | --- |
| Energy Impact, Power Profiler, trạng thái nhiệt sau 10 phút, pin sau 30 phút | **BỊ CHẶN**: cần iPhone thật. Không suy ra từ simulator |
| Bộ nhớ app, WebContent, Networking, GPU với 2/4/8 tab trên máy thật; cảnh báo bộ nhớ thật | **BỊ CHẶN**: cần iPhone thật. Trên simulator, nhóm `perf` chạy lại `testMemoryWithTwoFourAndEightTabsThreeRounds` (mục 6.1) |
| Hitch khi kéo thanh chia ở 120 Hz (ProMotion) | **BỊ CHẶN**: cần iPhone thật. Bản 05 ghi rằng `XCTHitchMetric` chỉ có từ iOS 26. Bản 06 đã chạy `QA05UITests.testDividerDragMetrics` (có `XCTHitchMetric`) trên iPhone 17 Pro Max, iOS 26.3: bài đạt, 5 lượt, nhưng kết quả **không có giá trị hitch nào**, chỉ có CPU, bộ nhớ, signpost và thời gian. Simulator không cung cấp số đo hitch, nên không có số hitch nào trong báo cáo này. Các số đo khác của lượt đó (CPU app 2,81 s mỗi lượt 4 chu kỳ kéo, bộ nhớ đỉnh khoảng 57 MB) chỉ là số simulator |
| So sánh thời gian và CPU với bản 05 | Không so. Nhóm `perf` của 06 chạy bộ đo dài trong một lệnh chung với QA05 UI, còn bản 05 chạy từng bài một lệnh riêng; tải của Mac cũng khác. Số của 06 chỉ dùng để thấy bộ đo còn chạy và còn đạt ngưỡng của chính nó |

## 11. Ảnh minh chứng

**Đây là ảnh QA của bản Debug với trang thử cục bộ** (“Trang thử nghiệm”, `local/page1`, mã `DOC-…`, tên miền giả `duobrowse.test`), riêng QA06-10 là bản Release với example.com và www.iana.org. **Không dùng làm ảnh App Store.** Ảnh App Store 6,9″ cần chụp riêng, bằng bản Release, với nội dung công khai được phép dùng, và chưa được làm (mục 13).

Ảnh không chứa dữ liệu cá nhân, tài khoản, cookie hay URL riêng. Ảnh nằm ngoài Git (mục 12).

Do `scripts/qa06.sh screenshots` chụp (`QA06UITests.testQA06_EvidenceScreenshots`), trên Pro Max 18.5 và SE 18.1:

| Ảnh | Nội dung | Đã xem |
| --- | --- | --- |
| `QA06-01-hai-khung-B-tren-65` | B trên 65%, A dưới 35%, hai trang thử, ô nhập trong trang | Đúng tỉ lệ, hai thanh đầu đủ nút, không chồng |
| `QA06-02-xoay-ngang-B-trai-65` | Xoay ngang: B bên trái 65% | Trục trái/phải đúng, hai khung đủ thanh đầu |
| `QA06-03-danh-sach-tab` | Bảng Các tab · Khung A: nhóm Thường (2) và Riêng tư, tab đang chọn có dấu, nút đóng từng tab, Đóng tất cả, nút + | Đọc đủ, không cắt chữ |
| `QA06-04-cap-ghim-tren-trang-bat-dau` | Trang bắt đầu có lối Cặp website và cặp ghim “Đọc song song” với hai hồ sơ | Đúng |
| `QA06-05-tab-rieng-tu` | B ở tab riêng tư: thanh đầu tím, biểu tượng mắt, số tab tô đặc. Lối Cặp website ẩn ở cả hai khung | Đúng hành vi QA04-05 |
| `QA06-06-quyen-rieng-tu` | Màn hình Quyền riêng tư mở từ khung B riêng tư, giao diện sáng | Đọc đủ. Vạch ngang ở dòng cuối là thanh Home của hệ thống nằm trên nội dung đang cuộn, không phải chữ bị gạch |
| `QA06-07-toi-chu-lon` | Giao diện tối, cỡ chữ trợ năng lớn, trang bắt đầu | Chữ lớn xuống dòng, không chồng nút |
| `QA06-08-menu-chu-lon`, `QA06-08b-cuoi-menu-chu-lon` | Menu Thêm ở chữ lớn: đầu menu và cuối menu sau khi cuộn. Lệnh không dùng được (Chia đều khi đã 50/50, Chia sẻ và Lưu cặp khi chưa có trang) mờ đi kèm lý do | Menu cuộn được; Quyền riêng tư ngay trên Xóa dữ liệu khung A (màu đỏ), mục cuối |
| `QA06-09-quyen-rieng-tu-chu-lon` | Quyền riêng tư ở chữ lớn, giao diện tối | Chữ xuống dòng, nút Xong chạm được |

Ghi chú riêng cho iPhone SE (màn 4,7″), cùng 10 ảnh:

- Ở tab riêng tư, biểu tượng mắt chiếm thêm chỗ nên ô địa chỉ rút gọn thành “local/pag…”. Đây là cách rút gọn bình thường của ô địa chỉ. Các nút Tải lại, Các tab và Thêm vẫn đủ và chạm được.
- Ở cỡ chữ lớn, tiêu đề lối tắt xuống dòng (“Trang thử nghiệm / 1”), ô tìm kiếm chỉ còn “Tìm kiếm…”. Không có chữ bị cắt giữa chừng hay nút chồng lên nhau.
- Menu Thêm ở chữ lớn dài hơn màn hình SE và cuộn được. Mục cuối vẫn là Xóa dữ liệu khung A, ngay sau Quyền riêng tư.
- Không có khung trắng hay khung mất thanh đầu ở ảnh nào.

QA06-10 (Release, Pro Max 18.5, simulator tạm) đính kèm thêm ba ảnh trong `.xcresult`: hai trang HTTPS thật ở hai khung; B ở tab riêng tư với example.com; màn hình sau khi đóng hẳn và mở lại (hai khung ở trang bắt đầu, mỗi khung một tab).

Mã `DOC-…` ở góc phải trên là nhãn cố định của trang thử, dùng để biết trang có bị tải lại hay không. Trên khung thấp, nhãn này có thể đè lên một dòng chữ của chính trang thử; đó là nội dung trang thử, không phải giao diện app.

## 12. Bằng chứng

Mọi bằng chứng nằm trong `qa-artifacts/06/` của bản làm việc. Thư mục này nằm trong `.gitignore` nên **không có trong Git**: log, `.xcresult`, `.xcarchive`, ảnh và DerivedData không được commit. `.xcresult` còn chứa thông tin simulator và máy Mac, nên chỉ giữ trên máy.

| Đường dẫn | Nội dung |
| --- | --- |
| `qa-artifacts/06/env/env.txt` | Môi trường: macOS, chip, RAM, ổ đĩa, Xcode, SDK, runtime, simulator, chữ ký (chỉ đếm) |
| `qa-artifacts/06/final/status.txt` | Thứ tự và mã thoát của từng bước trên mã cuối |
| `qa-artifacts/06/final/<lượt>/summary.txt` | Mã, băm mã nguồn, simulator, tải máy, số bài từng nhóm, bài trượt |
| `qa-artifacts/06/final/<lượt>/*.log`, `*.xcresult` | Log `xcodebuild` đầy đủ và kết quả gốc của từng nhóm |
| `qa-artifacts/06/final/promax-18.5-b/screenshots/`, `qa-artifacts/06/final/se-18.1-final/screenshots/` | Ảnh QA (mục 11) |
| `qa-artifacts/06/final/promax-18.5-b/release-ui-att/` | Ba ảnh của QA06-10 (Release) |
| `qa-artifacts/06/final/archive/` | `archive-signed.log` (lỗi ký), `archive-unsigned.log`, `DuoBrowse-RC1-unsigned.xcarchive` |
| `qa-artifacts/06/final/ip17-26.3-hitch/` | Phép đo kéo có `XCTHitchMetric` trên iOS 26.3 (mục 10) |
| `qa-artifacts/06/final/debug-build.log`, `diff-check.txt` | Build Debug và `git diff --check` trên mã cuối |
| `qa-artifacts/06/history/` | Các lượt ở mục 6.2, gồm cả lượt trượt: `summary.txt`, log, `.xcresult`, khung hình trích từ video lúc trượt. Chuỗi lần 2 (dòng 12) nằm ở `history/runs/final-attempt2-a206920f/` |
| `qa-artifacts/06/history/ios26-18.0/` | Điều tra dòng 13–18 của mục 6.2: lượt chạy riêng, đính kèm và khung hình lúc trượt, hai bài thử tạm (vuốt mép, thẻ bàn phím) không có trong repo, mã nguồn app đối chứng `WKWebView`, `retaps.py` đếm lần chạm lại trong log |

Tên các lượt trên mã cuối: `promax-18.5-b` (release, ảnh, nâng cấp), `promax-18.5-final` (hồi quy, đo dài, QA03-01 ×3), `se-18.1-final` (hồi quy, QA03-01 ×10, ảnh), `ip17-26.3` (hồi quy), `promax-18.0` (hồi quy).

Chạy lại: `scripts/qa06.sh <nhóm>… --sim <UDID> --out <thư mục mới>`. Xem README, mục 3.

## 13. Rủi ro và việc còn lại

Xếp theo mức ảnh hưởng tới việc dùng thật.

1. **Chưa thử trên iPhone thật** (QA06-09 BỊ CHẶN). Chưa kiểm chứng: cảm ứng thật, bàn phím tiếng Việt Telex/VNI (văn bản đang ghép) trong ô địa chỉ và form web, ProMotion 120 Hz, bộ nhớ khi hệ thống thật sự thiếu RAM, nhiệt, pin, mạng di động. Mọi PASS trong báo cáo là trên simulator.
2. **Chọn tệp trong form web.** Trên iPhone thật, ô `input type=file` có thể mở menu hệ thống có mục chụp ảnh. App không khai báo `NSCameraUsageDescription`, nên mục đó có thể làm app bị hệ thống dừng. Simulator không có camera nên chưa thử được. Cần thử trên iPhone trước TestFlight. Nếu lỗi xảy ra, chủ sở hữu quyết định có thêm khai báo quyền camera hay không; bản 06 không tự thêm quyền.
3. **Vuốt quay lại trên iOS 26 chưa kiểm được.** Trên simulator iOS 26.3, cú vuốt từ mép trái do XCUITest tổng hợp không kích hoạt thao tác Quay lại của `WKWebView`, kể cả ở app đối chứng chỉ có một `WKWebView` (mục 6.2, dòng 14). Không có bằng chứng là lỗi app, cũng không có bằng chứng là app đúng. Cần thử bằng tay trên iPhone chạy iOS 26: vuốt từ mép trái ở khung A và khung B, ở cả khung trên và khung dưới.
4. **iOS 17 chưa chạy lần nào.** Deployment target là 17.0, nhưng Mac không có runtime iOS 17. Runtime thấp nhất đã chạy là iOS 18.0. Build được cho 17.0 không có nghĩa là đã chạy trên iOS 17.
5. **Hồ sơ App Store còn thiếu:** URL chính sách quyền riêng tư công khai và liên kết trong app, URL hỗ trợ, trả lời App Privacy, phân loại tuổi (trình duyệt web có truy cập web không giới hạn), trả lời về mã hóa, ảnh App Store 6,9″. Ảnh trong báo cáo này là ảnh QA bản Debug với trang thử, **không dùng làm ảnh quảng bá**.
6. **Ký và Bundle ID.** Mac kiểm thử chưa có Team. Chưa biết `io.github.lahieuphong.DuoBrowse` có đăng ký được dưới Team của chủ sở hữu không (xem DISTRIBUTION mục 2).
7. **Phạm vi của kiểm tra nâng cấp.** Bản 05 thật được build từ `git archive 426755e` và cài đè bằng bản 06 trên simulator, cùng Bundle ID và thư mục dữ liệu. Nhưng dữ liệu mẫu được nạp bằng mã lưu trữ của chính bản 05 chạy trong tiến trình test, không qua thao tác giao diện. Đường cập nhật thật qua App Store hay TestFlight chưa thể thử trước khi có bản phát hành đầu.
8. **Cookie chỉ được nạp khi có trang dùng kho.** Đo được ở QA06-01. App luôn có web view ở cả hai khung nên người dùng không bị ảnh hưởng. Nhưng mọi tính năng sau này đọc cookie khi chưa có trang (ví dụ một tác vụ nền) cần biết điều này.
9. **Guideline 4.2 (chức năng tối thiểu).** DuoBrowse là trình duyệt dùng WebKit (đúng 2.5.6), có hai hồ sơ tách biệt, cặp website, tab và chế độ riêng tư. Việc người duyệt có coi đó là đủ hay không vẫn tùy App Review.
10. **Hai helper chạm lại một lần trong UI test** (`showMenu`, `tapToType`, như `beginEditingAddress` từ bản 03). Chúng giúp test không trượt khi simulator vừa khởi động bỏ lỡ lần chạm đầu. Đổi lại, nếu chính app bỏ lỡ lần chạm đầu ngay sau khi mở (menu ⋯ không mở, ô nhập không nhận bàn phím), test sẽ không bắt được. Khi thử trên iPhone, kiểm tra lần chạm đầu sau khi mở app.
11. **Thẻ hướng dẫn một lần của hệ thống trên simulator mới.** Bàn phím iOS có thể hiện thẻ “gõ bằng cách vuốt” một lần, che thanh phụ kiện và làm bài UI trượt (mục 6.2, dòng 15). Đây là trạng thái của simulator, không phải của app. Nếu gặp lại, chạm Continue một lần trên simulator đó rồi chạy lại cả nhóm, và ghi lại lần trượt.
