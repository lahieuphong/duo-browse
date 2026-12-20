# DuoBrowse

DuoBrowse là app iPhone có hai khung duyệt web thật dùng `WKWebView`. Khung **A** ở trên, khung **B** ở dưới (ở chế độ ngang thì A bên trái, B bên phải). Mỗi khung có lịch sử, cookie và hồ sơ đăng nhập riêng. Hai khung tải trang cùng lúc được và không làm ảnh hưởng nhau.

- Ngôn ngữ và công nghệ: Swift (Swift 6 language mode), iOS 17.0 trở lên. App dùng SwiftUI làm vỏ, phần bố cục, bàn phím và WebKit viết bằng UIKit.
- Chỉ dùng API công khai. Không có thư viện bên thứ ba, backend, iframe hay proxy.
- Thiết bị mục tiêu: iPhone 16 Pro Max. App chỉ chạy trên iPhone.

## 1. Cần gì và mở file nào

- Máy Mac có **Xcode 16 trở lên**. Project đã được kiểm tra với Xcode 26.3 và simulator iPhone 16 Pro Max chạy iOS 18.5.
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
```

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
   - Mục **Bundle Identifier**: đổi sang một giá trị của riêng bạn, ví dụ `com.tenban.DuoBrowse`. Giá trị mặc định `io.github.lahieuphong.DuoBrowse` có thể đã được người khác đăng ký, khi đó Xcode sẽ báo lỗi.
   - Nếu muốn chạy test trên iPhone, chọn cùng Team cho `DuoBrowseTests` và `DuoBrowseUITests`, đồng thời đổi Bundle Identifier của chúng theo cùng tiền tố.
5. **Chọn iPhone và bấm Run**
   - Trên thanh công cụ Xcode, chọn iPhone của bạn làm đích rồi bấm **Run** (⌘R).
   - Nếu iPhone báo *Nhà phát triển không được tin cậy*: vào *Cài đặt › Cài đặt chung › Quản lý VPN & Thiết bị*, chọn mục *Apple Development* có tên tài khoản của bạn, chọn **Tin cậy**, rồi mở lại app.

Lưu ý khi dùng Personal Team miễn phí: app chỉ dùng được 7 ngày, sau đó cần cắm máy và bấm Run lại. Mỗi lúc chỉ cài được một số ít app tự ký.

## 5. Cách dùng

- **Trang bắt đầu**: nhập địa chỉ hoặc từ khóa, hoặc chọn một lối tắt (Apple Developer, Wikipedia tiếng Việt, Swift.org, MDN). App chỉ kết nối mạng khi bạn chủ động chọn.
- **Hàng điều khiển của mỗi khung** (đúng một hàng): nhãn A/B, Quay lại, địa chỉ (chỉ hiện tên miền; chạm vào để xem và sửa URL đầy đủ), Tải lại/Dừng, nút **Thêm** (⋯).
- **Menu Thêm**: Tiến, Phóng to/Chia lại, Đổi chỗ hai khung, Chia đều 50/50, Mở liên kết bên ngoài (Safari), Chia sẻ, Xóa dữ liệu khung này.
- **Thanh chia**:
  - Kéo tay nắm ở giữa để đổi tỉ lệ. Mỗi khung được giữ trong khoảng 25–75% của vùng sử dụng được.
  - Chạm hai lần vào tay nắm để chia lại 50/50.
  - Với VoiceOver: vuốt lên hoặc xuống để đổi 5% mỗi lần. Thanh chia còn có thao tác tùy chỉnh “Chia đều” và “Đổi chỗ hai khung”.
  - Chỉ vùng quanh tay nắm nhận cử chỉ kéo; phần còn lại của đường chia vẫn chuyển chạm xuống trang web.
- **Thanh địa chỉ**:
  - `apple.com` sẽ được mở thành `https://apple.com`. `thời tiết Huế` sẽ được tìm trên Google, với truy vấn được mã hóa bằng `URLComponents`.
  - Địa chỉ `http://` bị chặn; banner báo lỗi có nút **Thử HTTPS**.
  - `javascript:`, `data:`, `file:`, các scheme lạ và URL chứa tên đăng nhập hoặc mật khẩu đều bị chặn, và không bao giờ được gửi sang công cụ tìm kiếm.
- **Bàn phím**:
  - Khi gõ ở một khung, nếu khung đó quá thấp thì app nới khung ra. Nếu vẫn không đủ chỗ, khung kia thu lại chỉ còn hàng điều khiển.
  - Đóng bàn phím xong, bố cục trở về đúng như trước. Tỉ lệ tạm thời lúc có bàn phím không được lưu.
  - Trục chia chỉ phụ thuộc vào việc iPhone đang dọc hay ngang, không đổi khi bàn phím mở.

## 6. Dữ liệu và quyền riêng tư

- Mỗi khung dùng một `WKWebsiteDataStore(forIdentifier:)` riêng. Hai UUID được tạo đúng một lần, lưu trong `UserDefaults` và giữ nguyên qua các lần mở app. Nếu dữ liệu lưu bị hỏng hoặc hai UUID trùng nhau, app tự tạo lại.
- App chỉ lưu bốn giá trị: hai UUID, thứ tự hai khung và tỉ lệ chia. App **không** lưu URL, lịch sử hay dữ liệu form.
- **Xóa dữ liệu khung này**: app hỏi xác nhận, dừng trang, sau đó chỉ xóa kho dữ liệu của khung đó (cookie, bộ nhớ đệm, lưu trữ) và tạo lại `WKWebView`, nên lịch sử của khung cũng sạch. Khung còn lại không bị ảnh hưởng.
- Log chỉ ghi tên khung và mã lỗi; không ghi URL, cookie, nội dung trang hay dữ liệu nhập. App không chèn script vào website.
- Camera và micro luôn bị từ chối. App không xin quyền vị trí và không chạy ở chế độ nền.
- `PrivacyInfo.xcprivacy` khai báo việc dùng `UserDefaults` với lý do `CA92.1`. App không thu thập hay theo dõi dữ liệu.

## 7. Cấu trúc mã nguồn

| Thư mục / file | Vai trò |
| --- | --- |
| `DuoBrowse/App/` | `DuoBrowseApp` (SwiftUI), `AppEnvironment` (nơi lưu cài đặt, chế độ test) |
| `DuoBrowse/Model/AddressClassifier.swift` | Phân loại địa chỉ, từ khóa và chuỗi nguy hiểm |
| `DuoBrowse/Model/SplitLayout.swift` | Tỉ lệ, đổi chỗ, phóng to, ngữ cảnh bàn phím; `SplitLayoutEngine` tính frame (hàm thuần) |
| `DuoBrowse/Model/SettingsStore.swift` | Lưu UUID hồ sơ, thứ tự và tỉ lệ |
| `DuoBrowse/Model/BrowserState.swift` | Trạng thái hiển thị của mỗi khung và các banner lỗi |
| `DuoBrowse/Browser/BrowserSession.swift` | Một phiên WebKit: theo dõi KVO, `WKNavigationDelegate`, `WKUIDelegate`, xóa dữ liệu |
| `DuoBrowse/Browser/WebViewFactory.swift` | Tạo `WKWebViewConfiguration` với kho dữ liệu riêng; `WebsiteDataCleaner` |
| `DuoBrowse/Browser/TestPages.swift` | Hai trang HTML cục bộ, **chỉ có trong bản Debug** khi chạy UI test |
| `DuoBrowse/UI/SplitBrowserViewController.swift` | Bố cục hai khung, thanh chia, bàn phím, menu |
| `DuoBrowse/UI/PaneView.swift`, `PaneHeaderView.swift` | Một khung và hàng điều khiển của nó |
| `DuoBrowse/UI/DividerView.swift`, `StartPageView.swift`, `IssueBannerView.swift` | Thanh chia, trang bắt đầu, banner lỗi |
| `DuoBrowseTests/` | Unit test và test cookie WebKit |
| `DuoBrowseUITests/` | UI test dùng trang cục bộ, không cần Internet |

App chỉ có **một lớp** xử lý khoảng trống bàn phím: đáy vùng chứa hai khung bám vào `view.keyboardLayoutGuide`. Phần SwiftUI bỏ qua safe area để không đẩy nội dung lên lần thứ hai.

## 8. Kiểm thử

### Tự động

- **Unit test**:
  - Phân loại URL và tìm kiếm tiếng Việt, chuỗi nguy hiểm, URL có query.
  - Giới hạn tỉ lệ, đổi chỗ, phóng to, khôi phục tỉ lệ sau khi đóng bàn phím, tính frame.
  - UUID khác nhau và ổn định khi khởi tạo lại.
  - Banner lỗi: không có Thử lại cho POST; không báo lỗi khi người dùng chủ động dừng.
- **Test WebKit**:
  - Dùng hai kho dữ liệu thử nghiệm riêng. Đặt cookie cùng tên, domain và path nhưng khác giá trị cho mỗi kho, đọc lại đúng từng bên.
  - Xóa A rồi xác nhận B còn nguyên.
  - Kiểm tra điều hướng, xóa dữ liệu của phiên, nút Thử lại sau khi tiến trình WebContent dừng, và rò rỉ đối tượng sau khi phiên được giải phóng.
  - Dữ liệu thử được dọn sau khi chạy.
- **UI test** (dùng scheme nội bộ `duobrowse-test:` và đợi theo điều kiện, không dùng sleep):
  - Bài kiểm tra quan trọng: cuộn A, gõ nháp ở B, đóng bàn phím, kéo thanh chia, đổi chỗ, phóng to B rồi chia lại. Mã tài liệu không đổi, nội dung đã gõ còn nguyên, Back/Forward chỉ đổi đúng khung.
  - Kéo và đổi chỗ 20 lần.
  - Giới hạn 25–75%, chạm hai lần để chia đều.
  - Bàn phím ở ô địa chỉ và ở input sát đáy của cả hai khung.
  - Xoay màn hình và chuyển app xuống nền.
  - Địa chỉ bị chặn; `target=_blank`; popup do script mở; hộp thoại `confirm` của JavaScript; xóa dữ liệu khung A.

Muốn xem tận mắt các trang thử nghiệm trong bản Debug, thêm đối số `-DuoBrowseUITesting` vào *Product › Scheme › Edit Scheme… › Run › Arguments*. Khi có đối số này, trang bắt đầu hiện thêm “Trang thử nghiệm 1/2” và app dùng nơi lưu cài đặt riêng cho chế độ test. Bản Release không chứa các trang này.

### Thử tay (nên làm trên iPhone thật)

Không dùng tài khoản cá nhân hay dữ liệu thật; nếu cần đăng nhập, hãy dùng tài khoản thử.

1. Mở `https://developer.apple.com` ở A và `https://vi.wikipedia.org` ở B. Cuộn cả hai khung: lần chạm đầu tiên vào khung nào thì khung đó phải phản hồi.
2. Cho cả hai khung cùng tải, rồi bấm **Dừng** ở A. A dừng mà không hiện banner lỗi; B vẫn tải tiếp.
3. Mở bàn phím ở khung trên, rồi ở khung dưới, cả ở ô địa chỉ lẫn ô nhập trên trang. Ô đang nhập phải luôn nhìn thấy được, và bố cục phải trở về đúng như cũ sau khi đóng bàn phím.
4. Xoay ngang rồi dọc khi đang đọc giữa trang; chuyển app xuống nền rồi quay lại.
5. Bật Chế độ máy bay, bấm Tải lại để thấy banner **Thử lại** ở đúng khung, sau đó tắt Chế độ máy bay và bấm **Thử lại**.
6. Gửi một form POST thử, rồi bấm Tải lại: app tải lại bằng GET và không gửi lại form.
7. Đăng nhập cùng một website bằng hai tài khoản thử ở hai khung. Dùng **Xóa dữ liệu khung này** ở A, xác nhận B vẫn còn đăng nhập.
8. Phát một video có `playsinline` trong khung.
9. Bật VoiceOver và điều chỉnh thanh chia.

## 9. Giới hạn đã biết

- **Đăng nhập**: một số luồng OAuth hoặc SSO cần cửa sổ con hoặc chặn trình duyệt nhúng (ví dụ đăng nhập Google trong `WKWebView`). DuoBrowse chặn popup tự bật; với các luồng này, hãy dùng **Mở liên kết bên ngoài**. Phiên trong Safari khác với phiên trong khung. App không sao chép cookie và không tìm cách vượt qua các giới hạn này.
- **Video và âm thanh**: video phát ngay trong khung khi trang hỗ trợ `playsinline`; video có tiếng cần người dùng chạm để phát. Không đảm bảo hai luồng âm thanh phát cùng lúc, không phát nền, và không phải website nào cũng tương thích.
- Chỉ hỗ trợ HTTPS. App không có trình quản lý tải xuống: nội dung không hiển thị được sẽ hiện banner kèm tùy chọn mở bên ngoài.
- Website cần camera, micro hoặc vị trí sẽ không có các quyền này.
- Chưa có đồng bộ cloud, nhiều tab trong mỗi khung, hay bản phát hành App Store.
- Các kết quả kiểm thử tự động chạy trên simulator. Chưa đo bộ nhớ, độ mượt hay chạy trên iPhone thật trong project này.
