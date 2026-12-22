# DuoBrowse

DuoBrowse là app iPhone có hai khung duyệt web thật dùng `WKWebView`. Khung **A** ở trên, khung **B** ở dưới (ở chế độ ngang thì A bên trái, B bên phải). Mỗi khung có hồ sơ đăng nhập, cookie, các tab, dấu trang và lịch sử riêng, cùng nhóm tab riêng tư chỉ nằm trong bộ nhớ. Hai khung tải trang cùng lúc được và không làm ảnh hưởng nhau. Bạn có thể lưu **cặp website** yêu thích (một trang cho A, một trang cho B, cùng thứ tự và tỉ lệ) rồi mở lại cả hai bằng một lần chạm.

- Ngôn ngữ và công nghệ: Swift (Swift 6 language mode), iOS 17.0 trở lên. App dùng SwiftUI làm vỏ, phần bố cục, bàn phím và WebKit viết bằng UIKit.
- Chỉ dùng API công khai. Không có thư viện bên thứ ba, backend, iframe hay proxy.
- Thiết bị mục tiêu: iPhone 16 Pro Max. App chỉ chạy trên iPhone.

## 1. Cần gì và mở file nào

- Máy Mac có **Xcode 16 trở lên**. Project đã được kiểm tra với Xcode 26.3 trên simulator iPhone 16 Pro Max (iOS 18.5) và iPhone SE thế hệ 3 (iOS 18.1) để thử màn hình nhỏ.
- File cần mở: **`DuoBrowse.xcodeproj`** (nhấp đúp, hoặc chạy `open DuoBrowse.xcodeproj`).
- Scheme dùng chung: **`DuoBrowse`**. Scheme này build app và chạy cả unit test lẫn UI test.

Không cần Homebrew, XcodeGen, CocoaPods hay quyền sudo.

## 2. Chạy trên Simulator

1. Mở `DuoBrowse.xcodeproj` trong Xcode.
2. Trên thanh công cụ, chọn scheme **DuoBrowse** và đích **iPhone 16 Pro Max**. Nếu chưa có simulator này: *Window › Devices and Simulators › Simulators › +*.
3. Bấm **Run** (⌘R). App mở thẳng vào hai khung chia 50/50, mỗi khung có một trang bắt đầu.
4. Để thử chế độ ngang, xoay simulator bằng ⌘← hoặc ⌘→.

## 3. Build và test bằng dòng lệnh

```bash
# Xem target và scheme
xcodebuild -list -project DuoBrowse.xcodeproj

# Tìm simulator đã cài (chỉ chạy một máy mỗi lần)
xcrun simctl list devices available | grep "iPhone 16 Pro Max"

# Build cho simulator
xcodebuild build -project DuoBrowse.xcodeproj -scheme DuoBrowse \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro Max'

# Chạy toàn bộ test: unit test, test WebKit và UI test (UI test không cần Internet)
xcodebuild test -project DuoBrowse.xcodeproj -scheme DuoBrowse \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro Max' \
  -parallel-testing-enabled NO

# Chỉ chạy unit test
xcodebuild test -project DuoBrowse.xcodeproj -scheme DuoBrowse \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro Max' \
  -parallel-testing-enabled NO -only-testing:DuoBrowseTests

# Nếu máy chưa có runtime simulator phù hợp, vẫn có thể kiểm tra việc biên dịch
xcodebuild build -project DuoBrowse.xcodeproj -scheme DuoBrowse \
  -destination 'generic/platform=iOS Simulator'

# Bộ đo hiệu năng dài (DUOBROWSE-05): bị bỏ qua trong lần test thường, chỉ chạy khi có biến môi trường.
# Mỗi lần chạy dùng một đường dẫn kết quả mới, đặt ngoài thư mục project.
TEST_RUNNER_DUOBROWSE_PERF=1 xcodebuild test -project DuoBrowse.xcodeproj -scheme DuoBrowse \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro Max' -parallel-testing-enabled NO \
  -only-testing:DuoBrowseTests/PerformanceMeasurementTests \
  -resultBundlePath ~/Desktop/duobrowse-perf-$(date +%Y%m%d-%H%M%S).xcresult
```

Cách đo, số liệu trước/sau và những gì chưa đo được trên iPhone thật nằm trong [docs/DUOBROWSE-05-PERFORMANCE.md](docs/DUOBROWSE-05-PERFORMANCE.md).

Kiểm thử bản ứng viên phát hành (DUOBROWSE-06). `scripts/qa06.sh` chạy từng nhóm trên một simulator, ghi `.xcresult`, log và `summary.txt` vào thư mục kết quả mới ngoài repo, chạy tiếp các nhóm còn lại khi một nhóm trượt và trả mã lỗi tổng hợp. Script không cài lên iPhone thật, không ký và không tải lên Apple.

```bash
SIM_ID=<UDID lấy từ xcrun simctl list devices available>

# Toàn bộ test thường, rồi QA03-01 chạy riêng 10 lượt liên tiếp
scripts/qa06.sh regression qa03-loop --sim "$SIM_ID" --out ~/Desktop/qa06-$(date +%Y%m%d-%H%M%S)

# Build Release (simulator và iphoneos không ký), kiểm tra gói, chạy app Release với hai trang HTTPS thật (cần mạng)
# trên một simulator tạm mới cài, cùng loại với SIM_ID, tự xóa khi xong
scripts/qa06.sh release --sim "$SIM_ID" --out ~/Desktop/qa06-release-$(date +%Y%m%d-%H%M%S)

# Cài mới và nâng cấp từ bản 05 (426755e) trên hai simulator tạm, tự xóa khi xong
scripts/qa06.sh upgrade --sim "$SIM_ID" --out ~/Desktop/qa06-upgrade-$(date +%Y%m%d-%H%M%S)

# Các nhóm khác: perf (bộ đo dài của bản 05), screenshots (ảnh QA), all; xem scripts/qa06.sh --help

# Băm nội dung mã nguồn, giống dòng “Băm mã nguồn” trong summary.txt: cùng giá trị nghĩa là cùng mã đã kiểm thử
scripts/qa06.sh --digest
```

Build Release cho iPhone mà không ký (chỉ để kiểm tra biên dịch và nội dung gói, không cài được):

```bash
xcodebuild build -project DuoBrowse.xcodeproj -scheme DuoBrowse -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
```

Kết quả RC1 nằm trong [docs/DUOBROWSE-06-RELEASE.md](docs/DUOBROWSE-06-RELEASE.md). Cách cài lên iPhone, archive và hồ sơ TestFlight/App Store nằm trong [docs/DUOBROWSE-06-DISTRIBUTION.md](docs/DUOBROWSE-06-DISTRIBUTION.md).

Nếu nhiều simulator cùng tên chạy các phiên bản iOS khác nhau, thêm phiên bản vào đích, ví dụ `,OS=18.5`, hoặc dùng `id=<UDID>`.

## 4. Chạy trên iPhone 16 Pro Max thật

Bạn tự làm các bước dưới đây trên máy Mac và iPhone của mình. Không cần gửi tài khoản, mật khẩu hay chứng chỉ cho bất kỳ ai.

1. **Ghép đôi iPhone với Mac**
   - Cắm iPhone vào Mac bằng cáp USB‑C rồi mở khóa iPhone.
   - Khi iPhone hỏi *Tin cậy máy tính này?*, chọn **Tin cậy** và nhập mật mã iPhone.
   - Trong Xcode, mở *Window › Devices and Simulators › Devices*; iPhone sẽ hiện trong danh sách. Lần đầu, Xcode cần vài phút để chuẩn bị thiết bị. Sau đó bạn có thể bật *Connect via network* để chạy qua Wi‑Fi.
2. **Bật Developer Mode** (iPhone sẽ yêu cầu khi Xcode cài app lần đầu)
   - Trên iPhone, vào *Cài đặt › Quyền riêng tư & Bảo mật › Chế độ nhà phát triển* và bật.
   - iPhone sẽ khởi động lại. Sau khi mở khóa, chọn **Bật** để xác nhận.
   - Nếu chưa thấy mục này, hãy cắm iPhone vào Mac và bấm Run một lần trong Xcode, rồi quay lại tìm.
3. **Chọn Apple Account và Personal Team**
   - Trong Xcode, vào *Xcode › Settings… › Accounts* và bấm **+ › Apple Account**. Đăng nhập bằng Apple Account của bạn ngay trên Mac của bạn. Tài khoản miễn phí cũng được: Xcode sẽ tạo một *Personal Team*.
4. **Cấu hình ký app**
   - Ở thanh bên trái, chọn project **DuoBrowse**, sau đó chọn target **DuoBrowse** và mở tab **Signing & Capabilities**.
   - Tích **Automatically manage signing**.
   - Mục **Team**: chọn *Tên bạn (Personal Team)*.
   - Mục **Bundle Identifier**: giữ `io.github.lahieuphong.DuoBrowse`. Chỉ khi Xcode báo ID này đã được tài khoản khác đăng ký, mới đổi nó **trong bản làm việc trên máy** (ví dụ thêm `.personal`) và không commit thay đổi đó. App có Bundle ID khác là một app khác với dữ liệu riêng.
   - Nếu muốn chạy test trên iPhone, chọn cùng Team cho `DuoBrowseTests` và `DuoBrowseUITests`; nếu đã đổi Bundle ID của app thì đổi Bundle ID của hai target test theo cùng tiền tố.
5. **Chọn iPhone và bấm Run**
   - Trên thanh công cụ Xcode, chọn iPhone của bạn làm đích rồi bấm **Run** (⌘R).
   - Nếu iPhone báo *Nhà phát triển không được tin cậy*: vào *Cài đặt › Cài đặt chung › Quản lý VPN & Thiết bị*, chọn mục *Apple Development* có tên tài khoản của bạn, chọn **Tin cậy**, rồi mở lại app.

Lưu ý khi dùng Personal Team miễn phí: app chỉ dùng được 7 ngày, sau đó cần cắm máy và bấm Run lại. Mỗi lúc chỉ cài được một số ít app tự ký.

Cài lại bằng Run với cùng Bundle ID giữ nguyên dữ liệu (đăng nhập, dấu trang, cặp, tỉ lệ). **Xóa app khỏi iPhone sẽ xóa toàn bộ dữ liệu**, nên đừng xóa app để xử lý lỗi ký. Chạy bản Release, archive và các bước trước khi gửi TestFlight: xem [docs/DUOBROWSE-06-DISTRIBUTION.md](docs/DUOBROWSE-06-DISTRIBUTION.md).

## 5. Cách dùng

- **Thanh công cụ của mỗi khung** (một hàng, giống nhau ở A và B): nhãn A/B, Quay lại, ô địa chỉ, Tải lại/Dừng, nút **Các tab** (biểu tượng ghi số tab của nhóm đang xem), nút **Thêm** (⋯). Mọi nút có vùng chạm 44 × 44 pt. Khi khung hẹp dưới 320 pt, Quay lại chuyển vào menu Thêm; dưới 290 pt, nút Các tab cũng chuyển vào đó thành **Các tab (n)**. Không có dải tab ngang cố định.
- **Tab**:
  - Mỗi khung bắt đầu với một tab thường ở trang bắt đầu (tab trống không gửi yêu cầu mạng). Bấm nút Các tab để mở **Các tab · Khung A** (hoặc B): nhóm **Thường** và **Riêng tư**, dấu chọn ở tab đang xem, tiêu đề ngắn và tên miền thật, nút đóng từng tab, **+** để mở tab mới, **Đóng tất cả** (có hỏi lại, chỉ đóng nhóm đang xem của khung đó). Không có ảnh thu nhỏ.
  - Chọn một tab là quay về đúng trang đó: không tải lại, giữ vị trí đọc, chữ đang gõ trong trang, bản nháp ô địa chỉ và Quay lại/Tiến của riêng tab đó. Đổi nhóm thì về tab chọn gần nhất của nhóm.
  - Đóng tab nền không đổi tab đang xem. Đóng tab đang xem thì chọn tab kế bên (nếu không có thì tab trước). Đóng tab thường cuối cùng thì còn một tab trống mới. Đóng tab riêng tư cuối cùng thì phiên riêng tư kết thúc và khung về tab thường đã xem trước đó.
  - Tab ở nền vẫn tải tiếp nhưng không bao giờ chiếm giao diện, đổi khung đang dùng, hiện hộp thoại hay mở app khác; hộp thoại JavaScript của tab nền nhận ngay kết quả mặc định (OK/Hủy). Tiến trình web của một tab bị hệ thống dừng thì chính tab đó báo **Thử lại** (không gửi lại POST).
  - Tab được giữ khi app xuống nền, nhưng không được lưu: thoát hẳn app rồi mở lại thì mỗi khung lại bắt đầu với một tab trống.
- **Dấu trang** (chỉ ở tab thường): menu Thêm có **Thêm dấu trang** (hoặc **Sửa dấu trang** khi trang đã lưu) và **Dấu trang**. Trước khi lưu, bạn xem và sửa được tên lẫn địa chỉ. Chỉ lưu địa chỉ HTTPS; địa chỉ gõ sai báo lỗi chứ không bao giờ thành tìm kiếm. Trang đã lưu có ngôi sao vàng ở bên phải ô địa chỉ. Danh sách tìm được theo tên hoặc tên miền; chạm để mở ở tab hiện tại, nhấn giữ để **Mở trong tab mới**, **Sửa** hoặc **Xóa** (vuốt sang trái rồi bấm Xóa cũng được). Dấu trang theo hồ sơ: A và B lưu được cùng một trang với tên khác nhau; trong một hồ sơ, lưu lại cùng địa chỉ thì sửa mục cũ.
- **Lịch sử** (chỉ ở tab thường): mặc định **tắt** cho cả hai khung. Màn hình **Lịch sử · Khung A** giải thích sẽ lưu gì và có nút **Bật lưu lịch sử cho khung A** (B bật riêng); bật xong có thể tắt lại. Không ghi bù những trang đã mở trước khi bật. Chỉ ghi trang HTTPS tải xong ở khung chính của tab thường; tải lại liên tiếp cùng trang gộp làm một; tối đa 500 mục, mới nhất trước, chia nhóm Hôm nay/Hôm qua/ngày cụ thể; tìm theo tên hoặc tên miền. **Tắt** và **Xóa lịch sử…** là hai thao tác riêng; xóa (có hỏi lại) không đăng xuất website, không xóa dấu trang và không đổi Quay lại/Tiến.
- **Tab riêng tư**: mở từ nhóm Riêng tư trong danh sách tab. Khi đang xem tab riêng tư, thanh công cụ đổi sang nền tím nhạt và luôn có biểu tượng mắt gạch chéo (VoiceOver đọc “Tab riêng tư, khung A”), kể cả khi phóng to. Các tab riêng tư của một khung dùng chung một kho dữ liệu tạm trong bộ nhớ, tách khỏi hồ sơ thường và khỏi khung kia. Chuyển sang nhóm Thường vẫn giữ nhóm riêng tư trong RAM cho tới khi bạn đóng tab riêng tư cuối cùng. Tab riêng tư không có dấu trang hay lịch sử. **Chia sẻ** và **Mở liên kết bên ngoài** từ tab riêng tư luôn hỏi lại vì liên kết sẽ rời chế độ riêng tư. Đây không phải chế độ ẩn danh: website, nhà mạng hay quản trị mạng vẫn có thể thấy bạn truy cập gì.
- **Cặp website** (menu Thêm của khung A hoặc B, hoặc lối vào trên trang bắt đầu):
  - Một cặp gồm tên, địa chỉ HTTPS cho **Hồ sơ A**, địa chỉ HTTPS cho **Hồ sơ B**, hồ sơ nào ở vị trí đầu (trên khi cầm dọc, trái khi xoay ngang) và tỉ lệ 25–75%. Địa chỉ gắn với hồ sơ A/B chứ không gắn với vị trí trên màn hình; A và B được dùng cùng một địa chỉ. Cặp không chứa cookie, đăng nhập, nội dung trang, dữ liệu biểu mẫu, vị trí cuộn hay ảnh xem trước.
  - **Lưu cặp hiện tại**: lấy đúng địa chỉ cuối (sau chuyển hướng) của trang đã tải thành công ở tab thường đang xem của mỗi khung, cùng thứ tự và tỉ lệ đang dùng, tại đúng thời điểm bấm. Không lấy chữ đang gõ trong ô địa chỉ, trang bắt đầu, trang đang tải, trang lỗi, kết quả gửi biểu mẫu hay địa chỉ không lưu được. Nếu một khung chưa đủ điều kiện, lệnh bị làm mờ và nói rõ khung nào (ví dụ “Khung B đang tải trang.”); bạn vẫn **Tạo cặp** bằng tay được. Đang kéo thanh chia thì lượt kéo bị hủy để lấy tỉ lệ đã chốt.
  - **Trình sửa cặp**: ô tên (để trống thì dùng hai tên miền), ô địa chỉ **Hồ sơ A** và **Hồ sơ B** hiện đầy đủ URL, mỗi ô có **Chọn từ dấu trang** của đúng hồ sơ đó; hình xem trước thứ tự; **Đổi chỗ** (địa chỉ vẫn gắn A/B, mỗi hồ sơ mang theo phần diện tích của mình); thanh tỉ lệ 25–75% (VoiceOver đổi 5% mỗi lần và đọc “B ở trên 65%, A ở dưới 35%”); **Chia đều 50/50**; **Hủy** và **Lưu**. Sửa trong trình sửa không đổi tab hay bố cục của màn hình chính; Hủy giữ nguyên mọi thứ. Trước khi lưu, app kiểm tra lại địa chỉ, hồ sơ và chế độ: nếu một khung đã chuyển sang tab riêng tư, app báo và không lưu.
  - **Trùng**: hai cặp trùng khi cùng địa chỉ (đã chuẩn hóa) theo A/B, cùng thứ tự và cùng phần trăm làm tròn. Khi trùng, app hỏi **Mở cặp đã có** hoặc **Cập nhật cặp đã có** thay vì tạo bản sao. Cùng địa chỉ nhưng khác thứ tự, khác tỉ lệ, khác query hay fragment là cặp khác. Tỉ lệ được lưu đúng giá trị đã chọn; chỉ làm tròn khi hiển thị và so trùng.
  - **Danh sách**: mỗi hàng có tên, hai tên miền thật kèm nhãn A/B, thứ tự và tỉ lệ, cùng hình xem trước nhỏ bằng hai khối màu hệ thống. Cặp ghim nằm trước, sau đó là cặp sửa gần nhất; mở cặp không đổi thứ tự. Tìm theo tên (có hoặc không dấu) và tên miền. Nút ⋯ của mỗi hàng có **Sửa**, **Ghim**/**Bỏ ghim** và **Xóa…** (có hỏi lại); vuốt sang trái hoặc nhấn giữ cũng có các thao tác này. Xóa cặp chỉ xóa cặp đã lưu, không đóng tab nào.
  - **Mở cặp** (chạm vào hàng, hoặc cặp ghim trên trang bắt đầu): app lập kế hoạch cho cả hai khung, kiểm tra lại ngay trước khi áp dụng rồi đổi cả hai khung cùng lúc; nếu một bên không hợp lệ thì không bên nào thay đổi. Ở mỗi khung: tab đang xem đã hiển thị đúng địa chỉ thì giữ nguyên (không tải lại); tab trống sạch (không bản nháp, không đang tải, không lỗi, không có Quay lại) thì dùng lại; tab mà chính cặp này đã mở trước đó và vẫn ở đúng trang thì chọn lại; còn lại thì mở **tab thường mới**, tab cũ cùng chữ đang gõ, vị trí đọc và Quay lại/Tiến của nó được giữ nguyên. Bố cục của cặp được áp dụng đúng một lần (thoát phóng to, giữ hướng máy). Mở lại một cặp đang hiển thị chỉ khôi phục thứ tự và tỉ lệ. Chạm lặp hay chạm đúp được gộp làm một. Lỗi mạng ở một bên chỉ hiện **Thử lại** ở bên đó.
  - App không bao giờ tự mở cặp khi khởi động. Lưu, sửa, tìm, ghim, xóa hay xem cặp không tạo mục lịch sử.
- **Khung đang dùng**: khung vừa được chạm, cuộn hoặc dùng thanh công cụ có nhãn chữ đậm trên nền xanh; khung kia có nhãn viền. Trang của khung kia không bị làm mờ, và lần chạm đầu tiên vào khung đó vẫn có tác dụng (ví dụ mở liên kết ngay). Tải nền hay chuyển hướng không đổi khung đang dùng.
- **Trang bắt đầu**: các lối tắt (Apple Developer, Wikipedia tiếng Việt, Swift.org, MDN) nằm gọn ngay dưới ô địa chỉ, kèm lối vào **Cặp website** và tối đa 3 cặp đã ghim (khi trang bắt đầu cao từ 240 pt, tức có ở iPhone SE chia 50/50; khung đã kéo nhỏ chỉ còn lối vào). Nếu cả hai khung cùng ở trang bắt đầu, cặp ghim chỉ hiện một lần ở khung đầu tiên đang thấy. Muốn mở địa chỉ hoặc tìm kiếm, dùng ô địa chỉ của khung. App chỉ kết nối mạng khi bạn chọn lối tắt, mở một cặp hoặc bấm Đi.
- **Ô địa chỉ**:
  - Khi đọc, ô chỉ hiện tên miền thật của trang. Chạm một lần để sửa: URL đầy đủ hiện ra và được chọn hết, các nút phụ thu lại, nút **Hủy** xuất hiện ngay trong hàng. Trang web không bị đẩy khi bắt đầu sửa.
  - Chữ đang gõ là bản nháp riêng của từng khung: trang chuyển hướng giữa chừng không xóa nó. **Hủy** trả về địa chỉ thật mới nhất; **Đi** mở đúng một lần ở đúng khung.
  - `apple.com` sẽ được mở thành `https://apple.com`. `thời tiết Huế` sẽ được tìm trên Google, với truy vấn được mã hóa bằng `URLComponents`.
  - Địa chỉ `http://` bị chặn; thông báo có nút **Thử HTTPS**. `javascript:`, `data:`, `file:`, các scheme lạ và URL chứa tên đăng nhập hoặc mật khẩu đều bị chặn, và không bao giờ được gửi sang công cụ tìm kiếm.
- **Tiến độ và lỗi**: đường tiến độ 2 pt ngay dưới thanh công cụ chỉ hiện khi trang tải lâu hơn khoảng 0,14 giây, và ẩn ngay khi tải xong, dừng hoặc lỗi. **Dừng** có tác dụng ngay. Lỗi tải hiện thành thông báo ngắn có **Thử lại** ở đúng khung đó; khung kia không bị chặn. Dừng tải không bị coi là lỗi.
- **Menu Thêm**, theo nhóm: điều hướng (Tiến, và Quay lại/Các tab khi khung hẹp); thư viện (Thêm/Sửa dấu trang, Dấu trang, Lịch sử — chỉ ở tab thường; Cặp website, Lưu cặp hiện tại — chỉ khi cả hai khung đang xem tab thường); bố cục (Phóng to/Chia lại, Đổi chỗ, Chia đều); chia sẻ (Chia sẻ, Mở liên kết bên ngoài); nhóm cuối có **Quyền riêng tư** (ở cả tab thường lẫn riêng tư) rồi tới **Xóa dữ liệu khung A** hoặc **Xóa dữ liệu khung B**, luôn nằm cuối cùng và đúng tên hồ sơ kể cả sau khi đổi chỗ.
- **Thanh chia**:
  - Chia dọc thì A/B trên–dưới, xoay ngang thì trái–phải. Tay nắm 36 × 5 pt xoay theo trục.
  - Kéo tay nắm để đổi tỉ lệ. Khi kéo, tay nắm đậm lên và một nhãn tạm như “40/60” (theo thứ tự trên/trái trước) hiện cạnh tay nắm. Mỗi khung được giữ trong khoảng 25–75% và không nhỏ hơn kích thước tối thiểu.
  - Thả cách mốc giữa tối đa 2 điểm phần trăm thì tự căn về 50/50, kèm một rung nhẹ. Chạm hai lần vào tay nắm hoặc chọn **Chia đều** cũng về 50/50.
  - Vùng kéo chỉ nới rộng quanh tay nắm và không đè lên nút của thanh công cụ. Cuộn, chọn chữ, thu phóng hay vuốt cạnh để quay lại ở chỗ khác vẫn đến trang web.
  - Xoay máy, chuyển app xuống nền hoặc hệ thống hủy cử chỉ giữa lúc kéo: nhãn tạm biến mất và bố cục trở về như trước khi kéo. Tỉ lệ chỉ được lưu sau một thao tác hoàn tất.
  - Với VoiceOver: vuốt lên hoặc xuống để đổi 5% mỗi lần. Giá trị đọc ra gồm tên và tỉ lệ từng khung, ví dụ “Khung trên B 65%, khung dưới A 35%”. Thanh chia có thao tác tùy chỉnh “Chia đều” và “Đổi chỗ hai khung”.
- **Đổi chỗ**: hai phiên đổi vị trí và mỗi phiên mang theo phần diện tích của mình (giữ quy ước của bản 01). Ví dụ A trên 35% / B dưới 65% thành B trên 65% / A dưới 35%.
- **Phóng to**: khung còn lại được ẩn hẳn khỏi màn hình, VoiceOver và vùng chạm. Trang của nó vẫn giữ nguyên trạng thái. Nút Chia lại luôn có trên thanh công cụ.
- **Bàn phím**:
  - Bố cục tránh bàn phím được tính riêng, tách khỏi tỉ lệ bạn đã chọn. Ô đang nhập được ưu tiên; nếu không đủ chỗ, khung kia thu lại thành một hàng nhưng nhãn A/B vẫn nhìn thấy. Trên iPhone màn hình nhỏ (như iPhone SE), việc này xảy ra mỗi khi bàn phím mở; chạm ô địa chỉ trên hàng đó để chuyển thẳng sang khung kia mà không phải đóng bàn phím.
  - Chuyển từ ô nhập A sang ô nhập B thì bố cục chuyển thẳng, không nhảy về 50/50 ở giữa.
  - Đóng bàn phím thì về đúng tỉ lệ đã chọn. Nếu trong lúc có bàn phím bạn chủ động kéo thanh chia hoặc chọn Chia đều, lựa chọn đó được giữ và lưu. Bố cục tránh bàn phím không bao giờ được lưu, và không làm thoát chế độ phóng to.
  - Trục chia chỉ phụ thuộc vào việc iPhone đang dọc hay ngang, không đổi khi bàn phím mở.
- **Chuyển động**: đổi nhãn khoảng 0,12 giây, căn giữa 0,18 giây, phóng to/chia lại 0,24 giây. Chuyển động bị ngắt giữa chừng sẽ tiếp tục từ trạng thái đang hiển thị. Khi bật *Giảm chuyển động*, app bỏ trượt, phóng và nảy nhưng vẫn kéo trực tiếp được. App không dùng nền trong suốt nên *Giảm độ trong suốt* không làm thay đổi gì. Hỗ trợ giao diện sáng/tối và chữ lớn (thanh công cụ vẫn một hàng).

## 6. Dữ liệu và quyền riêng tư

- **Trong app**: menu Thêm › **Quyền riêng tư** mở một màn hình chỉ đọc, nội dung nằm sẵn trong app, tóm tắt những gì dưới đây. Mở màn hình này không tải trang, không kết nối mạng và không ghi lịch sử. App chưa có URL chính sách quyền riêng tư công khai; bản nháp nằm trong [docs/DUOBROWSE-06-DISTRIBUTION.md](docs/DUOBROWSE-06-DISTRIBUTION.md) và phải được đăng trước khi gửi App Review.
- **Hồ sơ**: tab thường của mỗi khung dùng một `WKWebsiteDataStore(forIdentifier:)` riêng. Hai UUID được tạo đúng một lần, lưu trong `UserDefaults` và giữ nguyên qua các lần mở app và khi nâng cấp từ bản 02 (cùng thứ tự, tỉ lệ và các phiên đăng nhập). Nếu dữ liệu lưu bị hỏng hoặc hai UUID trùng nhau, app tự tạo lại. App không nhập gì từ dữ liệu của WebKit.
- **Tab riêng tư**: mỗi khung có một `WKWebsiteDataStore.nonPersistent()` riêng, tạo khi mở tab riêng tư đầu tiên của khung và dùng chung cho các tab riêng tư của khung đó. Như vậy có bốn kho tách biệt: thường A, thường B, riêng tư A, riêng tư B. Đóng tab riêng tư cuối cùng thì mọi web view và tham chiếu tới kho tạm của khung bị bỏ; mở lại là phiên mới, không còn cookie cũ. Địa chỉ, tiêu đề, bản nháp, lịch sử và gợi ý của tab riêng tư không bao giờ được ghi xuống máy, `UserDefaults` hay log. Khi app rời trạng thái hoạt động mà còn tab riêng tư, cả cửa sổ (kể cả danh sách tab, ô địa chỉ đang mở) được che trước khi hệ thống chụp ảnh cho trình chuyển app, và lớp che được gỡ khi quay lại.
- **Những gì được lưu**:
  - `UserDefaults`: chỉ hai UUID, thứ tự hai khung và tỉ lệ chia.
  - `Application Support/DuoBrowse/Profiles/<UUID>/bookmarks.json`: chỉ có khi bạn lưu dấu trang — tên và địa chỉ HTTPS bạn đã xác nhận.
  - `Application Support/DuoBrowse/Profiles/<UUID>/history.json`: tùy chọn bật/tắt lịch sử của hồ sơ, và chỉ khi bạn bật thì có thêm địa chỉ HTTPS, tiêu đề và thời điểm của các trang tải xong ở tab thường.
  - `Application Support/DuoBrowse/Pairs/<UUID A>-<UUID B>/pairs.json`: chỉ có khi bạn lưu cặp website. Đây là một tệp dùng chung cho đúng bộ hồ sơ A/B (không ghi hai bản vào hai hồ sơ), gồm UUID của cặp, tên, hai địa chỉ HTTPS, thứ tự, tỉ lệ, trạng thái ghim và thời điểm tạo/sửa. Tệp ghi kèm hai UUID hồ sơ; nếu không khớp bộ hồ sơ hiện tại thì app báo và không dùng, không ghi đè. Mục không hợp lệ (địa chỉ, tỉ lệ, ID trùng) bị ẩn, không mở được, nhưng được giữ nguyên trong tệp. Không có URL nào trong `UserDefaults`; định dạng dữ liệu của bản 03 không đổi.
  - Danh sách tab đang mở **không** được lưu. Không có tệp khôi phục phiên.
- **Cách lưu**: JSON có số phiên bản, ghi nguyên tử với bảo vệ tệp (`completeUntilFirstUserAuthentication`), mỗi hồ sơ một chuỗi ghi tuần tự ngoài main thread; thư mục được loại khỏi bản sao lưu và không đồng bộ iCloud. Tệp thiếu nghĩa là chưa có dữ liệu. Tệp hỏng, do phiên bản mới hơn ghi hoặc không đọc được thì phần đó chuyển sang chỉ đọc kèm thông báo: **Thử đọc lại**, hoặc **Bắt đầu danh sách mới** (tệp cũ được đổi tên và giữ lại). App không bao giờ âm thầm ghi đè tệp hỏng bằng danh sách trống. Hết dung lượng hoặc lỗi ghi được báo trong màn hình tương ứng kèm **Thử lưu lại**; dữ liệu vẫn còn trong bộ nhớ.
- **Địa chỉ không bao giờ được lưu** (dấu trang và lịch sử dùng chung một chính sách): không phải HTTPS (trang bắt đầu, trang thử nghiệm, trang lỗi), có tên đăng nhập/mật khẩu, hoặc có dấu hiệu chứa bí mật — tham số ở query hay fragment như `code`, `token`, `access_token`, `id_token`, `session`, `password`, `key`, `signature`, `X-Amz-Signature`, `otp`, `invite`… và tên ghép chứa chúng như `api_token`, `PHPSESSID`, `auth_key`, kể cả tham số `;jsessionid=` trong đường dẫn; giá trị dạng JWT hoặc chuỗi ngẫu nhiên rất dài; đường dẫn kiểu `/reset-password`, `/oauth`, `/callback`, `/magic-link`. Với địa chỉ đáng ngờ, cả địa chỉ lẫn tiêu đề đều bị bỏ. Địa chỉ đọc từ đĩa được kiểm tra lại trước khi hiện và trước khi mở, và vẫn đi qua bộ phân loại địa chỉ như khi gõ tay. So trùng chỉ chuẩn hóa scheme, tên miền và cổng mặc định; đường dẫn, query và fragment giữ nguyên.
- **Cặp website và chế độ riêng tư**: khi tab đang xem của bất kỳ khung nào là tab riêng tư (kể cả khung đang bị ẩn vì khung kia phóng to), mọi lệnh cặp và hàng cặp ghim đều ẩn ở cả hai khung, màn hình cặp đang mở được đóng ngay, và lệnh đến từ menu hay màn hình đã mở trước đó đều bị chặn. App không bao giờ tự rời chế độ riêng tư. Tab riêng tư chỉ nằm nền thì không chặn.
- **Xóa dữ liệu khung A** (hoặc **khung B**): hộp xác nhận nói rõ sẽ đóng mọi tab thường và riêng tư của khung đó, xóa dữ liệu website và danh sách lịch sử, giữ dấu trang, cặp website đã lưu và khung kia. Bấm Hủy thì không đổi gì. Khi xác nhận, app khóa khung, dừng và đóng mọi tab (kể cả tab đang tải), chặn các lượt ghi lịch sử cũ, bỏ kho riêng tư, xóa kho dữ liệu của UUID thường đúng một lần, rồi mở một tab thường trống báo đúng kết quả. Nếu chỉ xóa được một phần (ví dụ không ghi được danh sách lịch sử trống), thông báo trong tab nêu phần thất bại và có **Thử lại** (vẫn bấm được khi lúc đó đang mở màn hình khác). Khung còn lại không bị ảnh hưởng.
- Log chỉ ghi tên khung và mã lỗi; không ghi URL, tên cặp, cookie, tiêu đề, nội dung trang hay dữ liệu nhập. App không chèn script vào website.
- Camera và micro luôn bị từ chối. App không xin quyền vị trí và không chạy ở chế độ nền.
- `PrivacyInfo.xcprivacy` khai báo việc dùng `UserDefaults` với lý do `CA92.1`. Bản 03 và 04 không dùng thêm API cần khai báo lý do (không đọc thời gian tạo/sửa tệp, dung lượng trống hay thời gian khởi động). Dấu trang, lịch sử và cặp website chỉ nằm trên máy, không gửi đi đâu, nên app không thu thập hay theo dõi dữ liệu.

## 7. Cấu trúc mã nguồn

| Thư mục / file | Vai trò |
| --- | --- |
| `DuoBrowse/App/` | `DuoBrowseApp` (SwiftUI), `AppEnvironment` (nơi lưu cài đặt, chế độ test) |
| `DuoBrowse/App/PerfProbe.swift` | Đo đạc nhẹ: bộ đếm sự kiện chỉ có trong bản Debug (không ghi URL, tiêu đề hay nội dung), signpost tên cố định cho kéo thanh chia, dàn khung, đổi tab, mở cặp; theo dõi web view bằng tham chiếu yếu |
| `DuoBrowse/Model/AddressClassifier.swift` | Phân loại địa chỉ, từ khóa và chuỗi nguy hiểm |
| `DuoBrowse/Model/SplitLayout.swift` | Tỉ lệ, đổi chỗ, phóng to, ngữ cảnh bàn phím; `SplitLayoutEngine` tính frame (hàm thuần) |
| `DuoBrowse/Model/SettingsStore.swift` | Lưu UUID hồ sơ, thứ tự và tỉ lệ |
| `DuoBrowse/Model/BrowserState.swift` | Trạng thái hiển thị của mỗi tab và các banner lỗi/thông báo |
| `DuoBrowse/Model/TabCollection.swift` | `TabID`, nhóm Thường/Riêng tư và quy tắc chọn, đóng tab (thuần) |
| `DuoBrowse/Model/URLSafetyPolicy.swift` | Chính sách URL dùng chung cho dấu trang và lịch sử: HTTPS, bí mật, chuẩn hóa |
| `DuoBrowse/Model/WebsitePair.swift` | Cặp website: kiểm tra, so trùng, sắp xếp, tìm không dấu (thuần) |
| `DuoBrowse/Model/PairOpening.swift` | Ảnh chụp trạng thái tab, kế hoạch mở cặp cho hai khung, điều kiện lưu cặp hiện tại, gộp lần chạm (thuần) |
| `DuoBrowse/Model/Bookmarks.swift`, `History.swift` | Danh sách dấu trang, lịch sử (giới hạn 500, gộp tải lại, nhóm theo ngày), `HistoryPolicy`, `NavigationTracker` |
| `DuoBrowse/Storage/LibraryFileStore.swift` | Đọc/ghi JSON có phiên bản, ghi nguyên tử, bảo vệ tệp, giữ lại tệp hỏng |
| `DuoBrowse/Storage/PairLibrary.swift` | Tệp cặp website dùng chung cho bộ hồ sơ A/B; chỉ báo đã lưu sau khi ghi xong |
| `DuoBrowse/Storage/ProfileLibrary.swift` | Dấu trang, lịch sử và tùy chọn lịch sử của một hồ sơ; chuỗi ghi tuần tự; chặn ghi muộn |
| `DuoBrowse/Browser/BrowserSession.swift` | Một tab: WKWebView, KVO, `WKNavigationDelegate`, `WKUIDelegate`, hộp thoại kết thúc đúng một lần, ghi lịch sử theo sự kiện tải xong |
| `DuoBrowse/Browser/PairOpener.swift` | Thực hiện kế hoạch mở cặp trên hai khung (mỗi bên mở tối đa một lần); ánh xạ địa chỉ giả sang trang thử chỉ trong UI test bản Debug |
| `DuoBrowse/Browser/PaneTabs.swift` | Các tab của một khung, kho riêng tư `nonPersistent()` của khung, xóa dữ liệu ở cấp khung |
| `DuoBrowse/Browser/WebViewFactory.swift` | Tạo `WKWebViewConfiguration` với kho dữ liệu truyền vào trước khi tạo web view; `WebsiteDataCleaner` |
| `DuoBrowse/Browser/TestPages.swift` | Trang HTML cục bộ (hai trang dài, trang tải chậm, trang lỗi, trang chuyển hướng), **chỉ có trong bản Debug** khi chạy UI test |
| `DuoBrowse/UI/SplitBrowserViewController.swift` | Bố cục hai khung, chuyển động ngắt được, khung đang dùng, thanh chia, bàn phím, menu, lớp che riêng tư |
| `DuoBrowse/UI/PaneView.swift`, `PaneHeaderView.swift` | Một khung sống lâu dài (hiển thị tab đang chọn) và thanh công cụ dùng chung của nó |
| `DuoBrowse/UI/TabListViewController.swift` | Danh sách tab của một khung |
| `DuoBrowse/UI/BookmarkListViewController.swift`, `BookmarkEditorViewController.swift`, `HistoryListViewController.swift`, `LibraryStatus.swift` | Màn hình dấu trang, sửa dấu trang, lịch sử và thông báo lỗi đọc/ghi |
| `DuoBrowse/UI/PairListViewController.swift`, `PairEditorViewController.swift`, `PairViews.swift` | Danh sách cặp, trình sửa cặp, chọn dấu trang theo hồ sơ, hình xem trước thứ tự |
| `DuoBrowse/UI/DividerView.swift`, `StartPageView.swift`, `IssueBannerView.swift` | Thanh chia, trang bắt đầu, thông báo lỗi |
| `DuoBrowse/UI/Design.swift` | Khoảng cách, kích thước, thời lượng chuyển động, màu hệ thống; chính sách Giảm chuyển động |
| `DuoBrowse/UI/LoadingProgressPresenter.swift` | Quyết định khi nào hiện đường tiến độ (trễ 0,14 giây, bỏ hẹn giờ cũ) |
| `DuoBrowse/UI/PrivacyInfoViewController.swift` | Màn hình “Quyền riêng tư” chỉ đọc, nội dung cục bộ (`PrivacyNotice`) |
| `scripts/qa06.sh` | Chạy lại kiểm thử RC1 theo nhóm: test thường, bộ đo dài, QA03-01 lặp, Release, nâng cấp, ảnh QA |
| `DuoBrowseTests/` | Unit test, test lưu trữ và test WebKit (cookie bốn kho, tab, xóa dữ liệu) |
| `DuoBrowseUITests/` | UI test dùng trang cục bộ, không cần Internet |

App chỉ có **một lớp** xử lý khoảng trống bàn phím: ràng buộc đáy của vùng chứa hai khung, đặt theo khung bàn phím trong thông báo `keyboardWillChangeFrame` (gồm cả thanh Xong/∧/∨ của WebKit) và chạy cùng chuyển động của bàn phím. App không dùng `keyboardLayoutGuide` vì sau khi xoay máy lúc bàn phím đang mở, guide bỏ mất thanh phụ kiện đó và ô nhập sát đáy bị che. Phần SwiftUI bỏ qua safe area để không đẩy nội dung lên lần thứ hai.

## 8. Kiểm thử

### Tự động

- **Unit test**:
  - Phân loại URL và tìm kiếm tiếng Việt, chuỗi nguy hiểm, URL có query.
  - Bố cục: giới hạn 25–75%, căn giữa khi thả trong ±2 điểm, nhãn tỉ lệ, hủy kéo, đổi chỗ, phóng to, bố cục tránh bàn phím (không dịch nội dung khi sửa địa chỉ, giữ tỉ lệ đã chọn, không lưu bố cục tạm).
  - Đường tiến độ: tải nhanh không hiện, tải chậm hiện, dừng ẩn ngay, hẹn giờ cũ không làm hiện lại.
  - Màn hình hai khung trong app host: VoiceOver tăng/giảm 5%, tên và tỉ lệ sau đổi chỗ, nhóm menu, tên lệnh xóa sau đổi chỗ, khung đang dùng, giải phóng bộ nhớ.
  - UUID khác nhau và ổn định khi khởi tạo lại; thông báo lỗi (không có Thử lại cho POST, không báo lỗi khi người dùng dừng).
  - Tab (`TabCollectionTests`): đóng tab nền/tab đang xem/tab cuối, kết thúc phiên riêng tư, nhớ lựa chọn từng nhóm, đóng tất cả đúng nhóm.
  - Chính sách URL, dấu trang, lịch sử (`LibraryModelTests`): bí mật ở query, fragment và đường dẫn; JWT; chuẩn hóa; địa chỉ sai không thành tìm kiếm; chống trùng, gộp, tìm không dấu; giới hạn 500, gộp tải lại, nhóm Hôm nay/Hôm qua; chuỗi sự kiện điều hướng tổng hợp (redirect, dừng, lỗi, POST, lỗi HTTP).
  - Lưu trữ (`ProfileLibraryTests`, thư mục tạm): mặc định tắt, không ghi bù, chỉ bật cho A, chặn callback muộn sau khi tắt/xóa, tắt và xóa tách riêng, mở lại app, hai hồ sơ cùng trang khác tên, tệp thiếu, tệp hỏng không bị ghi đè, tệp phiên bản mới hơn, lỗi ghi rồi thử lại, loại khỏi sao lưu.
  - Cặp website (`WebsitePairTests`, `PairLibraryTests`): kiểm tra địa chỉ và tỉ lệ, tên mặc định, tỉ lệ giữ nguyên giá trị, quy tắc trùng (theo A/B, thứ tự, phần trăm; bỏ qua chính mục đang sửa), sắp xếp ổn định, tìm không dấu; điều kiện lưu cặp hiện tại cho từng khung; kế hoạch mở (giữ, chọn lại, dùng tab sạch, mở tab mới, tải lại bên lỗi, từ chối trước khi đổi gì); gộp lần chạm và bỏ lệnh cũ; tệp thiếu, hỏng, phiên bản mới hơn, sai bộ hồ sơ, lỗi ghi rồi thử lại, lưu nhanh nhiều lần, giữ mục không hợp lệ, không đụng dấu trang.
  - Màn hình hai khung: năm nhóm menu (bốn ở tab riêng tư), lệnh cặp ẩn ở cả hai khung khi một khung đang ở tab riêng tư, mở cặp (áp bố cục đúng một lần, thoát phóng to, mở lại chỉ khôi phục bố cục, không tải lại, giữ tab đang gõ dở), cùng địa chỉ ở hai hồ sơ không chung cookie, lưu cặp hiện tại theo trang đã tải và bố cục đã chốt, xóa dữ liệu giữ cặp, đổi tab chỉ gắn đúng một web view mỗi khung, nhãn riêng tư, lớp che khi rời app, chuỗi đánh dấu riêng tư không ra tệp hay `UserDefaults` (có chuỗi đối chứng ở tab thường), xóa dữ liệu báo kết quả đúng khung.
- **Nâng cấp** (`UpgradeCheckTests`, chỉ khi có `DUOBROWSE_UPGRADE_STEP`, trên simulator riêng qua `scripts/qa06.sh upgrade`): bản cũ ghi dữ liệu mẫu giả vào kho thật (tỉ lệ, thứ tự, dấu trang, tùy chọn và mục lịch sử, hai cặp có một cặp ghim, cookie thử ở A và B); bản mới cài đè rồi đọc lại tất cả, kể cả UUID hồ sơ. Bước nạp chỉ xong khi UserDefaults và cookie đã nằm trên đĩa (tiến trình host bị dừng ngay khi bài kết thúc). Cookie được đọc lại qua một web view của app, vì WebKit chỉ nạp cookie đã lưu của một kho khi có trang dùng kho đó. Script ghi trạng thái dữ liệu trên đĩa sau từng bước và kiểm tra mọi khóa UserDefaults của bản cũ còn nguyên giá trị.
- **Test WebKit**: cookie cùng tên, domain, path ở hai kho thử nghiệm riêng; xóa A thì B còn nguyên; điều hướng, đóng tab giải phóng web view, Thử lại sau khi tiến trình WebContent dừng. `PaneTabsTests`: cùng một cookie ở bốn kho (thường A/B, riêng tư A/B), chung kho trong nhóm riêng tư, đóng tab riêng tư cuối rồi mở lại thì mất cookie cũ; đổi tab không tải lại; callback và hộp thoại của tab nền không lên giao diện; đóng tab khi hộp thoại đang mở trả Hủy đúng một lần; xóa khung A khi có tab thường, riêng tư và đang tải; 20 vòng mở/đổi/đóng tab giải phóng hết phiên và web view; địa chỉ đã xác nhận đi theo lượt tải thành công, đổi fragment và `pushState`, bị bỏ khi tải lỗi; bước mở cặp dùng lại tab sạch, không tải lại trang đang hiển thị, mở tab mới khi có bản nháp, chỉ tải lại bên lỗi. Dữ liệu thử được dọn sau khi chạy.
- **Hiệu năng** (`PerformanceTests.swift`, xem [docs/DUOBROWSE-05-PERFORMANCE.md](docs/DUOBROWSE-05-PERFORMANCE.md)):
  - `PerformanceCountingTests` chạy cùng unit test thường và đếm việc thừa bằng `PerfProbe`: tiến độ tải chỉ cập nhật đường tiến độ (không tra dấu trang, không sắp xếp cặp, không tính lại cặp ghim), hai tab cùng địa chỉ vẫn vẽ đúng tab mới; tải thật, Dừng, lỗi, đổi tab, Thử lại, trang tự chuyển hướng; kéo thanh chia 20 vòng 25→75→50 không dàn lại khung khi frame không đổi, không lưu bố cục từng bước, giữ trang, bản nháp và vị trí đọc; danh sách cặp không tìm lại khi tab đổi; chỉ một trang bắt đầu hiện ba cặp ghim đầu, mô tả vị trí đổi theo khi xoay; cảnh báo bộ nhớ, tiến trình WebContent dừng, xóa dữ liệu khung giải phóng tab đã đóng; mở lại cặp đang hiển thị 22 lần không tạo tab hay tải gì. Thư viện giả: 500 lịch sử, 100 dấu trang, 100 cặp.
  - `PerformanceMeasurementTests` (chỉ khi `TEST_RUNNER_DUOBROWSE_PERF=1`): 60 giây đứng yên, chuỗi tiến độ, kéo thanh chia, bộ nhớ với 2/4/8 tab qua ba vòng, tab trống/đã tải/đã đóng, thao tác thư viện. Thời gian ghi trung vị và min–max sau lượt chạy khởi động.
  - Vòng đời 20 lần mở/đổi/đóng tab trong `PaneTabsTests` có thêm một tab đang tải và một tab có hộp thoại JavaScript đang mở.
- **UI test** (scheme nội bộ `duobrowse-test:`, chờ theo điều kiện, không dùng sleep):
  - `QAUITests`: QA01 giữ trang, bản nháp, lịch sử, vị trí đọc qua 35/65, đổi chỗ, phóng to, chia lại, xoay; QA02 chạm đầu tiên và cử chỉ gần thanh chia; QA03 các mốc 25/35/49/50/51/65/75, chạm hai lần, lưu tỉ lệ khi mở lại app, 20 vòng kéo/đổi chỗ/phóng to/chia lại; QA04 bàn phím; QA05 tiến độ, Dừng, Tải lại, lỗi một bên; QA06 giao diện tối, Giảm chuyển động, chữ lớn.
  - `DuoBrowseUITests`: khởi động, bàn phím ở ô địa chỉ và ô nhập sát đáy, xoay và chuyển nền, địa chỉ bị chặn, `target=_blank`, popup do script mở, `confirm` của JavaScript, xóa dữ liệu khung A sau khi đổi chỗ.
  - `QA03UITests`: QA03-01 A1/A2/B1 qua đổi tab, 35/65, đổi chỗ, xoay, phóng to; QA03-02 tab nền tải chậm không chiếm tab đang xem, đóng tab nền, tab cuối, hủy đóng tất cả; QA03-04 dấu trang (thêm, trùng, tìm, xóa, mở trong tab mới, địa chỉ sai, hai hồ sơ, mở lại app); QA03-05 lịch sử mặc định tắt, bật riêng A, trang nội bộ không được ghi, mở lại app; QA03-06 tab riêng tư (nhãn khi phóng to, không có thư viện, giữ nhóm khi chuyển sang Thường, ra nền rồi quay lại); QA03-07 xóa dữ liệu A sau khi đổi chỗ, B giữ nguyên.
  - `QA05UITests` (chỉ khi `TEST_RUNNER_DUOBROWSE_PERF=1`): thời gian khởi động, kéo thanh chia (CPU, bộ nhớ, signpost), bộ nhớ khi mở tab trống, 20 vòng kéo xen đổi chỗ, phóng to, xoay và bàn phím mà trang, bản nháp và vị trí đọc còn nguyên.
  - `QA06UITests`: lối vào **Quyền riêng tư** từ khung A (tab thường) và khung B (tab riêng tư), đọc được tới đoạn cuối, không tải lại trang, không rời chế độ riêng tư, lịch sử vẫn tắt. Các bài chỉ chạy khi có biến môi trường (qua `scripts/qa06.sh`): `DUOBROWSE_SCREENSHOTS` (ảnh QA), `DUOBROWSE_RELEASE_CHECK` (app khởi chạy thường với hai trang HTTPS thật, cặp, tab riêng tư, mở lại app), `DUOBROWSE_INSTALL_CHECK` (màn hình đầu sau khi cài mới hoặc cài đè).
  - Vị trí đọc trong QA01, QA03-01 và QA04-03 được đặt bằng `BrowserScreen.scrollToReadingPoint`: kéo từng đoạn ngắn không có quán tính và chờ trang đứng yên, không phụ thuộc số lần vuốt. Sau khi đổi tab hoặc bố cục, `assertReadingPoint` kiểm tra đúng mốc đã ghi vẫn cách mép trên web view như cũ (sai số 2 pt).
  - `QA04UITests`: QA04-01 tạo cặp bằng tay, chọn dấu trang đúng hồ sơ, tìm không dấu, ghim, sửa rồi hủy, mở lại app không tự mở cặp, xóa; QA04-02 lưu cặp hiện tại với B trên 65%, mở lại từ A trên 50% đang phóng to, xoay ngang, biên 25/75 và 50/50 trong trình sửa; QA04-03 mở cặp vào tab mới, tab cũ giữ chữ đang gõ, vị trí đọc, Quay lại; tab có bản nháp không bị dùng lại; QA04-04 cùng địa chỉ ở A/B, cặp trùng, khác thứ tự, khác fragment, mở lặp 20 lần và chạm đúp; QA04-05 tab riêng tư ở A, ở B, cả hai, bị ẩn khi phóng to, chỉ ở nền, xóa dữ liệu khi trang của cặp đang tải; QA04-06 địa chỉ bị từ chối, đang tải, trang lỗi, chuyển hướng, lỗi mạng một bên và Thử lại; QA04-07 xóa dữ liệu A giữ cặp và dấu trang, xóa cặp không đóng tab; QA04-08 giao diện tối, chữ lớn, Giảm chuyển động, menu của cả hai hồ sơ, nhãn VoiceOver. Cặp trong UI test dùng địa chỉ giả `https://duobrowse.test/thu/<trang>`: chỉ trong UI test bản Debug, sau khi đã qua chính sách URL thật, địa chỉ này được tải bằng trang thử cục bộ tương ứng; `duobrowse-test:` không bao giờ được lưu.
  - Dấu trang trong UI test dùng địa chỉ giả `https://duobrowse.test/…` (tên miền dành riêng, không có máy chủ thật). Trang thử nghiệm không phải HTTPS nên không bao giờ vào lịch sử; việc ghi lịch sử được kiểm tra bằng sự kiện điều hướng HTTPS tổng hợp trong unit test.

Muốn xem tận mắt các trang thử nghiệm trong bản Debug, thêm đối số `-DuoBrowseUITesting` vào *Product › Scheme › Edit Scheme… › Run › Arguments*. Khi có đối số này, trang bắt đầu hiện thêm “Trang thử nghiệm 1/2” và app dùng nơi lưu cài đặt riêng cho chế độ test. Đi kèm đối số đó còn có (chỉ bản Debug):

| Đối số | Tác dụng |
| --- | --- |
| `-DuoBrowseKeepLayout` | Giữ tỉ lệ và thứ tự đã lưu (mặc định chế độ test luôn bắt đầu từ 50/50) |
| `-DuoBrowseKeepLibrary` | Giữ dấu trang, lịch sử và cặp website thử nghiệm của lần chạy trước (mặc định chế độ test bắt đầu trống, trong thư mục riêng `Application Support/DuoBrowse-UITesting`) |
| `-DuoBrowseReduceMotion` | Chạy như khi bật *Giảm chuyển động* |
| `-DuoBrowseDarkAppearance` | Ép giao diện tối (simulator không phải lúc nào cũng áp dụng giao diện hệ thống cho app) |

Bản Release không chứa các trang và đối số này.

### Thử tay (nên làm trên iPhone thật)

Không dùng tài khoản cá nhân hay dữ liệu thật; nếu cần đăng nhập, hãy dùng tài khoản thử.

1. Mở `https://developer.apple.com` ở A và `https://vi.wikipedia.org` ở B. Cuộn cả hai khung: lần chạm đầu tiên vào khung nào thì khung đó phải phản hồi.
2. Cho cả hai khung cùng tải, rồi bấm **Dừng** ở A. A dừng mà không hiện banner lỗi; B vẫn tải tiếp.
3. Mở bàn phím ở khung trên, rồi ở khung dưới, cả ở ô địa chỉ lẫn ô nhập trên trang. Ô đang nhập phải luôn nhìn thấy được, và bố cục phải trở về đúng như cũ sau khi đóng bàn phím.
4. Xoay ngang rồi dọc khi đang đọc giữa trang; chuyển app xuống nền rồi quay lại.
5. Bật Chế độ máy bay, bấm Tải lại để thấy banner **Thử lại** ở đúng khung, sau đó tắt Chế độ máy bay và bấm **Thử lại**.
6. Gửi một form POST thử, rồi bấm Tải lại: app tải lại bằng GET và không gửi lại form.
7. Đăng nhập cùng một website bằng hai tài khoản thử ở hai khung. Dùng **Xóa dữ liệu khung A**, xác nhận B vẫn còn đăng nhập.
8. Phát một video có `playsinline` trong khung.
9. Bật VoiceOver và điều chỉnh thanh chia: mỗi lần vuốt đổi 5%, và sau khi đổi chỗ, giá trị đọc ra phải nêu đúng tên khung.
10. Kéo thanh chia thả gần giữa: phải căn về 50/50 với đúng một rung nhẹ.
11. Mở hai tab ở A, đọc giữa trang ở tab 1, gõ dở vào một ô nhập; chuyển sang tab 2 rồi về: trang, vị trí đọc và chữ đã gõ còn nguyên.
12. Mở tab riêng tư ở A, đăng nhập tài khoản thử; mở tab riêng tư thứ hai (vẫn đăng nhập). Vuốt lên vào trình chuyển app: nội dung phải bị che. Đóng cả hai tab riêng tư rồi mở lại: đã đăng xuất. Tab thường A và khung B vẫn đăng nhập như cũ.
13. Lưu dấu trang một trang HTTPS ở A, bật lịch sử cho A, mở vài trang; thoát hẳn app rồi mở lại: dấu trang và lịch sử còn, tab thì không.
14. Mở hai trang HTTPS ở A và B, đổi chỗ, kéo B lên khoảng 65%, chọn **Lưu cặp hiện tại**, đặt tên rồi Lưu. Chia đều, phóng to A, rồi mở lại cặp từ danh sách: B trên khoảng 65%, đúng hai trang, không tải lại. Xoay ngang: B bên trái.
15. Gõ dở vào ô nhập của một trang ở A, rồi mở một cặp khác: A mở tab mới, tab cũ còn nguyên chữ đã gõ. Mở tab riêng tư ở B: lệnh cặp biến mất ở cả hai khung. Dùng **Xóa dữ liệu khung A**: cặp vẫn còn trong danh sách.

## 9. Giới hạn đã biết

- **Đăng nhập**: một số luồng OAuth hoặc SSO cần cửa sổ con hoặc chặn trình duyệt nhúng (ví dụ đăng nhập Google trong `WKWebView`). DuoBrowse chặn popup tự bật; với các luồng này, hãy dùng **Mở liên kết bên ngoài**. Phiên trong Safari khác với phiên trong khung. App không sao chép cookie và không tìm cách vượt qua các giới hạn này.
- **Video và âm thanh**: video phát ngay trong khung khi trang hỗ trợ `playsinline`; video có tiếng cần người dùng chạm để phát. Không đảm bảo hai luồng âm thanh phát cùng lúc, không phát nền, và không phải website nào cũng tương thích.
- Chỉ hỗ trợ HTTPS. App không có trình quản lý tải xuống: nội dung không hiển thị được sẽ hiện banner kèm tùy chọn mở bên ngoài.
- Website cần camera, micro hoặc vị trí sẽ không có các quyền này.
- **Nhận diện URL nhạy cảm là heuristic**: dựa trên tên tham số (cả tên ghép như `api_token`, `PHPSESSID`, `;jsessionid=` trong đường dẫn), mẫu đường dẫn, JWT và chuỗi ngẫu nhiên dài. Nó không thể nhận ra mọi bí mật — ví dụ mã nằm trong đường dẫn ngắn không theo mẫu nào (`/s/Ab12Cd`), hay tham số có tên vô hại nhưng mang dữ liệu cá nhân. Ngược lại, nó có thể từ chối trang hợp lệ có tham số trùng tên (như `key=`). Vì vậy lịch sử mặc định tắt và chỉ ghi khi bạn bật; dấu trang chỉ lưu khi bạn bấm Lưu.
- Tab không được khôi phục sau khi thoát hẳn app. Không có ảnh thu nhỏ của tab.
- Chế độ riêng tư chỉ tách dữ liệu trong app; không ẩn địa chỉ IP, không chặn theo dõi, và không phải chế độ ẩn danh. Ảnh trong trình chuyển app được che bằng lớp phủ khi app rời trạng thái hoạt động; việc hệ thống chụp đúng lớp phủ đã kiểm tra bằng mã, còn hình trong trình chuyển app cần xem tận mắt trên máy.
- Lịch sử chỉ có thể ghi trang HTTPS thật, nên UI test (dùng trang nội bộ) không tạo được mục lịch sử; danh sách có mục được kiểm tra bằng unit test.
- **Cặp website**: không đồng bộ giữa các máy, không tự mở khi khởi động, không lưu đăng nhập hay vị trí cuộn. Nếu bộ hồ sơ A/B đổi (ví dụ UUID bị tạo lại vì dữ liệu cài đặt hỏng), tệp cặp của bộ cũ được giữ nguyên nhưng không hiện. Thời điểm sửa lưu theo giây, nên hai cặp sửa trong cùng một giây được xếp ổn định theo thời điểm tạo rồi theo ID. Trang tự đổi địa chỉ ngay sau khi tải (thêm `#`, query hoặc `pushState`) không còn được coi là đang hiện đúng trang của cặp, nên mở lại cặp đó sẽ mở thêm một tab mới thay vì dùng lại tab cũ; app chọn cách này để không bao giờ tải đè lên trang người dùng đã đi tiếp. Mới thử bằng trang thử cục bộ, chưa thử với website thật.
- Chưa có đồng bộ cloud, tài khoản trong app, trình quản lý tải xuống hay bản phát hành App Store. Chưa có URL chính sách quyền riêng tư và URL hỗ trợ công khai; chưa ký, chưa archive để phân phối và chưa tải lên App Store Connect (xem [docs/DUOBROWSE-06-RELEASE.md](docs/DUOBROWSE-06-RELEASE.md)).
- Trên iOS 26, vuốt từ mép trái để quay lại trong web view chưa kiểm được: trên simulator iOS 26.3, cú vuốt do UI test tổng hợp không kích hoạt thao tác này kể cả với một `WKWebView` trơn, nên bước đó được ghi là lỗi dự kiến. Cần thử bằng tay trên iPhone (xem [docs/DUOBROWSE-06-RELEASE.md](docs/DUOBROWSE-06-RELEASE.md), QA06-02).
- Các kết quả kiểm thử tự động chạy trên simulator. Bộ nhớ, CPU và thời gian mới đo trên simulator (Mac Apple M2); pin, nhiệt độ, ProMotion và Energy Impact **chưa đo trên iPhone thật** (xem [docs/DUOBROWSE-05-PERFORMANCE.md](docs/DUOBROWSE-05-PERFORMANCE.md)).
- Mỗi tab tạo `WKWebView` ngay khi mở, kể cả tab trống, nên mỗi tab có một tiến trình WebContent riêng (khoảng 12 MB khi trống trên simulator). App không đóng, dỡ hay tải lại tab để giảm con số này.
