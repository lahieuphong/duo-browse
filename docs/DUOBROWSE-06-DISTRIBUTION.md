# DUOBROWSE-06 — Cài đặt, archive và hồ sơ phát hành bản 1.0

Tài liệu dành cho chủ sở hữu DuoBrowse. Nó gồm cách cài app lên iPhone của bạn, cách tạo archive, những việc bạn phải tự quyết trước khi tải lên Apple, và các bản nháp văn bản cho TestFlight và App Store.

Kết quả kiểm thử RC1 nằm trong [DUOBROWSE-06-RELEASE.md](DUOBROWSE-06-RELEASE.md).

Bản 06 **chưa tải lên Apple, chưa gửi TestFlight, chưa nộp App Review và chưa công bố gì**.

## 1. Tình trạng ba đường phát hành

| Đường | Cần gì | Tình trạng RC1 |
| --- | --- | --- |
| **Cài cá nhân** lên iPhone 16 Pro Max của bạn | Apple Account miễn phí hoặc trả phí (Personal Team là đủ), iPhone đã ghép đôi, Developer Mode | **Chưa làm.** Máy Mac dùng để kiểm thử không có Team, chứng chỉ ký hay iPhone kết nối. Bạn làm theo mục 2. |
| **Beta TestFlight** | Thành viên Apple Developer Program, Team trả phí, bản ghi app trong App Store Connect, archive ký để phân phối, trả lời câu hỏi mã hóa | **Chưa sẵn sàng.** Thiếu Team, chữ ký phân phối và bản ghi App Store Connect. Thử nghiệm ngoài (external) cần thêm mô tả beta, email phản hồi và Beta App Review cho bản đầu tiên. |
| **Công khai trên App Store** | Như TestFlight, cộng URL chính sách quyền riêng tư công khai, URL hỗ trợ, App Privacy, phân loại tuổi, ảnh màn hình, mô tả, tên người bán | **Chưa sẵn sàng.** Ngoài các điều trên, còn thiếu URL chính sách công khai và liên kết tới nó (mục 9). |

Thông tin cấu hình hiện tại, đọc từ build thực tế:

- Tên hiển thị: **DuoBrowse**.
- Bundle ID: `io.github.lahieuphong.DuoBrowse`.
- Version **1.0**, build **1**.
- iOS 17.0 trở lên, chỉ iPhone, đứng dọc và hai hướng ngang.
- Ký tự động; Team (`DEVELOPMENT_TEAM`) đang để trống.

“RC1” chỉ là nhãn báo cáo. Nó không nằm trong số phiên bản iOS.

## 2. Cài lên iPhone của bạn bằng Xcode

Mọi bước làm trên Mac và iPhone của bạn. Không gửi Apple ID, mật khẩu hay tệp chứng chỉ cho bất kỳ ai.

1. **Ghép đôi iPhone với Mac**
   - Cắm iPhone bằng cáp, mở khóa, chọn **Tin cậy** máy tính này.
   - Trong Xcode, mở *Window › Devices and Simulators* (hoặc mục *Manage Run Destinations…* trong menu chọn thiết bị) để ghép đôi. Lần đầu Xcode chuẩn bị thiết bị vài phút.
2. **Bật Developer Mode** trên iPhone
   - Vào *Cài đặt › Quyền riêng tư & Bảo mật › Chế độ nhà phát triển*, bật lên rồi chọn **Khởi động lại**.
   - Sau khi khởi động lại, chọn **Bật** và nhập mật mã.
   - Mục này chỉ xuất hiện sau khi iPhone đã được ghép đôi với một máy Mac.
3. **Đăng nhập Apple Account trong Xcode**: *Xcode › Settings… › Apple Accounts › +*. Tài khoản miễn phí sẽ có một **Personal Team**.
4. **Chọn Team**
   - Chọn project **DuoBrowse**, target **DuoBrowse**, tab **Signing & Capabilities**.
   - Giữ **Automatically manage signing** và chọn Team của bạn.
   - Không cần đổi gì khác.
5. **Chạy**: chọn iPhone của bạn làm đích, bấm **Run** (⌘R).
   - Nếu iPhone báo nhà phát triển chưa được tin cậy, vào *Cài đặt › Cài đặt chung › Quản lý VPN & Thiết bị*, chọn mục Apple Development của bạn, chọn **Tin cậy**.
   - Muốn chạy gần với bản phát hành (không gắn debugger, tối ưu Release), vào *Product › Scheme › Edit Scheme… › Run*, đặt *Build Configuration* là **Release**, bỏ chọn *Debug executable*, rồi Run. Sau đó mở app bằng biểu tượng trên màn hình chính.

**Nếu Xcode báo Bundle ID đã bị dùng.** Bundle ID `io.github.lahieuphong.DuoBrowse` chỉ đăng ký được nếu chưa ai giữ nó. Bản 06 không đổi Bundle ID.

- Nếu Team của bạn không đăng ký được ID này, chỉ đổi Bundle ID trong bản làm việc trên máy để cài thử, ví dụ thêm hậu tố `.personal`, và **không commit** thay đổi đó.
- App có Bundle ID khác là một app khác, với kho dữ liệu riêng. Nó không thấy dấu trang hay cặp của bản kia.

**Giới hạn của Personal Team.**

- App tự ký hết hạn sau 7 ngày. Khi đó cắm máy và Run lại; dữ liệu trong app vẫn còn.
- Personal Team không dùng được TestFlight hay App Store.

**Giữ dữ liệu khi cài lại.**

- Cài đè bằng Run với cùng Bundle ID thì giữ nguyên dữ liệu: UUID hai hồ sơ, đăng nhập, dấu trang, lịch sử, cặp, tỉ lệ.
- **Xóa app khỏi iPhone sẽ xóa toàn bộ dữ liệu.** Khi gặp lỗi ký, đừng xóa app để “sửa”.

## 3. Archive cục bộ

Cần: một Team đã chọn trong Signing & Capabilities, và máy Mac có chứng chỉ ký mà Xcode tự tạo. Để Validate và Distribute lên App Store Connect, Team phải thuộc Apple Developer Program (trả phí). Bản 06 không dùng `-allowProvisioningUpdates`; khi bạn archive trong Xcode, Xcode tự xin quyền nếu cần.

**Bằng Xcode**

1. Chọn đích *Any iOS Device (arm64)*.
2. Chọn *Product › Archive*.
3. Trong *Window › Organizer › Archives*, bấm **Validate App** trước, rồi **Distribute App** và chọn:
   - **TestFlight Internal Only**: chỉ người trong nhóm App Store Connect của bạn.
   - **App Store Connect**: TestFlight ngoài và App Store.
4. Lần đầu, Xcode hỏi thông tin để tạo bản ghi app trong App Store Connect nếu chưa có.

**Bằng dòng lệnh** (đặt `OUT` là một thư mục mới ngoài repo)

```bash
xcodebuild archive -project DuoBrowse.xcodeproj -scheme DuoBrowse -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$OUT/DuoBrowse-RC1.xcarchive"

# Kiểm tra archive vừa tạo
ls "$OUT/DuoBrowse-RC1.xcarchive/Products/Applications/DuoBrowse.app"
ls "$OUT/DuoBrowse-RC1.xcarchive/dSYMs"
codesign --verify --strict --verbose=2 "$OUT/DuoBrowse-RC1.xcarchive/Products/Applications/DuoBrowse.app"
codesign -d --entitlements - "$OUT/DuoBrowse-RC1.xcarchive/Products/Applications/DuoBrowse.app"
```

Phân biệt rõ các loại sản phẩm:

- **Build simulator** và **build iphoneos không ký** (`CODE_SIGNING_ALLOWED=NO`) chỉ dùng để kiểm tra biên dịch và nội dung gói. Chúng không cài được lên iPhone.
- **Archive ký phát triển** (Apple Development) cài được lên máy đã đăng ký trong Team, và ký lại được khi Distribute.
- Chỉ bản đã **tải lên và được App Store Connect xử lý** mới qua kiểm tra của Apple. Một tệp zip đổi đuôi thành `.ipa` không phải bản cài được.

Nếu chưa có Team, lệnh archive dừng ở bước ký với lỗi như ở mục 9 của [báo cáo RC1](DUOBROWSE-06-RELEASE.md). Đó là thiếu cấu hình, không phải lỗi mã.

## 4. Việc chủ sở hữu phải xác nhận trước khi tải lên

Các mục dưới đây cần quyết định hoặc dữ kiện của bạn; bản 06 không tự điền.

1. **Team, Bundle ID và tên app**
   - Team trả phí sở hữu `io.github.lahieuphong.DuoBrowse`.
   - Tên “DuoBrowse” còn trống trên App Store.
   - Tên người bán (cá nhân hay pháp nhân) hiện trên trang App Store.
2. **Số build**
   - Mỗi lần tải lên cần số build mới (1, 2, 3…).
   - Version 1.0 giữ nguyên cho tới khi phát hành.
3. **Mã hóa (Export Compliance)**
   - App chỉ dùng HTTPS do hệ điều hành và WebKit cung cấp, không có thuật toán mã hóa riêng.
   - Bạn tự trả lời câu hỏi mã hóa khi tải lên. Nếu chắc chắn, bạn có thể thêm khóa `ITSAppUsesNonExemptEncryption`; bản 06 **không** thêm khóa này.
4. **App Privacy (Nhãn dinh dưỡng quyền riêng tư)**
   - Theo hướng dẫn của Apple, dữ liệu chỉ xử lý trên máy không phải là “thu thập”.
   - Lưu lượng web không phải khai báo khi app chỉ giúp người dùng duyệt web mở.
   - DuoBrowse không có máy chủ, không SDK, không phân tích. Câu trả lời dự kiến là **Data Not Collected**, nhưng **bạn phải tự xác nhận** dựa trên mục 9.
5. **Chính sách quyền riêng tư**
   - Cần **URL công khai** trong App Store Connect, và lối vào trong app.
   - Bản 06 đã có màn hình “Quyền riêng tư” đọc nội dung cục bộ trong menu Thêm, nhưng **chưa có URL công khai**.
   - Hãy đăng bản nháp ở mục 9 lên một trang bạn kiểm soát. Sau đó thêm liên kết vào màn hình đó trong một bản sau, trước khi nộp App Review.
6. **URL hỗ trợ**: bắt buộc trên App Store. Chưa có; bản nháp nội dung ở mục 10.
7. **Phân loại tuổi**: trả lời bảng câu hỏi mới trong App Store Connect (xem mục 11).
8. **Quyền nội dung**: app hiển thị nội dung website của bên thứ ba do người dùng tự mở; bạn xác nhận phần *Content Rights*.
9. **Ảnh màn hình App Store**
   - Cần bộ ảnh cho iPhone màn hình lớn nhất mà App Store Connect yêu cầu; iPhone 16 Pro Max thuộc nhóm 6,9 inch.
   - Ảnh QA trong báo cáo RC1 dùng trang thử nội bộ: **không dùng làm ảnh quảng bá**.
   - Hãy chụp lại bằng nội dung bạn có quyền sử dụng (ví dụ trang của chính bạn), không có dữ liệu cá nhân.
10. **iPad**: app chỉ khai báo iPhone. App Store có thể cho cài app iPhone trên iPad ở chế độ tương thích; nếu muốn chặn, phải quyết định trong App Store Connect.

## 5. Ghi chú bản 1.0 (What’s New / mô tả bản đầu)

> DuoBrowse 1.0 — hai trình duyệt trong một màn hình iPhone.
> • Hai khung A và B, mỗi khung có đăng nhập, cookie, tab, dấu trang và lịch sử riêng.
> • Kéo thanh chia để đổi tỉ lệ 25–75%, đổi chỗ, phóng to một khung, xoay ngang thành trái–phải.
> • Cặp website: lưu hai trang cùng thứ tự và tỉ lệ, mở lại bằng một lần chạm.
> • Tab riêng tư cho từng khung, dữ liệu chỉ nằm trong bộ nhớ.
> • Lịch sử mặc định tắt. Không tài khoản, không quảng cáo, không theo dõi.

## 6. “What to Test” cho TestFlight

> Cảm ơn bạn thử DuoBrowse. Không cần tài khoản.
> 1. Mở hai trang khác nhau ở khung A (trên) và B (dưới). Cuộn và chạm cả hai: lần chạm đầu tiên vào khung nào cũng phải có tác dụng.
> 2. Kéo thanh chia giữa hai khung, thả gần giữa để căn 50/50. Thử Đổi chỗ, Phóng to và xoay ngang.
> 3. Gõ dở vào một ô nhập trên trang, rồi đổi tab, đổi bố cục: chữ đã gõ và vị trí đọc phải còn.
> 4. Menu ⋯ › Lưu cặp hiện tại, rồi mở lại cặp từ danh sách Cặp website.
> 5. Mở tab riêng tư (nút Các tab › Riêng tư). Vuốt lên vào trình chuyển app: nội dung phải bị che.
> 6. Menu ⋯ › Quyền riêng tư: đọc thử và báo nếu có điều không rõ.
> 7. Mở app, chạm ⋯ ngay: menu phải mở từ lần chạm đầu. Sau khi đi tới trang thứ hai trong một khung, vuốt từ mép trái của khung đó để quay lại: chỉ khung đó quay lại, thanh chia không bị kéo.
> Xin báo: trang không tải được, khung bị trắng, mất chữ đã gõ, app thoát, hoặc nóng máy bất thường.
> Đừng dùng tài khoản hay dữ liệu quan trọng trong bản thử.

## 7. Ghi chú cho App Review (Notes for Review)

Tiếng Việt:

> DuoBrowse là trình duyệt web dùng WebKit (WKWebView) với hai khung độc lập. Không cần tài khoản hay đăng nhập.
> Cách thử: mở app, hai khung A (trên) và B (dưới) hiện trang bắt đầu. Chạm một lối tắt (ví dụ Wikipedia) ở A và một lối tắt khác ở B, hoặc gõ địa chỉ vào ô địa chỉ của từng khung. Kéo tay nắm giữa hai khung để đổi tỉ lệ; menu ⋯ của mỗi khung có Đổi chỗ, Phóng to, Cặp website, Lưu cặp hiện tại và Quyền riêng tư. Nút Các tab mở danh sách tab thường và riêng tư của khung đó.
> App không thu thập dữ liệu, không có máy chủ riêng, chỉ kết nối mạng khi người dùng mở trang. Từ khóa gõ vào ô địa chỉ được gửi tới Google Tìm kiếm khi người dùng bấm Đi.

English:

> DuoBrowse is a WebKit (WKWebView) web browser with two independent panes on one iPhone screen. No account or sign-in is required.
> To review: launch the app; panes A (top) and B (bottom) show a start page. Tap a shortcut in A and a different one in B, or type an address in each pane's address field. Drag the handle between the panes to change the ratio; each pane's ⋯ menu offers Swap, Maximize, Website pairs, Save current pair and Privacy. The tabs button lists that pane's normal and private tabs.
> The app collects no data and has no server of its own; it only connects when the user opens a page. Text typed in the address field that is not a web address is sent to Google Search when the user taps Go.

## 8. Mô tả ngắn trên App Store (dự thảo)

- **Phụ đề** (tối đa 30 ký tự): `Hai trình duyệt, một màn hình`
- **Mô tả**:

> DuoBrowse đặt hai trình duyệt cạnh nhau trên iPhone. Đọc tài liệu ở khung trên trong khi ghi chép ở khung dưới, so sánh hai trang, hay đăng nhập hai tài khoản cùng lúc: mỗi khung có cookie, tab, dấu trang và lịch sử riêng.
>
> • Kéo thanh chia để chọn tỉ lệ, đổi chỗ, phóng to một khung, xoay ngang để chia trái–phải.
> • Lưu cặp website yêu thích và mở lại cả hai bằng một lần chạm.
> • Tab riêng tư cho từng khung.
> • Hỗ trợ VoiceOver, chữ lớn, giao diện tối và Giảm chuyển động.
> • Không tài khoản, không quảng cáo, không theo dõi. Lịch sử mặc định tắt.

- **Từ khóa** (dự thảo): `trình duyệt,chia đôi,hai màn hình,song song,tab,riêng tư,web`

## 9. Dự thảo chính sách quyền riêng tư (để đăng lên URL công khai)

Thay các chỗ trong ngoặc vuông bằng thông tin thật của bạn trước khi đăng. Đừng đăng khi còn chỗ trống.

> **Chính sách quyền riêng tư của DuoBrowse**
> Cập nhật: [ngày đăng]. Nhà phát triển: [tên cá nhân hoặc tổ chức]. Liên hệ: [email hoặc trang liên hệ].
>
> **Tóm tắt.** DuoBrowse không thu thập dữ liệu cá nhân. App không có tài khoản, máy chủ riêng, quảng cáo, công cụ phân tích hay thư viện của bên thứ ba. Nhà phát triển không nhận được gì về việc bạn dùng app.
>
> **Dữ liệu chỉ lưu trên iPhone của bạn.**
> - Cookie và dữ liệu website của khung A và khung B, mỗi khung một kho riêng do WebKit quản lý.
> - Dấu trang, cặp website, thứ tự và tỉ lệ hai khung.
> - Lịch sử duyệt web chỉ khi bạn bật cho từng khung (mặc định tắt), tối đa 500 trang HTTPS. Địa chỉ có dấu hiệu chứa mã đăng nhập không được ghi.
> Dấu trang, lịch sử và cặp website không đồng bộ iCloud và không nằm trong bản sao lưu. Danh sách tab đang mở không được lưu.
>
> **Tab riêng tư.** Dùng kho dữ liệu tạm trong bộ nhớ, tách khỏi tab thường và khỏi khung kia. Kho này bị bỏ khi bạn đóng tab riêng tư cuối cùng của khung. Tab riêng tư không có dấu trang hay lịch sử. Đây không phải chế độ ẩn danh: website, nhà mạng hoặc người quản trị mạng vẫn có thể thấy bạn truy cập gì.
>
> **Kết nối mạng.** App chỉ kết nối khi bạn mở một trang. Website bạn mở nhận yêu cầu trực tiếp từ iPhone của bạn và áp dụng chính sách riêng của họ. Chữ bạn gõ vào ô địa chỉ mà không phải địa chỉ web được gửi tới Google Tìm kiếm khi bạn bấm Đi; Google xử lý theo chính sách của Google.
>
> **Chia sẻ.** Chia sẻ gửi địa chỉ trang tới ứng dụng bạn chọn. Mở liên kết bên ngoài mở địa chỉ đó bằng trình duyệt mặc định. Từ tab riêng tư, app luôn hỏi lại trước.
>
> **Quyền.** App không xin quyền vị trí, danh bạ hay chạy nền. Khi website xin dùng camera hoặc micro, app từ chối.
>
> **Xóa dữ liệu.** Menu ⋯ › Xóa dữ liệu khung A (hoặc B) xóa cookie, bộ nhớ đệm và lịch sử của khung đó; dấu trang, cặp và khung kia được giữ. Gỡ app sẽ xóa toàn bộ dữ liệu của app.
>
> **Trẻ em.** App không nhắm tới trẻ em và cho phép truy cập web không giới hạn.
>
> **Thay đổi.** Khi chính sách đổi, ngày cập nhật ở đầu trang sẽ đổi theo.

## 10. Mục hỗ trợ (dự thảo cho URL hỗ trợ)

> **Hỗ trợ DuoBrowse** — liên hệ: [email hoặc trang liên hệ của bạn]
> - *Hai khung có dùng chung đăng nhập không?* Không. Khung A và B có kho cookie riêng; tab riêng tư của mỗi khung lại có kho tạm riêng.
> - *Làm sao chia lại 50/50?* Chạm hai lần vào tay nắm giữa hai khung, hoặc menu ⋯ › Chia đều.
> - *Vì sao tab không còn sau khi tắt hẳn app?* DuoBrowse không lưu danh sách tab. Dùng Cặp website hoặc dấu trang để mở lại trang thường dùng.
> - *Một trang đăng nhập bằng Google không mở được?* Một số trang chặn trình duyệt nhúng. Dùng menu ⋯ › Mở liên kết bên ngoài.
> - *Xóa dữ liệu của một khung?* Menu ⋯ › Xóa dữ liệu khung A (hoặc B).
> - *Báo lỗi*: ghi kiểu iPhone, phiên bản iOS, phiên bản app (xem trong TestFlight hoặc trang App Store của app) và các bước gây lỗi. Đừng gửi mật khẩu hay ảnh có dữ liệu cá nhân.

## 11. Phân loại tuổi cho trình duyệt web

Bảng câu hỏi trong App Store Connect đã được Apple cập nhật; hãy trả lời toàn bộ theo nội dung thật. Những điểm liên quan tới DuoBrowse:

- **Truy cập web không giới hạn (Unrestricted Web Access).** DuoBrowse mở được bất kỳ trang HTTPS nào và không có bộ lọc nội dung. Câu trả lời trung thực là **Có**. Mức tuổi do App Store Connect tính từ toàn bộ câu trả lời, và thường cao vì mục này; bản 06 không tự chọn mức tuổi.
- Nội dung do người dùng tạo, trò chuyện, quảng cáo, mua trong app: app không có các tính năng này, nhưng hãy đọc kỹ từng câu.
- Kiểm soát của phụ huynh hay xác minh tuổi: app không có.

## 12. Kế hoạch quay lại bản ổn định

- **Mốc ổn định.** Mỗi bản phát hành phải ứng với một commit đã kiểm thử. RC1 là commit chứa báo cáo 06; bản trước đó là `426755e` (bản 05). Khi phát hành thật, hãy tự đặt tag cho commit đó; bản 06 không tạo tag.
- **TestFlight.** Bản beta lỗi có thể được cho hết hạn trong App Store Connect. Tester quay về bản trước bằng cách cài lại bản cũ trong TestFlight, nếu bản đó còn hạn (build TestFlight có hạn 90 ngày).
- **App Store.** App Store **không cho người dùng hạ phiên bản trực tiếp**. Muốn quay lại, dựng lại mã của commit ổn định với **số build mới cao hơn** rồi nộp như một bản cập nhật. Có thể tạm dừng phát hành theo giai đoạn (phased release) nếu đang dùng.
- **Bảo toàn dữ liệu.**
  - Định dạng dữ liệu không đổi từ bản 03: `UserDefaults` có hai UUID, thứ tự và tỉ lệ; tệp JSON có số phiên bản cho dấu trang, lịch sử và cặp.
  - Bản 06 không đổi định dạng. Bản dựng lại từ commit cũ vẫn đọc được dữ liệu do bản 06 ghi.
  - Tệp do phiên bản mới hơn ghi được giữ nguyên và chuyển sang chỉ đọc, không bao giờ bị ghi đè.
  - Trên máy cá nhân, luôn **cài đè**, không gỡ app.
- Trước khi quay lại, chạy `scripts/qa06.sh upgrade --base <SHA mới> …` để kiểm tra cài đè từ bản đang dùng sang bản định đưa ra.
