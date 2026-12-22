import UIKit

/// Nơi màn hình chính cung cấp bối cảnh cho danh sách và trình sửa cặp website.
@MainActor
protocol PairNavigator: AnyObject {
    /// Lý do không dùng cặp lúc này (một khung đang ở tab riêng tư, đang xóa dữ liệu, hồ sơ đã đổi), hoặc `nil`.
    func pairContextProblem() -> String?
    /// Hai khung có đủ điều kiện lưu cặp không; chỉ đọc, dùng để hiển thị.
    func pairCaptureStatus() -> PairCapture.Outcome
    /// Hai địa chỉ của tab thường đang chọn và bố cục đã chốt, đọc cùng một thời điểm. Nếu đang kéo thanh chia,
    /// lượt kéo bị hủy trước để chỉ lấy bố cục đã chốt.
    func capturePair() -> (urls: PairCapture.Outcome, layout: LayoutSettings)
    func bookmarks(for id: SessionID) -> [Bookmark]
    /// Đóng các bảng đang mở rồi mở cặp.
    func openPair(_ id: UUID)
}

/// Danh sách cặp website dùng chung cho cả khung A và B: tìm theo tên (có hoặc không dấu) và tên miền,
/// chạm để mở, nút riêng để sửa, ghim/bỏ ghim, xóa có xác nhận. Xóa cặp không đóng tab nào.
final class PairListViewController: UITableViewController, UISearchResultsUpdating {
    private enum TopRow {
        case status(LibraryStatus.Notice)
        case saveCurrent
        case create
    }

    private let library: PairLibrary
    private let classifier: AddressClassifier
    private weak var navigator: (any PairNavigator)?
    private var topRows: [TopRow] = []
    private var rows: [WebsitePair] = []
    private var query = ""
    private let emptyLabel = UILabel()
    /// Lời nhắc khi không có cặp nằm ở chân phần danh sách, ngay dưới hai hàng thao tác. Đặt làm nền của bảng
    /// thì nhãn luôn ở giữa bảng và đè lên hàng “Tạo cặp” khi trang tính ở nửa màn hình (thấy trên simulator
    /// iOS 26.3).
    private let emptyFooter = UITableViewHeaderFooterView(reuseIdentifier: nil)
    private var showsEmptyMessage = false

    init(library: PairLibrary, classifier: AddressClassifier, navigator: any PairNavigator) {
        self.library = library
        self.classifier = classifier
        self.navigator = navigator
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Cặp website"
        tableView.accessibilityIdentifier = "pairs"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.register(PairCell.self, forCellReuseIdentifier: PairCell.reuseIdentifier)
        let done = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.dismissSheet()
        })
        done.accessibilityIdentifier = "pairs.done"
        navigationItem.rightBarButtonItem = done
        installSearch(placeholder: "Tìm theo tên hoặc tên miền", identifier: "pairs.search", updater: self)

        emptyLabel.font = .preferredFont(forTextStyle: .subheadline)
        emptyLabel.adjustsFontForContentSizeCategory = true
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.accessibilityIdentifier = "pairs.empty"
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyFooter.contentView.addSubview(emptyLabel)
        let margins = emptyFooter.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            emptyLabel.topAnchor.constraint(equalTo: margins.topAnchor, constant: 8),
            emptyLabel.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            emptyLabel.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
        ])

        // Kiểu selector: NotificationCenter tự gỡ khi màn hình được giải phóng.
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(dataDidChange), name: PairLibrary.didChangeNotification,
                           object: library)
        center.addObserver(self, selector: #selector(tabsDidChange), name: PaneTabs.didChangeNotification, object: nil)
        reload()
    }

    @objc private func dataDidChange() {
        reload()
    }

    /// Tab đổi chỉ ảnh hưởng hàng “Lưu cặp hiện tại” (có lưu được hai trang đang mở không).
    @objc private func tabsDidChange() {
        guard let row = topRows.firstIndex(where: { if case .saveCurrent = $0 { true } else { false } }) else { return }
        tableView.reloadRows(at: [IndexPath(row: row, section: 0)], with: .none)
    }

    func updateSearchResults(for searchController: UISearchController) {
        query = searchController.searchBar.text ?? ""
        reload()
    }

    private func reload() {
        PerfProbe.count(.pairListReload)
        rows = library.pairs.search(query)
        topRows = []
        if let notice = notice() { topRows.append(.status(notice)) }
        if library.health.allowsWriting { topRows += [.saveCurrent, .create] }
        showsEmptyMessage = rows.isEmpty && library.health == .ready
        if showsEmptyMessage {
            emptyLabel.text = query.isEmpty
                ? "Chưa có cặp website nào.\nMở hai trang rồi chọn Lưu cặp hiện tại, hoặc chọn Tạo cặp để nhập tay."
                : "Không có cặp khớp “\(query)”."
        }
        tableView.reloadData()
    }

    private func notice() -> LibraryStatus.Notice? {
        switch library.health {
        case .loading:
            return LibraryStatus.Notice(message: "Đang đọc cặp website…", actions: [])
        case .unreadable(let error):
            let retry = UIAction(title: "Thử đọc lại") { [weak library] _ in
                guard let library else { return }
                Task { await library.reload() }
            }
            let startOver = UIAction(title: "Bắt đầu danh sách mới…") { [weak self] _ in self?.confirmStartOver() }
            return LibraryStatus.Notice(
                message: "Không đọc được cặp website đã lưu: \(error.userMessage) Tệp cũ được giữ nguyên, không bị ghi đè.",
                actions: [retry, startOver]
            )
        case .writeFailed(let error):
            return LibraryStatus.Notice(
                message: "Thay đổi gần nhất chưa được lưu: \(error.userMessage) Hãy làm lại thao tác đó.", actions: []
            )
        case .ready:
            guard library.skippedCount > 0 else { return nil }
            return LibraryStatus.Notice(
                message: "Có \(library.skippedCount) cặp không hợp lệ (địa chỉ hoặc tỉ lệ sai) nên không hiện và "
                    + "không mở được. Chúng vẫn được giữ nguyên trong tệp.",
                actions: []
            )
        }
    }

    private func confirmStartOver() {
        let alert = UIAlertController(
            title: "Bắt đầu danh sách cặp mới?",
            message: "Tệp không đọc được sẽ được đổi tên và giữ lại trong thư mục của app; danh sách mới bắt đầu trống.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        alert.addAction(UIAlertAction(title: "Bắt đầu mới", style: .destructive) { [weak self] _ in
            guard let library = self?.library else { return }
            Task { [weak self] in
                guard await library.startOver() == false else { return }
                self?.showFailure("Không đổi tên được tệp cũ. Danh sách được giữ ở trạng thái chỉ đọc.")
            }
        })
        presentOnTop(alert)
    }

    // MARK: Thao tác

    private func presentEditor(_ editor: PairEditorViewController) {
        presentOnTop(UINavigationController(rootViewController: editor))
    }

    private func saveCurrent() {
        guard let navigator else { return }
        let capture = navigator.capturePair()
        guard case .ready(let urls) = capture.urls, let urlA = urls[.a], let urlB = urls[.b] else { return }
        let layout = capture.layout
        presentEditor(PairEditorViewController(
            library: library, classifier: classifier, navigator: navigator, purpose: .saveCurrent,
            values: .init(name: "", urlA: urlA.absoluteString, urlB: urlB.absoluteString, layout: layout)
        ))
    }

    private func create() {
        guard let navigator else { return }
        presentEditor(PairEditorViewController(
            library: library, classifier: classifier, navigator: navigator, purpose: .create,
            values: .init(name: "", urlA: "", urlB: "", layout: .initial)
        ))
    }

    private func edit(_ pair: WebsitePair) {
        guard let navigator else { return }
        presentEditor(PairEditorViewController(
            library: library, classifier: classifier, navigator: navigator, purpose: .edit(pair.id),
            values: .init(name: pair.name, urlA: pair.urlA.absoluteString, urlB: pair.urlB.absoluteString,
                          layout: pair.layout)
        ))
    }

    private func setPinned(_ isPinned: Bool, _ pair: WebsitePair) {
        Task { [weak self, library] in
            switch await library.setPinned(isPinned, id: pair.id) {
            case .success:
                UIAccessibility.post(notification: .announcement,
                                     argument: isPinned ? "Đã ghim cặp \(pair.name)" : "Đã bỏ ghim cặp \(pair.name)")
            case .failure(let error):
                self?.showFailure(error.message)
            }
        }
    }

    private func confirmDelete(_ pair: WebsitePair) {
        let alert = UIAlertController(
            title: "Xóa cặp “\(pair.name)”?",
            message: "Chỉ xóa cặp đã lưu. Các tab đang mở, dấu trang, lịch sử và dữ liệu đăng nhập không đổi.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        alert.addAction(UIAlertAction(title: "Xóa cặp", style: .destructive) { [weak self, library] _ in
            Task { [weak self] in
                switch await library.remove(id: pair.id) {
                case .success:
                    UIAccessibility.post(notification: .announcement, argument: "Đã xóa cặp \(pair.name)")
                case .failure(let error):
                    self?.showFailure(error.message)
                }
            }
        })
        presentOnTop(alert)
    }

    private func showFailure(_ message: String) {
        let alert = UIAlertController(title: "Chưa làm được", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        presentOnTop(alert)
    }

    private func actions(for pair: WebsitePair) -> [UIAction] {
        [
            UIAction(title: "Sửa", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.edit(pair) },
            UIAction(title: pair.isPinned ? "Bỏ ghim" : "Ghim", image: UIImage(systemName: pair.isPinned ? "pin.slash" : "pin")) {
                [weak self] _ in self?.setPinned(!pair.isPinned, pair)
            },
            UIAction(title: "Xóa…", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.confirmDelete(pair)
            },
        ]
    }

    // MARK: UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? topRows.count : rows.count
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1, !rows.isEmpty else { return nil }
        return "Cặp ghim nằm trước. Mở cặp dùng hồ sơ A/B hiện có: không sao chép đăng nhập, cookie hay nội dung trang."
    }

    override func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        section == 1 && showsEmptyMessage ? emptyFooter : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 1 {
            let pair = rows[indexPath.row]
            // swiftlint:disable:next force_cast
            let cell = tableView.dequeueReusableCell(withIdentifier: PairCell.reuseIdentifier, for: indexPath) as! PairCell
            let actions = actions(for: pair)
            cell.configure(with: pair, index: indexPath.row + 1, menu: UIMenu(children: actions))
            cell.accessibilityCustomActions = actions.map { action in
                UIAccessibilityCustomAction(name: action.title) { _ in
                    action.performWithSender(nil, target: nil)
                    return true
                }
            }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        cell.accessoryView = nil
        cell.accessibilityCustomActions = nil
        cell.accessibilityTraits = .button
        var content = UIListContentConfiguration.subtitleCell()
        switch topRows[indexPath.row] {
        case .status(let notice):
            LibraryStatus.configure(cell, with: notice, identifier: "pairs.status")
            return cell
        case .saveCurrent:
            content.text = "Lưu cặp hiện tại"
            content.image = UIImage(systemName: "square.and.arrow.down.on.square")
            cell.accessibilityIdentifier = "pairs.saveCurrent"
            let problems = navigator?.pairCaptureStatus().problemMessages ?? []
            if !problems.isEmpty {
                content.secondaryText = (problems + ["Vẫn có thể chọn Tạo cặp để nhập tay."]).joined(separator: "\n")
                content.secondaryTextProperties.color = .secondaryLabel
                content.textProperties.color = .secondaryLabel
                content.imageProperties.tintColor = .secondaryLabel
                cell.accessibilityTraits = [.button, .notEnabled]
            } else {
                content.secondaryText = "Hai trang đang mở và bố cục hiện tại"
            }
        case .create:
            content.text = "Tạo cặp"
            content.secondaryText = "Nhập hai địa chỉ HTTPS hoặc chọn từ dấu trang"
            content.image = UIImage(systemName: "plus.rectangle.on.rectangle")
            cell.accessibilityIdentifier = "pairs.create"
        }
        content.secondaryTextProperties.numberOfLines = 0
        cell.contentConfiguration = content
        cell.selectionStyle = .default
        return cell
    }

    // MARK: UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 1 {
            guard rows.indices.contains(indexPath.row) else { return }
            navigator?.openPair(rows[indexPath.row].id)
            return
        }
        guard topRows.indices.contains(indexPath.row) else { return }
        switch topRows[indexPath.row] {
        case .status: break
        case .saveCurrent: saveCurrent()
        case .create: create()
        }
    }

    override func tableView(
        _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard indexPath.section == 1, rows.indices.contains(indexPath.row) else { return nil }
        let pair = rows[indexPath.row]
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            UIMenu(children: self?.actions(for: pair) ?? [])
        })
    }

    override func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard indexPath.section == 1, rows.indices.contains(indexPath.row) else { return nil }
        let pair = rows[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: "Xóa") { [weak self] _, _, done in
            self?.confirmDelete(pair)
            done(false)
        }
        let configuration = UISwipeActionsConfiguration(actions: [delete])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }
}
