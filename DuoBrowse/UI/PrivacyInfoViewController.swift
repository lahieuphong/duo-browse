import UIKit

/// Nội dung “Quyền riêng tư” hiển thị trong app. Văn bản nằm sẵn trong app, khớp với cách app thật sự
/// xử lý dữ liệu (README mục 6). Mở màn hình này không tải trang, không kết nối mạng và không ghi lịch sử.
enum PrivacyNotice {
    struct Section {
        let title: String
        let paragraphs: [String]
    }

    static let sections: [Section] = [
        Section(title: "Tóm tắt", paragraphs: [
            "DuoBrowse không có tài khoản, quảng cáo, công cụ phân tích hay thư viện của bên thứ ba. "
                + "App không gửi dữ liệu của bạn cho nhà phát triển.",
        ]),
        Section(title: "Khi nào app kết nối mạng", paragraphs: [
            "Chỉ khi bạn mở một trang: chạm lối tắt, mở cặp website, dấu trang, mục lịch sử hoặc bấm Đi. "
                + "Trang bắt đầu không tải gì từ mạng.",
            "Website bạn mở nhận yêu cầu của bạn như ở mọi trình duyệt và có thể lưu cookie trong kho dữ liệu "
                + "của khung đó.",
            "Chữ gõ vào ô địa chỉ không phải là địa chỉ web sẽ được gửi tới Google Tìm kiếm khi bạn bấm Đi.",
        ]),
        Section(title: "Lưu trên iPhone này", paragraphs: [
            "Khung A và khung B có kho cookie và dữ liệu website riêng.",
            "Dấu trang, cặp website, thứ tự và tỉ lệ hai khung được lưu để dùng lại.",
            "Lịch sử mặc định tắt. Khi bạn bật cho một khung, app ghi tối đa 500 trang HTTPS đã tải xong ở tab "
                + "thường của khung đó. Địa chỉ có dấu hiệu chứa mã đăng nhập không bao giờ được ghi.",
            "Dấu trang, lịch sử và cặp website không đồng bộ iCloud và không nằm trong bản sao lưu. Danh sách "
                + "tab đang mở không được lưu.",
        ]),
        Section(title: "Tab riêng tư", paragraphs: [
            "Mỗi khung có một kho dữ liệu tạm trong bộ nhớ cho tab riêng tư, tách khỏi tab thường và khỏi khung "
                + "kia. Đóng tab riêng tư cuối cùng của khung thì kho tạm đó bị bỏ.",
            "Tab riêng tư không có dấu trang hay lịch sử, và địa chỉ của nó không được ghi xuống máy. Khi còn "
                + "tab riêng tư mà bạn chuyển sang app khác, màn hình DuoBrowse được che lại.",
            "Đây không phải chế độ ẩn danh: website, nhà mạng hoặc người quản trị mạng vẫn có thể thấy bạn "
                + "truy cập gì.",
        ]),
        Section(title: "Chia sẻ và mở bên ngoài", paragraphs: [
            "Chia sẻ gửi địa chỉ trang tới ứng dụng bạn chọn. Mở liên kết bên ngoài mở địa chỉ đó bằng trình "
                + "duyệt mặc định của iPhone. Từ tab riêng tư, app luôn hỏi lại trước.",
        ]),
        Section(title: "Xóa dữ liệu", paragraphs: [
            "Menu Thêm › Xóa dữ liệu khung A (hoặc B) đóng mọi tab của khung đó và xóa cookie, bộ nhớ đệm, "
                + "lịch sử của khung đó. Dấu trang, cặp website và khung kia được giữ nguyên.",
            "Gỡ DuoBrowse khỏi iPhone sẽ xóa toàn bộ dữ liệu của app.",
        ]),
        Section(title: "Quyền trên iPhone", paragraphs: [
            "App không xin quyền vị trí hay danh bạ và không chạy ở nền. Khi website xin dùng camera hoặc micro, "
                + "app luôn từ chối.",
        ]),
    ]
}

/// Màn hình “Quyền riêng tư” mở từ menu Thêm của khung A hoặc B. Chỉ đọc, dùng được ở cả tab thường lẫn
/// tab riêng tư.
final class PrivacyInfoViewController: UITableViewController {
    init() {
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Quyền riêng tư"
        tableView.accessibilityIdentifier = "privacy"
        tableView.allowsSelection = false
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        let done = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.dismissSheet()
        })
        done.accessibilityIdentifier = "privacy.done"
        navigationItem.rightBarButtonItem = done
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        PrivacyNotice.sections.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        PrivacyNotice.sections[section].paragraphs.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        PrivacyNotice.sections[section].title
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var content = UIListContentConfiguration.cell()
        content.text = PrivacyNotice.sections[indexPath.section].paragraphs[indexPath.row]
        content.textProperties.numberOfLines = 0
        cell.contentConfiguration = content
        return cell
    }
}
