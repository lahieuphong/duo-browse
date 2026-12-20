# DuoBrowse

DuoBrowse là app iPhone có hai khung duyệt web thật dùng `WKWebView`. Khung **A** ở trên, khung **B** ở dưới (ở chế độ ngang thì A bên trái, B bên phải). Mỗi khung có lịch sử, cookie và hồ sơ đăng nhập riêng. Hai khung tải trang cùng lúc được và không làm ảnh hưởng nhau.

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

- **Thanh công cụ của mỗi khung** (một hàng, giống nhau ở A và B): nhãn A/B, Quay lại, ô địa chỉ, Tải lại/Dừng, nút **Thêm** (⋯). Mọi nút có vùng chạm 44 × 44 pt. Khi khung quá hẹp, Quay lại chuyển vào menu Thêm.
- **Khung đang dùng**: khung vừa được chạm, cuộn hoặc dùng thanh công cụ có nhãn chữ đậm trên nền xanh; khung kia có nhãn viền. Trang của khung kia không bị làm mờ, và lần chạm đầu tiên vào khung đó vẫn có tác dụng (ví dụ mở liên kết ngay). Tải nền hay chuyển hướng không đổi khung đang dùng.
- **Trang bắt đầu**: các lối tắt (Apple Developer, Wikipedia tiếng Việt, Swift.org, MDN) nằm gọn ngay dưới ô địa chỉ. Muốn mở địa chỉ hoặc tìm kiếm, dùng ô địa chỉ của khung. App chỉ kết nối mạng khi bạn chọn lối tắt hoặc bấm Đi.
- **Ô địa chỉ**:
  - Khi đọc, ô chỉ hiện tên miền thật của trang. Chạm một lần để sửa: URL đầy đủ hiện ra và được chọn hết, các nút phụ thu lại, nút **Hủy** xuất hiện ngay trong hàng. Trang web không bị đẩy khi bắt đầu sửa.
  - Chữ đang gõ là bản nháp riêng của từng khung: trang chuyển hướng giữa chừng không xóa nó. **Hủy** trả về địa chỉ thật mới nhất; **Đi** mở đúng một lần ở đúng khung.
  - `apple.com` sẽ được mở thành `https://apple.com`. `thời tiết Huế` sẽ được tìm trên Google, với truy vấn được mã hóa bằng `URLComponents`.
  - Địa chỉ `http://` bị chặn; thông báo có nút **Thử HTTPS**. `javascript:`, `data:`, `file:`, các scheme lạ và URL chứa tên đăng nhập hoặc mật khẩu đều bị chặn, và không bao giờ được gửi sang công cụ tìm kiếm.
- **Tiến độ và lỗi**: đường tiến độ 2 pt ngay dưới thanh công cụ chỉ hiện khi trang tải lâu hơn khoảng 0,14 giây, và ẩn ngay khi tải xong, dừng hoặc lỗi. **Dừng** có tác dụng ngay. Lỗi tải hiện thành thông báo ngắn có **Thử lại** ở đúng khung đó; khung kia không bị chặn. Dừng tải không bị coi là lỗi.
- **Menu Thêm**, theo nhóm: điều hướng (Tiến); bố cục (Phóng to/Chia lại, Đổi chỗ, Chia đều); chia sẻ (Chia sẻ, Mở liên kết bên ngoài); cuối cùng là **Xóa dữ liệu khung A** hoặc **Xóa dữ liệu khung B**, luôn đúng tên hồ sơ kể cả sau khi đổi chỗ.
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

- Mỗi khung dùng một `WKWebsiteDataStore(forIdentifier:)` riêng. Hai UUID được tạo đúng một lần, lưu trong `UserDefaults` và giữ nguyên qua các lần mở app. Nếu dữ liệu lưu bị hỏng hoặc hai UUID trùng nhau, app tự tạo lại.
- App chỉ lưu bốn giá trị: hai UUID, thứ tự hai khung và tỉ lệ chia. App **không** lưu URL, lịch sử hay dữ liệu form.
- **Xóa dữ liệu khung A** (hoặc **khung B**): app hỏi xác nhận, dừng trang, sau đó chỉ xóa kho dữ liệu của khung đó (cookie, bộ nhớ đệm, lưu trữ) và tạo lại `WKWebView`, nên lịch sử của khung cũng sạch. Khung còn lại không bị ảnh hưởng.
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
| `DuoBrowse/Browser/TestPages.swift` | Trang HTML cục bộ (hai trang dài, trang tải chậm, trang lỗi, trang chuyển hướng), **chỉ có trong bản Debug** khi chạy UI test |
| `DuoBrowse/UI/SplitBrowserViewController.swift` | Bố cục hai khung, chuyển động ngắt được, khung đang dùng, thanh chia, bàn phím, menu |
| `DuoBrowse/UI/PaneView.swift`, `PaneHeaderView.swift` | Một khung và thanh công cụ dùng chung của nó |
| `DuoBrowse/UI/DividerView.swift`, `StartPageView.swift`, `IssueBannerView.swift` | Thanh chia, trang bắt đầu, thông báo lỗi |
| `DuoBrowse/UI/Design.swift` | Khoảng cách, kích thước, thời lượng chuyển động, màu hệ thống; chính sách Giảm chuyển động |
| `DuoBrowse/UI/LoadingProgressPresenter.swift` | Quyết định khi nào hiện đường tiến độ (trễ 0,14 giây, bỏ hẹn giờ cũ) |
| `DuoBrowseTests/` | Unit test và test cookie WebKit |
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
- **Test WebKit**: cookie cùng tên, domain, path ở hai kho thử nghiệm riêng; xóa A thì B còn nguyên; điều hướng, xóa dữ liệu của phiên, Thử lại sau khi tiến trình WebContent dừng. Dữ liệu thử được dọn sau khi chạy.
- **UI test** (scheme nội bộ `duobrowse-test:`, chờ theo điều kiện, không dùng sleep):
  - `QAUITests`: QA01 giữ trang, bản nháp, lịch sử, vị trí đọc qua 35/65, đổi chỗ, phóng to, chia lại, xoay; QA02 chạm đầu tiên và cử chỉ gần thanh chia; QA03 các mốc 25/35/49/50/51/65/75, chạm hai lần, lưu tỉ lệ khi mở lại app, 20 vòng kéo/đổi chỗ/phóng to/chia lại; QA04 bàn phím; QA05 tiến độ, Dừng, Tải lại, lỗi một bên; QA06 giao diện tối, Giảm chuyển động, chữ lớn.
  - `DuoBrowseUITests`: khởi động, bàn phím ở ô địa chỉ và ô nhập sát đáy, xoay và chuyển nền, địa chỉ bị chặn, `target=_blank`, popup do script mở, `confirm` của JavaScript, xóa dữ liệu khung A sau khi đổi chỗ.

Muốn xem tận mắt các trang thử nghiệm trong bản Debug, thêm đối số `-DuoBrowseUITesting` vào *Product › Scheme › Edit Scheme… › Run › Arguments*. Khi có đối số này, trang bắt đầu hiện thêm “Trang thử nghiệm 1/2” và app dùng nơi lưu cài đặt riêng cho chế độ test. Đi kèm đối số đó còn có (chỉ bản Debug):

| Đối số | Tác dụng |
| --- | --- |
| `-DuoBrowseKeepLayout` | Giữ tỉ lệ và thứ tự đã lưu (mặc định chế độ test luôn bắt đầu từ 50/50) |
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

## 9. Giới hạn đã biết

- **Đăng nhập**: một số luồng OAuth hoặc SSO cần cửa sổ con hoặc chặn trình duyệt nhúng (ví dụ đăng nhập Google trong `WKWebView`). DuoBrowse chặn popup tự bật; với các luồng này, hãy dùng **Mở liên kết bên ngoài**. Phiên trong Safari khác với phiên trong khung. App không sao chép cookie và không tìm cách vượt qua các giới hạn này.
- **Video và âm thanh**: video phát ngay trong khung khi trang hỗ trợ `playsinline`; video có tiếng cần người dùng chạm để phát. Không đảm bảo hai luồng âm thanh phát cùng lúc, không phát nền, và không phải website nào cũng tương thích.
- Chỉ hỗ trợ HTTPS. App không có trình quản lý tải xuống: nội dung không hiển thị được sẽ hiện banner kèm tùy chọn mở bên ngoài.
- Website cần camera, micro hoặc vị trí sẽ không có các quyền này.
- Chưa có đồng bộ cloud, nhiều tab trong mỗi khung, hay bản phát hành App Store.
- Các kết quả kiểm thử tự động chạy trên simulator. Chưa đo bộ nhớ, độ mượt hay chạy trên iPhone thật trong project này.
