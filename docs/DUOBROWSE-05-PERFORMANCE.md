# DUOBROWSE-05 — RAM, CPU, độ mượt, pin và nhiệt độ

Tài liệu này ghi lại cách đo, số đo trước và sau khi tối ưu, và những gì **chưa đo được**. Mọi số liệu đều đo trên **simulator** trên Mac. Phần iPhone thật (pin, nhiệt độ, ProMotion, Energy Impact) ghi rõ **CHƯA ĐO TRÊN IPHONE THẬT**.

## 1. Tóm tắt

Giữ lại bốn thay đổi có bằng chứng:

| # | Thay đổi | Bằng chứng chính (Pro Max / SE) |
| --- | --- | --- |
| A | Khi tab chỉ đổi giá trị tiến độ tải, khung chỉ cập nhật đường tiến độ. Không vẽ lại thanh công cụ, không tra dấu trang, không tính lại cặp ghim. So sánh theo **toàn bộ trạng thái của đúng tab đang hiển thị**, không theo URL (hai tab có thể cùng URL). Đổi tab, khóa hay mở khóa khung luôn vẽ lại toàn bộ. | 200 lần chỉ đổi tiến độ: 141,7 → 1,33 ms / 123,2 → 1,29 ms. Lệnh CPU giảm 98,7% / 98,6%. Các phép đếm sắp xếp cặp, tra dấu trang, tính lại cặp ghim đều về 0. |
| D1 | Trang bắt đầu lấy ba cặp ghim đầu **một lần** mỗi khi danh sách cặp đổi, thay vì sắp xếp lại 100 cặp sau mỗi thay đổi trạng thái tab. Dấu trang chỉ tra lại khi địa chỉ đổi; cặp ghim chỉ xét lại khi tab rời hoặc quay về trang bắt đầu. | Tải thật, Dừng, lỗi, Thử lại: số lần sắp xếp 100 cặp 35 → 0 / 36 → 0. |
| D2 | Danh sách cặp đang mở: tab đổi chỉ nạp lại hàng “Lưu cặp hiện tại”, không tìm và sắp xếp lại cả danh sách. | Tìm lại 5 → 0, nạp lại cả bảng 5 → 0 (cả hai máy). |
| B | Kéo thanh chia: bước kéo cho đúng bố cục đang hiển thị thì không dàn lại hai khung. Đó là bước dưới một điểm, hoặc bước vượt giới hạn 25–75% bị kẹp. Nhãn tỉ lệ vẫn được cập nhật. | Số lượt dàn bố cục trong 1202 bước kéo: 1202 → 852 (−29,1%) / 1202 → 928 (−22,8%). Đo xen kẽ A/B, CPU mỗi vòng kéo: −5,6% (giảm nhẹ, bằng chứng yếu) / −1,8% (chưa đủ bằng chứng, vì tải máy giảm dần trong lúc đo). Các phép đo thời gian kéo khác **chưa đủ bằng chứng**, vì khoảng min–max chồng nhau. Không chậm đi. |

Kèm theo là sửa một lỗi có sẵn, do test mới phát hiện: xoay máy không cập nhật mô tả vị trí trên nút cặp ghim của trang bắt đầu (“trên/dưới” ↔ “trái/phải”).

Những gì không đổi:

- **Bộ nhớ.** App không có thay đổi nào về RAM.
  - Bộ nhớ của app trước và sau lệch dưới 1 MB.
  - Tổng WebContent (105–252 MB tùy số tab) lệch tối đa 4 MB, theo cả hai chiều.
  - Bộ nhớ đỉnh của app khi kéo lệch khoảng ±0,3 MB, theo cả hai chiều: Pro Max Debug −0,3 MB, Pro Max Release +0,2 MB, SE +0,2 / +0,3 MB.
  - Phần thay đổi chỉ giữ thêm tối đa ba cặp ghim và một kết quả bố cục, không đủ để tạo ra mức chênh này. Vì vậy mức chênh không được quy cho thay đổi.
  - Không thấy rò rỉ: ba vòng 2 → 4 → 8 → 2 tab không có xu hướng tăng.
  - Phiên và web view đã đóng đều được giải phóng (kiểm tra bằng tham chiếu yếu, có thời hạn).
- **Thời gian khởi động** bản Release không có khác biệt đủ bằng chứng; đường khởi động không bị sửa.
- **Đứng yên.** Trong 60 giây, cả hai bản đều có 0 sự kiện: không có hẹn giờ, polling, dàn lại bố cục hay ghi tệp.

Những gì **không làm**, kèm lý do ở mục 7:
- tạo `WKWebView` lười cho tab trống;
- theo dõi nhiệt độ hoặc chế độ Nguồn điện thấp;
- debounce chung;
- giới hạn số tab;
- dỡ tab nền.

## 2. Môi trường

| Mục | Giá trị |
| --- | --- |
| Mã gốc | `65d56dc6ab597d42f7ee897bdde18a2d99bb6afa` (DUOBROWSE-04) cộng đầu dò đo, chưa tối ưu |
| Máy Mac | Apple M2, RAM 8 GB, macOS 15.6 (24G5074c) |
| Xcode | 26.3 (17C529), Swift 6 language mode |
| Simulator | iPhone 16 Pro Max (iOS 18.5) và iPhone SE thế hệ 3 (iOS 18.1). Mỗi lần chỉ bật một máy. |
| iPhone thật | Không có máy kết nối: **CHƯA ĐO TRÊN IPHONE THẬT** |
| Cấu hình | Debug cho đếm sự kiện, hồi quy và vòng đời. Release cho trải nghiệm: khởi động, kéo thanh chia, đứng yên. Không so Debug trước với Release sau. |
| Công cụ | XCTest (`XCTClockMetric`, `XCTCPUMetric`, `XCTMemoryMetric`, `XCTOSSignpostMetric`, `XCTApplicationLaunchMetric`). `task_vm_info.phys_footprint` và `getrusage` trong tiến trình. `footprint` và `ps` trên Mac cho từng tiến trình app, WebContent, Networking, GPU (mẫu mỗi 2 giây). |
| Tải máy Mac | Load average 1 phút lúc đo, từ 2,8 đến 15,6. Có các tiến trình hệ thống như WiFiAgent và airportd mà bài đo không dừng. Mức tải của từng lần đo ghi ở mục 5. |

`XCTHitchMetric` chỉ có từ iOS 26, nên trên hai simulator iOS 18 chỉ số hitch là **CHƯA CHẠY**.

## 3. Cách đo

- **Đầu dò** (`DuoBrowse/App/PerfProbe.swift`) được thêm **trước** khi đo bản gốc. Bản trước và bản sau dùng cùng một bộ đầu dò.
  - Bộ đếm sự kiện chỉ có trong bản Debug, và chỉ cộng một số nguyên theo tên sự kiện cố định. Không ghi URL, tiêu đề, nội dung nhập, cookie hay định danh.
  - Signpost có tên cố định: `DividerFollow`, `LayoutPass`, `StateUpdate`, `TabSwitch`, `OpenPair`.
  - Web view được theo dõi bằng bảng tham chiếu yếu, không giữ đối tượng nào sống.
- **Số “trước”** được đo trên mã gốc cộng đầu dò và lưu ngoài repo, không dựng lại từ trí nhớ.
  - Hai bài được thêm sau khi đo bản gốc: QA05-07 (bộ nhớ thấp, xóa dữ liệu) và chuyển hướng phía trang (QA05-02).
  - Số “trước” của hai bài này lấy từ một bản dựng riêng của **mã gốc + đầu dò + cùng file test**, chạy trên cùng simulator.
- **Thao tác ngắn:**
  - chạy một lượt khởi động không tính;
  - sau đó n = 10 (n = 20 với tìm kiếm);
  - ghi trung vị và min–max.

  Các phép đo này có n < 30 nên không ghi p95. Chỉ bảng đo xen kẽ A/B (n = 30) có ghi p95.
- **Kết luận thời gian:** chỉ ghi “giảm” khi khoảng min–max sau nằm hẳn dưới khoảng min–max trước. Trường hợp còn lại ghi “chưa đủ bằng chứng”.
  - Ở các **đường mã không đổi** (mở danh sách, tìm kiếm, ghim, sửa, xóa, khởi động), chênh lệch đến từ môi trường: tải máy, trạng thái simulator. Điều này đúng kể cả khi hai khoảng không chồng nhau. Mục 5–6 ghi rõ các dòng này.
- **Đo xen kẽ A/B:** lần đo trước và lần đo sau chạy cách nhau hàng giờ, với tải máy khác nhau.
  - Thay đổi B (kéo thanh chia) chỉ tạo chênh lệch nhỏ, nên bản gốc và bản tối ưu được chạy xen kẽ, 3 lượt mỗi bên (n = 30, có p95), trên cùng simulator đã bật sẵn.
  - Cách này tách ảnh hưởng của thay đổi khỏi ảnh hưởng của thời điểm đo.
- **Bộ đếm sự kiện:** kịch bản tiêm trạng thái (tiến độ, kéo, mở cặp, danh sách cặp) cho giá trị xác định, nên n = 1 là đủ.
  - Kịch bản tải trang thật có thể lệch ±1 giữa các lần chạy, vì số thông báo tiến độ của WebKit thay đổi.
  - Ví dụ: số lần sắp xếp cặp khi tải thật trên Pro Max là 35 ở lần đo gốc, 36 ở lần chạy lại mã gốc.
- **Kéo thanh chia trong tiến trình** đi theo nhịp 1 ms mỗi bước, trả vòng lặp chính giữa các bước như cử chỉ thật.
  - Chạy liền một mạch 20 vòng giữ main thread khoảng 44 giây. Khi đó hệ thống dừng tiến trình WebContent và bộ nhớ app phình 30 → 114 MB, vì bộ nhớ tạm chưa được giải phóng. Đây là sai số do cách đo, không phải lỗi app.
  - Số “liền một mạch” vẫn được ghi, nhưng chỉ để tham khảo.
- **XCUITest:** tổng thời gian một test không được coi là độ trễ thao tác. Chỉ dùng chỉ số CPU, bộ nhớ, signpost của tiến trình app, và thời gian khởi động do XCTest đo.
- **Bộ nhớ:** tách riêng app (đo trong tiến trình và bằng `footprint`) với WebContent, Networking và GPU.
  - Mỗi giai đoạn đứng yên 5 giây; lấy mẫu cuối cùng trong cửa sổ.
  - Mỗi bài bộ nhớ chạy bằng một lệnh `xcodebuild` riêng, để bài trước không làm phình bài sau.

### Chạy lại

Bộ đo dài bị bỏ qua trong lần test thường. Nó chỉ chạy khi có biến môi trường, và mỗi lần chạy dùng một `-resultBundlePath` mới, đặt ngoài repo:

```bash
# Đếm sự kiện (chạy cùng unit test thường)
xcodebuild test -project DuoBrowse.xcodeproj -scheme DuoBrowse -parallel-testing-enabled NO \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro Max,OS=18.5' \
  -only-testing:DuoBrowseTests/PerformanceCountingTests -resultBundlePath ~/Desktop/qa05-dem-1.xcresult

# Đo thời gian, đứng yên, bộ nhớ (Debug). Mỗi nhóm một lệnh riêng.
M=DuoBrowseTests/PerformanceMeasurementTests
TEST_RUNNER_DUOBROWSE_PERF=1 xcodebuild test -project DuoBrowse.xcodeproj -scheme DuoBrowse -parallel-testing-enabled NO \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro Max,OS=18.5' \
  -only-testing:$M/testMeasureProgressOnlySequence -only-testing:$M/testMeasureDividerDragCycles \
  -only-testing:$M/testLibraryFixtureOperations -resultBundlePath ~/Desktop/qa05-thoigian-1.xcresult
#   rồi lần lượt: $M/testIdleSixtySecondsWithTwoStaticPages, $M/testMemoryWithTwoFourAndEightTabsThreeRounds,
#   $M/testMemoryOfEmptyLoadedAndClosedTabs (mỗi bài một -resultBundlePath mới)

# UI: khởi động, kéo thanh chia (CPU, bộ nhớ, signpost), tab trống, 20 vòng kéo xen đổi chỗ/phóng to/xoay/bàn phím
TEST_RUNNER_DUOBROWSE_PERF=1 xcodebuild test -project DuoBrowse.xcodeproj -scheme DuoBrowse -parallel-testing-enabled NO \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro Max,OS=18.5' \
  -only-testing:DuoBrowseUITests/QA05UITests -resultBundlePath ~/Desktop/qa05-ui-1.xcresult
```

Các bước cho bản Release:

1. Build Release: `xcodebuild build -configuration Release -destination 'generic/platform=iOS Simulator'`.
2. Chạy `QA05UITests` bằng `test-without-building` với một file `.xctestrun`, trong đó `UITargetAppPath` trỏ tới app ở `Release-iphonesimulator`.
3. Đo đứng yên: cài app Release bằng `xcrun simctl install`, mở bằng `xcrun simctl launch` (không có cờ kiểm thử), chờ 10 giây, rồi lấy mẫu 60 giây.

Bản Release không chứa trang thử hay cờ kiểm thử, nên không bật được chúng.

Mẫu theo tiến trình lấy bằng `footprint -p <pid>` và `ps -o time= -p <pid>`. Các tiến trình được lấy là app và các tiến trình WebKit con của simulator đang chạy.

## 4. Thay đổi chi tiết

### A. Cập nhật chỉ tiến độ

- `BrowserState.differsOnlyInProgress(from:)`: hai trạng thái chỉ khác nhau ở `progress`.
- `PaneView.render()` nhớ trạng thái đã vẽ của **tab đang hiển thị** và trả về điều gì đã đổi:
  - chỉ tiến độ;
  - địa chỉ;
  - trang bắt đầu.

  `display(_:)` (đổi tab) và `setLocked(_:)` xóa trạng thái đã nhớ, nên lần vẽ sau luôn là vẽ toàn bộ.
- `PaneHeaderView.renderProgress(_:)` chỉ gọi `LoadingProgressPresenter.update`. Presenter giữ nguyên: trễ 0,14 giây, hủy hẹn giờ cũ, ẩn ngay khi dừng.
- Không có hàm nào bị trì hoãn và không có debounce. Dừng, lỗi, chặn trang, tải xong, đổi `canGoBack` hay URL đều làm trạng thái khác ở trường khác `progress`, nên luôn đi đường vẽ toàn bộ ngay lập tức. `followSameDocumentChange`, `confirmedURL`, `pairLanding`, `NavigationTracker`, bản nháp, xử lý chuyển hướng và POST không đổi.

### B. Kéo thanh chia

`SplitLayoutEngine` làm tròn độ dài khung tới điểm và suy ra tỉ lệ áp dụng từ chính độ dài đó. Vì vậy hai kết quả bằng nhau nghĩa là cùng frame, cùng phần trăm và cùng giá trị VoiceOver.

- `followDrag` tính bố cục mới và so với bố cục đang hiển thị (`appliedLayout`). Nếu giống hệt và vùng chứa không chờ dàn lại, nó bỏ qua lượt dàn. Nhãn tỉ lệ vẫn được đặt, để luôn đúng ngay từ lần chạm đầu.
- Khi một chuyển động bị ngắt giữa chừng (`settleLayoutAnimation`), `appliedLayout` bị xóa. Khung đang ở vị trí trung gian thì bước kéo sau luôn dàn lại.
- Hai khung vẫn bám theo ngón tay: mỗi bước làm frame đổi vẫn được dàn ngay trong sự kiện kéo. Không dùng `CADisplayLink`, không giới hạn FPS, không chụp ảnh.
- Bố cục chỉ được lưu khi thả tay, như trước.
- Test `testSubPointAndClampedDragStepsGiveIdenticalLayouts` khóa giả định trên của engine. Test này qua trên cả mã gốc.

### D. Thư viện, cặp, tab

- `pinnedPairsCache`: tối đa ba cặp ghim đầu. Bộ đệm bị xóa khi `PairLibrary` báo đổi (mọi lần đọc, ghi, sửa, xóa đều gọi `notify()`) và khi có cảnh báo bộ nhớ. Đây là dữ liệu tính lại được, tối đa ba phần tử.
- Mô tả vị trí trong cặp ghim tính lại khi trục chia đổi (xoay máy), ngay trong lượt dàn bố cục.
- `PairListViewController` nghe thay đổi tab riêng. Hàng “Lưu cặp hiện tại” là hàng duy nhất phụ thuộc tab, nên chỉ nó được nạp lại; số hàng không phụ thuộc tab. Thay đổi cặp vẫn nạp lại cả bảng.
- Không đổi: chuỗi ghi tuần tự, `flush`, xử lý lỗi, bảo vệ tệp, kế hoạch mở cặp (giữ, chọn lại, tải, tab mới). Từ lần kiểm tra cuối tới khi áp dụng kế hoạch vẫn không có `await` nào.

### C. RAM

Không có thay đổi mã. Xem số đo ở mục 5–6 và khuyến nghị ở mục 7.

## 5. Kết quả simulator — iPhone 16 Pro Max (iOS 18.5)

Tải máy Mac (load 1 phút, lúc bắt đầu → lúc kết thúc), theo từng lần đo:

| Lần đo | Trước | Sau |
| --- | --- | --- |
| ops | 4,34 → 13,54 | 5,87 → 6,76 |
| idle | 13,54 → 10,78 | 6,76 → 4,61 |
| mem | 10,78 → 7,83 | 4,61 → 3,86 |
| memc | 7,83 → 9,65 | 3,86 → 3,96 |
| ui | 6,25 → 5,71 | 3,96 → 4,92 |
| release | 7,33 → 2,77 | 4,76 → 3,14 |

#### Bộ đếm sự kiện (Debug, giá trị xác định nên n = 1)

| Phép đo | Đơn vị | n (trước/sau) | Trước: trung vị (min–max) | Sau: trung vị (min–max) | Δ | % | Nguồn | Kết luận |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 100 lần chỉ đổi tiến độ: vẽ lại toàn khung | lần | 1/1 | 100 | 0 | -100 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| 100 lần chỉ đổi tiến độ: chỉ cập nhật đường tiến độ | lần | 1/1 | 0 | 100 | +100 | — | `PerformanceCountingTests` | đường cập nhật nhẹ mới, thay cho vẽ lại |
| 100 lần chỉ đổi tiến độ: tra dấu trang | lần | 1/1 | 100 | 0 | -100 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| 100 lần chỉ đổi tiến độ: sắp xếp 100 cặp | lần | 1/1 | 100 | 0 | -100 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| 100 lần chỉ đổi tiến độ: tính lại cặp ghim | lần | 1/1 | 100 | 0 | -100 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Tải thật, Dừng, lỗi, đổi tab, Thử lại: vẽ lại toàn khung | lần | 1/1 | 26 | 20 | -6 | -23,1% | `PerformanceCountingTests` | bớt việc thừa |
| Tải thật…: tra dấu trang | lần | 1/1 | 35 | 19 | -16 | -45,7% | `PerformanceCountingTests` | bớt việc thừa |
| Tải thật…: sắp xếp 100 cặp | lần | 1/1 | 35 | 0 | -35 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Tải thật…: tính lại cặp ghim | lần | 1/1 | 35 | 13 | -22 | -62,9% | `PerformanceCountingTests` | bớt việc thừa |
| Tải thật…: yêu cầu tải | lần | 1/1 | 5 | 5 | +0 | +0,0% | `PerformanceCountingTests` | không đổi |
| Chuyển hướng phía trang: tra dấu trang | lần | 1/1 | 10 | 4 | -6 | -60,0% | `PerformanceCountingTests` | bớt việc thừa |
| Chuyển hướng phía trang: sắp xếp 100 cặp | lần | 1/1 | 10 | 0 | -10 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Kéo 1202 bước (20 vòng 50→20→80→50%): lượt dàn bố cục | lần | 1/1 | 1202 | 852 | -350 | -29,1% | `PerformanceCountingTests` | bớt việc thừa |
| Kéo 1202 bước: dàn lại một khung | lần | 1/1 | 2404 | 1704 | -700 | -29,1% | `PerformanceCountingTests` | bớt việc thừa |
| Kéo 1202 bước: frame khung thật sự đổi | lần | 1/1 | 1704 | 1704 | +0 | +0,0% | `PerformanceCountingTests` | không đổi |
| Kéo 1202 bước: cập nhật giá trị VoiceOver | lần | 1/1 | 1202 | 852 | -350 | -29,1% | `PerformanceCountingTests` | bớt việc thừa |
| Mở lại cặp đang hiển thị 22 lần: sắp xếp cặp | lần | 1/1 | 22 | 0 | -22 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Mở lại cặp đang hiển thị 22 lần: lượt dàn bố cục | lần | 1/1 | 22 | 22 | +0 | +0,0% | `PerformanceCountingTests` | không đổi |
| Danh sách cặp mở, tab đổi 5 lần: tìm/lọc lại | lần | 1/1 | 5 | 0 | -5 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Danh sách cặp mở, tab đổi 5 lần: nạp lại cả bảng | lần | 1/1 | 5 | 0 | -5 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Danh sách cặp mở, tab đổi 5 lần: sắp xếp cặp | lần | 1/1 | 18 | 0 | -18 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Xóa dữ liệu khung A (7 tab): sắp xếp cặp | lần | 1/1 | 4 | 0 | -4 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |

#### Thời gian trong tiến trình (Debug, sau một lượt khởi động)

| Phép đo | Đơn vị | n (trước/sau) | Trước: trung vị (min–max) | Sau: trung vị (min–max) | Δ | % | Nguồn | Kết luận |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 200 lần chỉ đổi tiến độ | ms | 10/10 | 141,7 (137,1–147,4) | 1,33 (1,32–1,39) | -140,4 | -99,1% | `PerformanceMeasurementTests` | giảm (khoảng không chồng nhau) |
| Chuỗi tiến độ — thời gian đồng hồ (XCTClockMetric) | ms | 10/10 | 137,0 (133,9–143,3) | 1,30 (1,30–1,40) | -135,7 | -99,1% | `PerformanceMeasurementTests` | giảm (khoảng không chồng nhau) |
| Chuỗi tiến độ — CPU (XCTCPUMetric) | ms | 10/10 | 137,3 (134,4–141,7) | 1,60 (1,50–1,80) | -135,7 | -98,8% | `PerformanceMeasurementTests` | giảm (khoảng không chồng nhau) |
| Chuỗi tiến độ — lệnh CPU | nghìn lệnh | 10/10 | 1 440 195 (1 438 979–1 441 911) | 18 067 (18 037–18 185) | -1 422 128 | -98,7% | `PerformanceMeasurementTests` | giảm (khoảng không chồng nhau) |
| Một vòng kéo 1202 bước, nhịp 1 ms — CPU | ms | 10/10 | 1059,1 (897,4–1238,2) | 1042,5 (987,2–1108,1) | -16,57 | -1,6% | `PerformanceMeasurementTests` | chưa đủ bằng chứng (khoảng chồng nhau). Đo trước/sau cách nhau hàng giờ: kết luận theo bảng A/B bên dưới |
| Một vòng kéo 1202 bước, nhịp 1 ms — đồng hồ | ms | 10/10 | 2745,5 (2692,5–2833,3) | 2904,6 (2844,7–2946,7) | +159,1 | +5,8% | `PerformanceMeasurementTests` | tăng (khoảng không chồng nhau). Đo trước/sau cách nhau hàng giờ: kết luận theo bảng A/B bên dưới |
| Một vòng kéo 1202 bước, liền một mạch | ms | 10/10 | 367,9 (234,3–424,3) | 240,6 (208,3–294,6) | -127,3 | -34,6% | `PerformanceMeasurementTests` | chưa đủ bằng chứng (khoảng chồng nhau). Đo trước/sau cách nhau hàng giờ: kết luận theo bảng A/B bên dưới |
| Mở danh sách 100 cặp | ms | 10/10 | 26,75 (19,77–34,15) | 15,78 (14,91–22,42) | -10,98 | -41,0% | `PerformanceMeasurementTests` | đường mã không đổi |
| Mở danh sách 100 dấu trang | ms | 10/10 | 12,07 (10,46–18,70) | 9,64 (9,48–9,99) | -2,43 | -20,1% | `PerformanceMeasurementTests` | đường mã không đổi; chênh lệch do môi trường |
| Mở lịch sử 500 mục | ms | 10/10 | 10,52 (9,59–26,43) | 9,46 (9,19–9,93) | -1,058 | -10,1% | `PerformanceMeasurementTests` | đường mã không đổi |
| Tìm cặp “doc bao” | ms | 20/20 | 1,73 (1,70–2,36) | 1,71 (1,66–1,80) | -0,018 | -1,0% | `PerformanceMeasurementTests` | đường mã không đổi |
| Tìm lịch sử “thoi tiet” | ms | 20/20 | 3,38 (3,35–4,06) | 3,32 (3,27–3,42) | -0,068 | -2,0% | `PerformanceMeasurementTests` | đường mã không đổi |
| Ghim/bỏ ghim cặp (gồm ghi tệp) | ms | 10/10 | 14,83 (6,40–25,17) | 3,75 (3,37–7,58) | -11,08 | -74,7% | `PerformanceMeasurementTests` | đường mã không đổi |
| Sửa tên cặp (gồm ghi tệp) | ms | 10/10 | 3,45 (2,54–5,07) | 2,51 (2,26–5,33) | -0,932 | -27,0% | `PerformanceMeasurementTests` | đường mã không đổi |
| Mở trình sửa rồi Hủy | ms | 10/10 | 24,39 (18,55–30,28) | 10,08 (9,54–10,72) | -14,31 | -58,7% | `PerformanceMeasurementTests` | đường mã không đổi; chênh lệch do môi trường |
| Xóa cặp (gồm ghi tệp) | ms | 10/10 | 2,16 (1,62–3,46) | 1,62 (1,47–2,26) | -0,541 | -25,1% | `PerformanceMeasurementTests` | đường mã không đổi |

#### UI test, bản Debug (XCUITest; mỗi lượt đo gồm 4 vòng kéo 25→75→50%)

| Phép đo | Đơn vị | n (trước/sau) | Trước: trung vị (min–max) | Sau: trung vị (min–max) | Δ | % | Nguồn | Kết luận |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Kéo: CPU của app | s | 5/5 | 2,87 (2,77–2,90) | 2,68 (2,63–2,71) | -0,1863 | -6,5% | `QA05UITests` | giảm (khoảng không chồng nhau) |
| Kéo: lệnh CPU của app | nghìn lệnh | 5/5 | 10 708 675 (10 442 604–10 793 086) | 10 433 942 (10 274 253–10 476 829) | -274 734 | -2,6% | `QA05UITests` | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: signpost DividerFollow (trung vị mỗi lượt) | ms | 5/5 | 2,50 (2,00–91,30) | 3,00 (2,90–3,40) | +0,5 | +20,0% | `QA05UITests` | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: signpost LayoutPass (trung vị mỗi lượt) | ms | 5/5 | 0,9000 (0,8000–7,10) | 1,40 (0,9000–1,40) | +0,5 | +55,6% | `QA05UITests` | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: bộ nhớ đỉnh của app | kB | 5/5 | 50 437 (50 388–50 683) | 50 126 (49 979–50 224) | -311,2 | -0,6% | `QA05UITests` | giảm (khoảng không chồng nhau) |
| Khởi động tới khi phản hồi | s | 5/5 | 3,23 (2,91–5,01) | 1,40 (1,09–2,24) | -1,833 | -56,7% | `QA05UITests` | đường mã không đổi; chênh lệch do môi trường |

#### UI test, bản Release (XCUITest; mỗi lượt đo gồm 4 vòng kéo 25→75→50%)

| Phép đo | Đơn vị | n (trước/sau) | Trước: trung vị (min–max) | Sau: trung vị (min–max) | Δ | % | Nguồn | Kết luận |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Kéo: CPU của app | s | 5/5 | 2,76 (2,68–2,83) | 2,64 (2,55–2,75) | -0,1185 | -4,3% | `QA05UITests` với app Release | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: lệnh CPU của app | nghìn lệnh | 5/5 | 10 169 428 (10 051 363–10 224 431) | 10 119 130 (10 079 327–10 149 592) | -50 298 | -0,5% | `QA05UITests` với app Release | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: signpost DividerFollow (trung vị mỗi lượt) | ms | 5/5 | 2,10 (0,7000–3,00) | 2,10 (1,00–2,70) | +0 | +0,0% | `QA05UITests` với app Release | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: signpost LayoutPass (trung vị mỗi lượt) | ms | 5/5 | 0,9000 (0,3000–1,00) | 0,7000 (0,3000–1,10) | -0,2 | -22,2% | `QA05UITests` với app Release | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: bộ nhớ đỉnh của app | kB | 5/5 | 49 274 (49 094–49 323) | 49 487 (49 372–49 602) | +213,1 | +0,4% | `QA05UITests` với app Release | tăng (khoảng không chồng nhau) |
| Khởi động tới khi phản hồi | s | 5/5 | 1,33 (1,11–2,12) | 1,11 (0,9997–1,22) | -0,2244 | -16,9% | `QA05UITests` với app Release | đường mã không đổi |

#### Đứng yên 60 giây (QA05-01)

| Phép đo | Đơn vị | n | Trước | Sau | Δ | Nguồn |
| --- | --- | --- | --- | --- | --- | --- |
| CPU của app, đo trong tiến trình (Debug) | s | 1/1 | 0,286 | 0,211 | -0,075 | `PerformanceMeasurementTests` |
| Sự kiện trong 60 s (kvoSync, stateChange, paneRender, layoutPass, tabsChangePosted, loadRequested, fileWrite, layoutSaved) | lần | 1/1 | 0 | 0 | — | `PerformanceMeasurementTests` |
| CPU DuoBrowse ×1 (Debug, hai trang thử tĩnh; footprint 32,0 → 32,0 MB) | s | 1/1 | 0,22 | 0,17 | -0,05 | `footprint`, `ps` trên Mac |
| CPU WebContent ×2 (Debug, hai trang thử tĩnh; footprint 15,0 + 15,0 → 15,0 + 15,0 MB) | s | 1/1 | 0,03 | 0,01 | -0,02 | `footprint`, `ps` trên Mac |
| CPU GPU ×1 (Debug, hai trang thử tĩnh; footprint 14,0 → 15,0 MB) | s | 1/1 | 0,00 | 0,00 | +0,00 | `footprint`, `ps` trên Mac |
| CPU Networking ×1 (Debug, hai trang thử tĩnh; footprint 14,0 → 15,0 MB) | s | 1/1 | 0,00 | 0,00 | +0,00 | `footprint`, `ps` trên Mac |
| CPU DuoBrowse ×1 (Release, khởi chạy thường, hai trang bắt đầu; footprint 24,0 → 24,0 MB) | s | 1/1 | 0,00 | 0,00 | +0,00 | `footprint`, `ps` trên Mac |
| CPU WebContent ×2 (Release, khởi chạy thường, hai trang bắt đầu; footprint 12,0 + 12,0 → 12,0 + 12,0 MB) | s | 1/1 | 0,00 | 0,00 | +0,00 | `footprint`, `ps` trên Mac |
| CPU GPU ×1 (Release, khởi chạy thường, hai trang bắt đầu; footprint 9,7 → 9,6 MB) | s | 1/1 | 0,00 | 0,00 | +0,00 | `footprint`, `ps` trên Mac |
| CPU Networking ×1 (Release, khởi chạy thường, hai trang bắt đầu; footprint 14,0 → 15,0 MB) | s | 1/1 | 0,00 | 0,00 | +0,00 | `footprint`, `ps` trên Mac |

#### Kéo thanh chia: đo xen kẽ A/B (Debug, 3 lượt × 10 vòng mỗi bên, theo thứ tự trước, sau, trước, sau, trước, sau)

| Phép đo | Đơn vị | n (trước/sau) | Trước: trung vị (min–max), p95 | Sau: trung vị (min–max), p95 | Δ | % | Trung vị từng lượt: trước / sau | Kết luận |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Một vòng kéo 1202 bước, nhịp 1 ms — CPU | ms | 30/30 | 1175,8 (1062,1–1318,3), 1280,4 | 1109,9 (988,3–1229,9), 1208,0 | -65,9 | -5,6% | 1139,6 · 1225,3 · 1184,5 / 1092,5 · 1123,3 · 1112,7 | giảm nhẹ: mọi lượt sau thấp hơn mọi lượt trước, nhưng khoảng min–max chồng nhau (bằng chứng yếu) |
| Một vòng kéo 1202 bước, nhịp 1 ms — đồng hồ | ms | 30/30 | 3015,1 (2934,4–3130,0), 3110,1 | 2961,1 (2880,1–3055,9), 3044,4 | -54,0 | -1,8% | 2969,2 · 3041,0 · 3015,8 / 2938,3 · 2981,5 · 2950,0 | chưa đủ bằng chứng (khoảng chồng nhau) |
| Một vòng kéo 1202 bước, liền một mạch | ms | 30/30 | 252,6 (218,1–357,8), 299,4 | 243,1 (206,2–281,8), 266,5 | -9,5 | -3,8% | 253,3 · 255,3 · 251,8 / 243,1 · 241,5 · 244,0 | giảm nhẹ: mọi lượt sau thấp hơn mọi lượt trước, nhưng khoảng min–max chồng nhau (bằng chứng yếu) |

Tải máy Mac (load 1 phút) lúc bắt đầu từng lượt: trước 1: 4,01; sau 1: 5,78; trước 2: 4,18; sau 2: 3,90; trước 3: 4,60; sau 3: 4,64.

Lần đo “sau” đầu tiên trên Pro Max **bị loại**, vì không cùng điều kiện với lần đo gốc. Ở lần đó, mỗi lệnh `xcodebuild` tự bật simulator rồi tắt khi xong; còn lần đo gốc chạy trên simulator đã bật sẵn. Kết quả lần bị loại: khởi động Release 2,17 s (2,00–3,05), unit test mất 42,6 s thay vì 30 s. Số liệu của lần này vẫn được lưu cùng các kết quả khác. Các bảng ở trên lấy từ lần đo lại, trên simulator đã bật sẵn như lần đo gốc.

#### Bộ nhớ (QA05-04)

App đo trong tiến trình (`phys_footprint`) và bằng `footprint` trên Mac; WebContent là tổng của mọi tiến trình WebContent, kèm số tiến trình trong ngoặc. Hàng `mem` là trung vị qua 3 vòng (min–max). Hàng `ui` đo qua XCUITest: số cao hơn vì truy vấn accessibility của XCUITest, chỉ so trong cùng nguồn.

| Nguồn | Giai đoạn | Tab | n | App trong tiến trình, MB: trước → sau | App (footprint), MB: trước → sau | WebContent tổng, MB (số tiến trình): trước → sau | Networking, MB | GPU, MB |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| mem | initial | 2 | 3/3 | 33,9 (33,1–34,1) → 34,0 (33,3–34,2) (Δ +0,1) | 34,0 (32,0–34,0) → 34,0 (33,0–34,0) (Δ +0,0) | 32,0 (31,0–32,0) (2) → 30,0 (30,0–30,0) (2) (Δ -2,0) | 15,0 (15,0–15,0) → 15,0 (15,0–15,0) | 16,0 (14,0–16,0) → 16,0 (14,0–17,0) |
| mem | open4 | 4 | 3/3 | 34,3 (33,6–34,9) → 34,7 (33,7–34,7) (Δ +0,4) | 34,0 (33,0–34,0) → 34,0 (33,0–34,0) (Δ +0,0) | 62,0 (62,0–63,0) (4) → 62,0 (60,0–62,0) (4) (Δ +0,0) | 15,0 (15,0–15,0) → 15,0 (15,0–15,0) | 16,0 (15,0–17,0) → 17,0 (15,0–17,0) |
| mem | open8 | 8 | 3/3 | 35,1 (35,0–35,2) → 34,6 (34,5–34,9) (Δ -0,5) | 35,0 (34,0–35,0) → 34,0 (34,0–35,0) (Δ -1,0) | 123,0 (122,0–126,0) (8) → 121,0 (120,0–121,0) (8) (Δ -2,0) | 15,0 (15,0–15,0) → 15,0 (15,0–15,0) | 17,0 (16,0–17,0) → 17,0 (16,0–18,0) |
| mem | closedTo2 | 2 | 3/3 | 34,5 (34,5–34,8) → 34,4 (34,4–34,6) (Δ -0,1) | 34,0 (34,0–34,0) → 34,0 (34,0–34,0) (Δ +0,0) | 32,0 (32,0–32,0) (2) → 30,0 (30,0–32,0) (2) (Δ -2,0) | 15,0 (15,0–16,0) → 15,0 (15,0–15,0) | 17,0 (16,0–17,0) → 17,0 (16,0–17,0) |
| memc | start | 2 | 1/1 | 32,7 → 33,0 (Δ +0,3) | 32,0 → 32,0 (Δ +0,0) | 32,0 (2) → 30,0 (2) (Δ -2,0) | 16,0 → 15,0 | 14,0 → 14,0 |
| memc | empty6 | 8 | 1/1 | 34,1 → 34,5 (Δ +0,4) | 34,0 → 34,0 (Δ +0,0) | 109,0 (8) → 106,0 (8) (Δ -3,0) | 16,0 → 16,0 | 14,0 → 14,0 |
| memc | loaded6 | 8 | 1/1 | 35,2 → 35,2 (Δ +0,0) | 34,0 → 35,0 (Δ +1,0) | 128,0 (8) → 126,0 (8) (Δ -2,0) | 16,0 → 16,0 | 16,0 → 16,0 |
| memc | closed | 2 | 1/1 | 34,4 → 34,6 (Δ +0,2) | 34,0 → 34,0 (Δ +0,0) | 32,0 (2) → 30,0 (2) (Δ -2,0) | 16,0 → 16,0 | 15,0 → 15,0 |
| ui | start | - | 1/1 | — → — | 46,0 → 47,0 (Δ +1,0) | 64,0 (2) → 62,0 (2) (Δ -2,0) | 15,0 → 14,0 | 10,0 → 9,7 |
| ui | empty6 | - | 1/1 | — → — | 52,0 → 52,0 (Δ +0,0) | 252,0 (8) → 248,0 (8) (Δ -4,0) | 15,0 → 15,0 | 11,0 → 10,0 |
| release-ui | start | - | 1/1 | — → — | 46,0 → 46,0 (Δ +0,0) | 62,0 (2) → 62,0 (2) (Δ +0,0) | 15,0 → 15,0 | 10,0 → 10,0 |
| release-ui | empty6 | - | 1/1 | — → — | 51,0 → 51,0 (Δ +0,0) | 248,0 (8) → 248,0 (8) (Δ +0,0) | 15,0 → 15,0 | 11,0 → 11,0 |

## 6. Kết quả simulator — iPhone SE thế hệ 3 (iOS 18.1)

Tải máy Mac theo từng lần đo:

| Lần đo | Trước | Sau |
| --- | --- | --- |
| ops | 10,34 → 7,72 | 3,15 → 3,88 |
| idle | 7,18 → 4,15 | 3,88 → 3,59 |
| mem | 4,15 → 3,70 | 3,59 → 5,21 |
| memc | 3,70 → 3,27 | 5,21 → 4,08 |
| ui | 3,27 → 3,16 | 4,08 → 4,43 |
| release | 3,07 → 4,29 | 4,04 → 2,92 |

#### Bộ đếm sự kiện (Debug, giá trị xác định nên n = 1)

| Phép đo | Đơn vị | n (trước/sau) | Trước: trung vị (min–max) | Sau: trung vị (min–max) | Δ | % | Nguồn | Kết luận |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 100 lần chỉ đổi tiến độ: vẽ lại toàn khung | lần | 1/1 | 100 | 0 | -100 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| 100 lần chỉ đổi tiến độ: chỉ cập nhật đường tiến độ | lần | 1/1 | 0 | 100 | +100 | — | `PerformanceCountingTests` | đường cập nhật nhẹ mới, thay cho vẽ lại |
| 100 lần chỉ đổi tiến độ: tra dấu trang | lần | 1/1 | 100 | 0 | -100 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| 100 lần chỉ đổi tiến độ: sắp xếp 100 cặp | lần | 1/1 | 100 | 0 | -100 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| 100 lần chỉ đổi tiến độ: tính lại cặp ghim | lần | 1/1 | 100 | 0 | -100 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Tải thật, Dừng, lỗi, đổi tab, Thử lại: vẽ lại toàn khung | lần | 1/1 | 27 | 20 | -7 | -25,9% | `PerformanceCountingTests` | bớt việc thừa |
| Tải thật…: tra dấu trang | lần | 1/1 | 36 | 19 | -17 | -47,2% | `PerformanceCountingTests` | bớt việc thừa |
| Tải thật…: sắp xếp 100 cặp | lần | 1/1 | 36 | 0 | -36 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Tải thật…: tính lại cặp ghim | lần | 1/1 | 36 | 13 | -23 | -63,9% | `PerformanceCountingTests` | bớt việc thừa |
| Tải thật…: yêu cầu tải | lần | 1/1 | 5 | 5 | +0 | +0,0% | `PerformanceCountingTests` | không đổi |
| Chuyển hướng phía trang: tra dấu trang | lần | 1/1 | 10 | 4 | -6 | -60,0% | `PerformanceCountingTests` | bớt việc thừa |
| Chuyển hướng phía trang: sắp xếp 100 cặp | lần | 1/1 | 10 | 0 | -10 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Kéo 1202 bước (20 vòng 50→20→80→50%): lượt dàn bố cục | lần | 1/1 | 1202 | 928 | -274 | -22,8% | `PerformanceCountingTests` | bớt việc thừa |
| Kéo 1202 bước: dàn lại một khung | lần | 1/1 | 2404 | 1856 | -548 | -22,8% | `PerformanceCountingTests` | bớt việc thừa |
| Kéo 1202 bước: frame khung thật sự đổi | lần | 1/1 | 1856 | 1856 | +0 | +0,0% | `PerformanceCountingTests` | không đổi |
| Kéo 1202 bước: cập nhật giá trị VoiceOver | lần | 1/1 | 1202 | 928 | -274 | -22,8% | `PerformanceCountingTests` | bớt việc thừa |
| Mở lại cặp đang hiển thị 22 lần: sắp xếp cặp | lần | 1/1 | 22 | 0 | -22 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Mở lại cặp đang hiển thị 22 lần: lượt dàn bố cục | lần | 1/1 | 22 | 22 | +0 | +0,0% | `PerformanceCountingTests` | không đổi |
| Danh sách cặp mở, tab đổi 5 lần: tìm/lọc lại | lần | 1/1 | 5 | 0 | -5 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Danh sách cặp mở, tab đổi 5 lần: nạp lại cả bảng | lần | 1/1 | 5 | 0 | -5 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Danh sách cặp mở, tab đổi 5 lần: sắp xếp cặp | lần | 1/1 | 18 | 0 | -18 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |
| Xóa dữ liệu khung A (7 tab): sắp xếp cặp | lần | 1/1 | 4 | 0 | -4 | -100,0% | `PerformanceCountingTests` | bớt việc thừa |

#### Thời gian trong tiến trình (Debug, sau một lượt khởi động)

| Phép đo | Đơn vị | n (trước/sau) | Trước: trung vị (min–max) | Sau: trung vị (min–max) | Δ | % | Nguồn | Kết luận |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 200 lần chỉ đổi tiến độ | ms | 10/10 | 123,2 (122,0–132,0) | 1,29 (1,28–1,76) | -121,9 | -98,9% | `PerformanceMeasurementTests` | giảm (khoảng không chồng nhau) |
| Chuỗi tiến độ — thời gian đồng hồ (XCTClockMetric) | ms | 10/10 | 129,5 (122,4–131,7) | 1,30 (1,30–1,30) | -128,2 | -99,0% | `PerformanceMeasurementTests` | giảm (khoảng không chồng nhau) |
| Chuỗi tiến độ — CPU (XCTCPUMetric) | ms | 10/10 | 130,0 (122,9–132,2) | 1,50 (1,50–1,60) | -128,5 | -98,8% | `PerformanceMeasurementTests` | giảm (khoảng không chồng nhau) |
| Chuỗi tiến độ — lệnh CPU | nghìn lệnh | 10/10 | 1 295 655 (1 295 353–1 295 853) | 17 815 (17 753–17 862) | -1 277 840 | -98,6% | `PerformanceMeasurementTests` | giảm (khoảng không chồng nhau) |
| Một vòng kéo 1202 bước, nhịp 1 ms — CPU | ms | 10/10 | 701,2 (694,1–717,9) | 687,6 (664,9–740,6) | -13,58 | -1,9% | `PerformanceMeasurementTests` | chưa đủ bằng chứng (khoảng chồng nhau). Đo trước/sau cách nhau hàng giờ: kết luận theo bảng A/B bên dưới |
| Một vòng kéo 1202 bước, nhịp 1 ms — đồng hồ | ms | 10/10 | 2140,8 (2122,6–2165,8) | 2131,7 (2095,5–2194,9) | -9,079 | -0,4% | `PerformanceMeasurementTests` | chưa đủ bằng chứng (khoảng chồng nhau). Đo trước/sau cách nhau hàng giờ: kết luận theo bảng A/B bên dưới |
| Một vòng kéo 1202 bước, liền một mạch | ms | 10/10 | 237,7 (193,1–325,7) | 267,6 (183,2–367,9) | +29,86 | +12,6% | `PerformanceMeasurementTests` | chưa đủ bằng chứng (khoảng chồng nhau). Đo trước/sau cách nhau hàng giờ: kết luận theo bảng A/B bên dưới |
| Mở danh sách 100 cặp | ms | 10/10 | 16,16 (15,50–18,35) | 15,83 (15,66–18,64) | -0,324 | -2,0% | `PerformanceMeasurementTests` | đường mã không đổi |
| Mở danh sách 100 dấu trang | ms | 10/10 | 8,69 (8,53–9,00) | 9,08 (8,92–9,28) | +0,39 | +4,5% | `PerformanceMeasurementTests` | đường mã không đổi |
| Mở lịch sử 500 mục | ms | 10/10 | 9,05 (8,86–9,41) | 9,78 (9,43–13,56) | +0,731 | +8,1% | `PerformanceMeasurementTests` | đường mã không đổi; chênh lệch do môi trường |
| Tìm cặp “doc bao” | ms | 20/20 | 1,66 (1,60–1,77) | 1,64 (1,58–1,80) | -0,02 | -1,2% | `PerformanceMeasurementTests` | đường mã không đổi |
| Tìm lịch sử “thoi tiet” | ms | 20/20 | 3,22 (3,15–3,34) | 3,23 (3,17–3,37) | +0,013 | +0,4% | `PerformanceMeasurementTests` | đường mã không đổi |
| Ghim/bỏ ghim cặp (gồm ghi tệp) | ms | 10/10 | 3,94 (3,41–7,00) | 4,04 (3,53–8,51) | +0,097 | +2,5% | `PerformanceMeasurementTests` | đường mã không đổi |
| Sửa tên cặp (gồm ghi tệp) | ms | 10/10 | 2,31 (2,24–2,70) | 2,51 (2,30–3,96) | +0,195 | +8,4% | `PerformanceMeasurementTests` | đường mã không đổi |
| Mở trình sửa rồi Hủy | ms | 10/10 | 9,36 (8,87–9,49) | 9,47 (9,23–10,12) | +0,114 | +1,2% | `PerformanceMeasurementTests` | đường mã không đổi |
| Xóa cặp (gồm ghi tệp) | ms | 10/10 | 1,58 (1,45–2,05) | 1,56 (1,45–2,01) | -0,025 | -1,6% | `PerformanceMeasurementTests` | đường mã không đổi |

#### UI test, bản Debug (XCUITest; mỗi lượt đo gồm 4 vòng kéo 25→75→50%)

| Phép đo | Đơn vị | n (trước/sau) | Trước: trung vị (min–max) | Sau: trung vị (min–max) | Δ | % | Nguồn | Kết luận |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Kéo: CPU của app | s | 5/5 | 2,27 (2,15–2,36) | 2,35 (2,25–2,40) | +0,084 | +3,7% | `QA05UITests` | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: lệnh CPU của app | nghìn lệnh | 5/5 | 9 442 603 (9 225 882–9 508 267) | 9 400 198 (9 245 496–9 428 732) | -42 405 | -0,4% | `QA05UITests` | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: signpost DividerFollow (trung vị mỗi lượt) | ms | 5/5 | 2,50 (0,8000–3,10) | 1,90 (0,7000–3,70) | -0,6 | -24,0% | `QA05UITests` | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: signpost LayoutPass (trung vị mỗi lượt) | ms | 5/5 | 1,20 (0,3000–1,40) | 0,7000 (0,2000–1,40) | -0,5 | -41,7% | `QA05UITests` | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: bộ nhớ đỉnh của app | kB | 5/5 | 49 110 (49 028–49 356) | 49 274 (49 176–49 553) | +163,9 | +0,3% | `QA05UITests` | chưa đủ bằng chứng (khoảng chồng nhau) |
| Khởi động tới khi phản hồi | s | 5/5 | 2,03 (1,39–2,17) | 0,9864 (0,9093–1,13) | -1,044 | -51,4% | `QA05UITests` | đường mã không đổi; chênh lệch do môi trường |

#### UI test, bản Release (XCUITest; mỗi lượt đo gồm 4 vòng kéo 25→75→50%)

| Phép đo | Đơn vị | n (trước/sau) | Trước: trung vị (min–max) | Sau: trung vị (min–max) | Δ | % | Nguồn | Kết luận |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Kéo: CPU của app | s | 5/5 | 2,26 (2,21–2,39) | 2,29 (2,18–2,32) | +0,0289 | +1,3% | `QA05UITests` với app Release | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: lệnh CPU của app | nghìn lệnh | 5/5 | 9 122 547 (9 054 188–9 214 885) | 9 172 925 (9 129 840–9 211 041) | +50 379 | +0,6% | `QA05UITests` với app Release | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: signpost DividerFollow (trung vị mỗi lượt) | ms | 5/5 | 2,00 (0,6000–2,50) | 2,80 (2,30–3,00) | +0,8 | +40,0% | `QA05UITests` với app Release | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: signpost LayoutPass (trung vị mỗi lượt) | ms | 5/5 | 0,7000 (0,2000–1,10) | 0,9000 (0,8000–1,30) | +0,2 | +28,6% | `QA05UITests` với app Release | chưa đủ bằng chứng (khoảng chồng nhau) |
| Kéo: bộ nhớ đỉnh của app | kB | 5/5 | 48 406 (48 324–48 897) | 48 701 (48 504–49 078) | +294,9 | +0,6% | `QA05UITests` với app Release | chưa đủ bằng chứng (khoảng chồng nhau) |
| Khởi động tới khi phản hồi | s | 5/5 | 0,9730 (0,9312–1,07) | 0,9853 (0,8999–1,05) | +0,0123 | +1,3% | `QA05UITests` với app Release | đường mã không đổi |

#### Đứng yên 60 giây (QA05-01)

| Phép đo | Đơn vị | n | Trước | Sau | Δ | Nguồn |
| --- | --- | --- | --- | --- | --- | --- |
| CPU của app, đo trong tiến trình (Debug) | s | 1/1 | 0,235 | 0,215 | -0,020 | `PerformanceMeasurementTests` |
| Sự kiện trong 60 s (kvoSync, stateChange, paneRender, layoutPass, tabsChangePosted, loadRequested, fileWrite, layoutSaved) | lần | 1/1 | 0 | 0 | — | `PerformanceMeasurementTests` |
| CPU DuoBrowse ×1 (Debug, hai trang thử tĩnh; footprint 32,0 → 32,0 MB) | s | 1/1 | 0,21 | 0,19 | -0,02 | `footprint`, `ps` trên Mac |
| CPU WebContent ×2 (Debug, hai trang thử tĩnh; footprint 15,0 + 15,0 → 16,0 + 16,0 MB) | s | 1/1 | 0,01 | 0,00 | -0,01 | `footprint`, `ps` trên Mac |
| CPU GPU ×1 (Debug, hai trang thử tĩnh; footprint 13,0 → 14,0 MB) | s | 1/1 | 0,00 | 0,00 | +0,00 | `footprint`, `ps` trên Mac |
| CPU Networking ×1 (Debug, hai trang thử tĩnh; footprint 15,0 → 15,0 MB) | s | 1/1 | 0,00 | 0,01 | +0,01 | `footprint`, `ps` trên Mac |
| CPU DuoBrowse ×1 (Release, khởi chạy thường, hai trang bắt đầu; footprint 24,0 → 24,0 MB) | s | 1/1 | 0,00 | 0,00 | +0,00 | `footprint`, `ps` trên Mac |
| CPU WebContent ×2 (Release, khởi chạy thường, hai trang bắt đầu; footprint 12,0 + 12,0 → 12,0 + 12,0 MB) | s | 1/1 | 0,00 | 0,00 | +0,00 | `footprint`, `ps` trên Mac |
| CPU GPU ×1 (Release, khởi chạy thường, hai trang bắt đầu; footprint 8,9 → 9,2 MB) | s | 1/1 | 0,00 | 0,00 | +0,00 | `footprint`, `ps` trên Mac |
| CPU Networking ×1 (Release, khởi chạy thường, hai trang bắt đầu; footprint 15,0 → 15,0 MB) | s | 1/1 | 0,00 | 0,00 | +0,00 | `footprint`, `ps` trên Mac |

#### Kéo thanh chia: đo xen kẽ A/B (Debug, 3 lượt × 10 vòng mỗi bên)

| Phép đo | Đơn vị | n (trước/sau) | Trước: trung vị (min–max), p95 | Sau: trung vị (min–max), p95 | Δ | % | Trung vị từng lượt: trước / sau | Kết luận |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Một vòng kéo 1202 bước, nhịp 1 ms — CPU | ms | 30/30 | 690,0 (675,5–730,6), 710,5 | 677,9 (665,5–722,1), 713,8 | -12,2 | -1,8% | 697,5 · 691,5 · 689,0 / 674,8 · 679,0 · 686,6 | giảm nhẹ: mọi lượt sau thấp hơn mọi lượt trước, nhưng khoảng min–max chồng nhau (bằng chứng yếu) |
| Một vòng kéo 1202 bước, nhịp 1 ms — đồng hồ | ms | 30/30 | 2124,5 (2098,7–2185,3), 2150,2 | 2108,9 (2091,1–2188,0), 2164,2 | -15,6 | -0,7% | 2125,4 · 2119,2 · 2124,1 / 2106,1 · 2109,5 · 2116,0 | giảm nhẹ: mọi lượt sau thấp hơn mọi lượt trước, nhưng khoảng min–max chồng nhau (bằng chứng yếu) |
| Một vòng kéo 1202 bước, liền một mạch | ms | 30/30 | 232,0 (188,8–274,5), 267,4 | 223,0 (181,7–312,3), 292,6 | -8,9 | -3,9% | 231,5 · 230,7 · 233,3 / 221,7 · 222,5 · 263,0 | chưa đủ bằng chứng (khoảng chồng nhau) |

Tải máy Mac (load 1 phút) lúc bắt đầu từng lượt: trước 1: 14,61; sau 1: 10,79; trước 2: 8,99; sau 2: 7,52; trước 3: 6,49; sau 3: 5,02.

Trên SE, tải máy giảm dần suốt lúc đo, và mỗi lượt “sau” chạy ngay sau một lượt “trước”. Điều đó tạo thiên lệch có lợi cho bản sau. Vì vậy, dù trung vị của mọi lượt sau đều thấp hơn, kết luận về thời gian kéo trên SE là **chưa đủ bằng chứng**. Trên Pro Max, tải máy ổn định (3,9–5,8) trong lúc đo xen kẽ.

#### Bộ nhớ (QA05-04)

| Nguồn | Giai đoạn | Tab | n | App trong tiến trình, MB: trước → sau | App (footprint), MB: trước → sau | WebContent tổng, MB (số tiến trình): trước → sau | Networking, MB | GPU, MB |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| mem | initial | 2 | 3/3 | 33,8 (32,6–34,1) → 34,1 (33,0–34,3) (Δ +0,3) | 34,0 (32,0–34,0) → 34,0 (32,0–34,0) (Δ +0,0) | 32,0 (31,0–32,0) (2) → 32,0 (31,0–32,0) (2) (Δ +0,0) | 16,0 (16,0–16,0) → 16,0 (16,0–16,0) | 15,0 (14,0–15,0) → 15,0 (13,0–15,0) |
| mem | open4 | 4 | 3/3 | 34,6 (33,6–34,8) → 34,6 (33,6–34,8) (Δ +0,0) | 34,0 (33,0–34,0) → 34,0 (33,0–34,0) (Δ +0,0) | 63,0 (62,0–63,0) (4) → 62,0 (62,0–62,0) (4) (Δ -1,0) | 16,0 (15,0–16,0) → 16,0 (16,0–16,0) | 15,0 (15,0–16,0) → 15,0 (14,0–16,0) |
| mem | open8 | 8 | 3/3 | 34,9 (34,6–35,0) → 35,0 (34,9–35,1) (Δ +0,1) | 35,0 (34,0–35,0) → 35,0 (35,0–35,0) (Δ +0,0) | 126,0 (126,0–127,0) (8) → 126,0 (124,0–127,0) (8) (Δ +0,0) | 16,0 (16,0–16,0) → 16,0 (16,0–16,0) | 16,0 (15,0–16,0) → 16,0 (15,0–16,0) |
| mem | closedTo2 | 2 | 3/3 | 34,6 (34,6–34,7) → 34,9 (34,7–34,9) (Δ +0,3) | 34,0 (34,0–34,0) → 34,0 (34,0–34,0) (Δ +0,0) | 32,0 (32,0–32,0) (2) → 32,0 (32,0–32,0) (2) (Δ +0,0) | 16,0 (16,0–16,0) → 16,0 (16,0–16,0) | 16,0 (15,0–16,0) → 15,0 (15,0–15,0) |
| memc | start | 2 | 1/1 | 33,0 → 33,1 (Δ +0,1) | 33,0 → 32,0 (Δ -1,0) | 32,0 (2) → 30,0 (2) (Δ -2,0) | 15,0 → 15,0 | 14,0 → 14,0 |
| memc | empty6 | 8 | 1/1 | 34,0 → 33,7 (Δ -0,3) | 34,0 → 34,0 (Δ +0,0) | 108,0 (8) → 107,0 (8) (Δ -1,0) | 16,0 → 15,0 | 13,0 → 14,0 |
| memc | loaded6 | 8 | 1/1 | 34,5 → 34,9 (Δ +0,4) | 34,0 → 34,0 (Δ +0,0) | 127,0 (8) → 128,0 (8) (Δ +1,0) | 16,0 → 15,0 | 16,0 → 15,0 |
| memc | closed | 2 | 1/1 | 34,3 → 34,2 (Δ -0,1) | 34,0 → 34,0 (Δ +0,0) | 32,0 (2) → 32,0 (2) (Δ +0,0) | 16,0 → 15,0 | 14,0 → 14,0 |
| ui | start | - | 1/1 | — → — | 46,0 → 46,0 (Δ +0,0) | 60,0 (2) → 60,0 (2) (Δ +0,0) | 15,0 → 15,0 | 10,0 → 9,4 |
| ui | empty6 | - | 1/1 | — → — | 51,0 → 51,0 (Δ +0,0) | 240,0 (8) → 239,0 (8) (Δ -1,0) | 15,0 → 15,0 | 11,0 → 10,0 |
| release-ui | start | - | 1/1 | — → — | 45,0 → 45,0 (Δ +0,0) | 60,0 (2) → 60,0 (2) (Δ +0,0) | 15,0 → 15,0 | 10,0 → 10,0 |
| release-ui | empty6 | - | 1/1 | — → — | 50,0 → 50,0 (Δ +0,0) | 239,0 (8) → 238,0 (8) (Δ -1,0) | 15,0 → 15,0 | 10,0 → 10,0 |

## 7. Những gì không làm và khuyến nghị

- **Tạo `WKWebView` lười cho tab trống (khuyến nghị cho bản sau, chưa làm).**
  - Mỗi tab mới tạo web view ngay, nên có một tiến trình WebContent riêng kể cả khi chỉ hiện trang bắt đầu.
  - Đo trên simulator: 6 tab trống thêm khoảng 13 MB WebContent mỗi tab (Debug, `memc`). Bản Release ở trạng thái đứng yên có khoảng 12 MB mỗi tiến trình. Bộ nhớ của app hầu như không đổi.
  - Chưa làm vì thay đổi này chạm vào vòng đời phiên: KVO, hộp thoại, kho riêng tư, dùng lại tab sạch khi mở cặp, và hơn 40 chỗ trong test dùng `session.webView`. Bản 05 không có đủ thời gian kiểm chứng an toàn cho chừng đó.
- **Không đóng, dỡ hay tải lại tab** để giảm số đo; không giới hạn số tab; không xóa bộ nhớ đệm hay cookie.
  - Khi có cảnh báo bộ nhớ, app chỉ giải phóng phần dựng lại được: tài nguyên phụ của tab và bộ đệm cặp ghim.
  - Tab có tiến trình WebContent bị hệ thống dừng hiện **Thử lại** ngay trong tab đó và không tự tải lại.
- **Không thêm theo dõi nhiệt độ hay Nguồn điện thấp.** Khi đứng yên, app không làm gì: 0 sự kiện và CPU 0,00 giây trong 62 giây ở bản Release. Không còn việc định kỳ nào để giảm thêm.
- **Không debounce chung.** Dừng, lỗi và tải xong phải hiện ngay; chỉ đường tiến độ được tách riêng.
- **Không tối ưu phần tóm tắt tab** (`PaneTabs.summary`): chi phí nhỏ, và số lần đã gắn với thay đổi trạng thái thật.
- **Thời gian kéo thanh chia:** phần lớn chi phí nằm ở việc WebKit đổi kích thước hai trang ở mỗi frame. Việc đó phải giữ để trang bám theo ngón tay.
  - Bước bỏ lượt dàn thừa giảm 23–29% số lượt dàn.
  - Đo xen kẽ trên Pro Max, CPU giảm 5,6%, nhưng bằng chứng còn yếu. Trên SE thì chưa đủ bằng chứng.

## 8. iPhone thật — CHƯA ĐO TRÊN IPHONE THẬT

Không có iPhone nào được kết nối khi làm bản 05. Mọi ô dưới đây là **CHƯA ĐO TRÊN IPHONE THẬT**. Số đo trên Mac **không** được dùng thay cho số đo trên iPhone.

| Phép đo | Cách đo khi có máy | Kết quả |
| --- | --- | --- |
| Energy Impact khi đứng yên 60 giây, hai trang tĩnh | Xcode › Debug navigator › Energy Impact, bản Release | CHƯA ĐO TRÊN IPHONE THẬT |
| Power Profiler: kéo thanh chia 20 vòng, tải 2 trang, đứng yên | Instruments › Power Profiler, bản Release | CHƯA ĐO TRÊN IPHONE THẬT |
| Trạng thái nhiệt (`ProcessInfo.thermalState`: nominal/fair/serious/critical) trước và sau 10 phút dùng | Ghi mức, **không quy đổi ra °C** | CHƯA ĐO TRÊN IPHONE THẬT |
| Hitch khi kéo thanh chia ở 120 Hz (ProMotion) | Instruments › Animation Hitches, hoặc `XCTHitchMetric` trên iOS 26 | CHƯA ĐO TRÊN IPHONE THẬT |
| Bộ nhớ app, WebContent, Networking, GPU với 2/4/8 tab | Instruments › Allocations và VM Tracker, hoặc Xcode Memory Report | CHƯA ĐO TRÊN IPHONE THẬT |
| Cảnh báo bộ nhớ thật (nhiều tab nặng) | Mở nhiều trang nặng tới khi hệ thống cảnh báo; kiểm tra không tab nào bị đóng và tab bị dừng hiện Thử lại | CHƯA ĐO TRÊN IPHONE THẬT |
| Pin sau 30 phút dùng hai khung | Cài đặt › Pin, bản Release | CHƯA ĐO TRÊN IPHONE THẬT |

## 9. Kiểm tra cuối (sau lần sửa cuối cùng)

Mỗi lần chạy dùng một `-resultBundlePath` mới, đặt ngoài repo.

| Lệnh | Máy | Kết quả |
| --- | --- | --- |
| `git diff --check` | — | Sạch |
| `xcodebuild build -configuration Debug` | iPhone 16 Pro Max | BUILD SUCCEEDED, không có cảnh báo biên dịch |
| `xcodebuild test -parallel-testing-enabled NO` | iPhone 16 Pro Max (iOS 18.5) | **TEST SUCCEEDED**: 180 unit test (6 bỏ qua) và 33 UI test (4 bỏ qua), 0 lỗi. Cả 10 bài bỏ qua thuộc bộ đo dài, chỉ chạy khi có `TEST_RUNNER_DUOBROWSE_PERF=1`, và đều đã chạy và qua trong các lần đo ở mục 5–6. |
| `xcodebuild test -parallel-testing-enabled NO`, lần 1 | iPhone SE thế hệ 3 (iOS 18.1) | **TEST FAILED**: 1 lỗi trên 203 bài chạy. Lỗi ở `QA03UITests.testQA03_01_TabsKeepPagesDraftsReadingPositionAndLayout`, dòng 44: sau ba lần vuốt chậm, không còn mốc “Mục N” nào trong nửa trên khung A. Đây là bước kiểm tra vị trí cuộn, chạy trước mọi bước đổi tab hay tải trang. Chạy lại riêng bài này, xen kẽ: qua 3/3 trên mã gốc và qua 3/3 trên bản 05. |
| `xcodebuild test -parallel-testing-enabled NO`, lần 2 | iPhone SE thế hệ 3 (iOS 18.1) | **TEST SUCCEEDED**: 180 unit test và 33 UI test, 0 lỗi |
| `xcodebuild build -configuration Release -destination 'generic/platform=iOS Simulator'` | — | BUILD SUCCEEDED, không có cảnh báo biên dịch. File chạy không chứa `duobrowse-test`, `-DuoBrowseUITesting` hay hàm kiểm thử nào. |

## 10. Ma trận QA05

PASS chỉ áp dụng cho phần đã chạy trên simulator. Mọi phần cần iPhone thật là CHƯA CHẠY.

| Mục | Nội dung | iPhone 16 Pro Max (simulator) | iPhone SE (simulator) | iPhone thật | Bằng chứng |
| --- | --- | --- | --- | --- | --- |
| QA05-01 | Đứng yên 60 giây, hai trang tĩnh | PASS | PASS | CHƯA CHẠY | 0 sự kiện (KVO, vẽ, dàn bố cục, ghi tệp, lưu bố cục) ở cả hai bản. CPU app Release 0,00 s trong khoảng 62 s. WebContent, Networking, GPU cũng 0,00 s. |
| QA05-02 | Chỉ đổi tiến độ: không sắp xếp, không tra cứu. Tải thật, Dừng, đổi tab cùng địa chỉ, lỗi, chuyển hướng, Thử lại | PASS | PASS | CHƯA CHẠY | `testProgressOnlyUpdatesMoveOnlyTheProgressBar`, `testSwitchingBetweenTabsWithTheSameAddressRendersTheNewTab`, `testRealLoadsStopErrorsAndRetry…`, `testClientRedirectUpdatesTheAddress…`. Thêm UI test QA05 (tiến độ, Dừng, lỗi một bên) của bản 01. |
| QA05-03 | Kéo 25→75→50% 20 vòng, xen đổi chỗ, phóng to, xoay, bàn phím | PASS (chức năng, đếm) | PASS (chức năng, đếm) | CHƯA CHẠY (ProMotion, hitch) | `testTwentyDragCyclesWithSwapMaximizeRotateAndKeyboardKeepPages`: mã tài liệu, bản nháp, vị trí đọc không đổi. Đếm 1202 bước: không tải lại, chỉ lưu bố cục khi thả. Thời gian: xem bảng A/B. |
| QA05-04 | RAM với 2/4/8 tab, 3 vòng, đóng về 2. Vòng đời 20 lần có tab đang tải và tab có hộp thoại | PASS | PASS | CHƯA CHẠY | Không có xu hướng tăng qua 3 vòng. Số phiên và web view còn sống khớp số tab (đếm bằng tham chiếu yếu). `testTwentyOpenSwitchCloseCyclesReleaseSessionsAndWebViews` qua. |
| QA05-05 | Mở cặp đang hiển thị 20 lần, kèm chạm đúp | PASS | PASS | CHƯA CHẠY | 22 lần mở: 0 tab mới, 0 lần tải, 0 lần sắp xếp cặp (bản gốc: 22). |
| QA05-06 | Thư viện 500 lịch sử, 100 dấu trang, 100 cặp (10 cặp ghim) | PASS | PASS | CHƯA CHẠY | Chỉ trang bắt đầu đầu tiên đang thấy hiện ba cặp ghim đầu. Bỏ ghim thì cập nhật. Mô tả vị trí đổi theo khi xoay. Mở danh sách, tìm, ghim, sửa, hủy, xóa: 0 web view. App không tải favicon. |
| QA05-07 | Riêng tư và bộ nhớ thấp | PASS | PASS | CHƯA CHẠY (áp lực bộ nhớ thật) | Cảnh báo bộ nhớ: không đóng hay tải tab nào. WebContent bị dừng: hiện Thử lại đúng khung, không tự tải lại. Xóa dữ liệu A: 7 tab (cả riêng tư) đóng và được giải phóng, B không bị tải lại. Bộ đếm không ghi URL hay nội dung. |
| QA05-08 | Hồi quy 01–04, cộng giao diện tối, chữ lớn, Giảm chuyển động, màn nhỏ | PASS | PASS (lần 2). Lần 1 có 1 lỗi chập chờn ở QA03-01, xem mục 9. | CHƯA CHẠY | `xcodebuild test -parallel-testing-enabled NO` đầy đủ trên từng simulator (SE là màn nhỏ). |
| Pin, nhiệt độ, Energy Impact | Xem mục 8 | — | — | CHƯA ĐO TRÊN IPHONE THẬT | Không có số đo; không dùng số trên Mac thay thế. |
