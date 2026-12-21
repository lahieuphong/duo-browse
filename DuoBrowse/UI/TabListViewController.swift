import UIKit

/// Danh sách tab của một khung: nhóm Thường/Riêng tư, dấu chọn ở tab đang xem, tiêu đề ngắn và
/// host thật, nút đóng từng tab, “+” và đóng tất cả trong nhóm (có xác nhận). Không có ảnh thu nhỏ
/// và không tạo web view cho từng hàng.
///
/// Màn hình gắn với đúng một khung (`PaneTabs` của hồ sơ đó); mọi thao tác kiểm tra lại tab còn tồn tại.
final class TabListViewController: UITableViewController {
    private let tabs: PaneTabs
    /// Nhóm đang liệt kê; có thể là Riêng tư khi nhóm đó còn trống (để mời tạo tab đầu tiên).
    private var listedGroup: TabGroup
    private var rows: [BrowserSession] = []
    private let groupControl: UISegmentedControl
    private let emptyView = UIView()

    init(tabs: PaneTabs) {
        self.tabs = tabs
        listedGroup = tabs.currentGroup
        groupControl = UISegmentedControl(items: TabGroup.allCases.map(\.title))
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    private var paneLabel: String { tabs.pane.label }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Các tab · Khung \(paneLabel)"
        tableView.accessibilityIdentifier = "tabList.\(tabs.pane.rawValue)"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "tab")

        groupControl.accessibilityIdentifier = "tabs.group.\(tabs.pane.rawValue)"
        groupControl.addAction(UIAction { [weak self] _ in self?.groupChanged() }, for: .valueChanged)
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 52))
        groupControl.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(groupControl)
        NSLayoutConstraint.activate([
            groupControl.leadingAnchor.constraint(equalTo: header.layoutMarginsGuide.leadingAnchor),
            groupControl.trailingAnchor.constraint(equalTo: header.layoutMarginsGuide.trailingAnchor),
            groupControl.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])
        tableView.tableHeaderView = header

        let done = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        done.accessibilityIdentifier = "tabs.done.\(tabs.pane.rawValue)"
        navigationItem.rightBarButtonItem = done

        let add = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in self?.addTab() })
        add.accessibilityIdentifier = "tabs.new.\(tabs.pane.rawValue)"
        let closeAll = UIBarButtonItem(title: "Đóng tất cả", primaryAction: UIAction { [weak self] _ in
            self?.confirmCloseAll()
        })
        closeAll.accessibilityIdentifier = "tabs.closeAll.\(tabs.pane.rawValue)"
        toolbarItems = [closeAll, .flexibleSpace(), add]

        configureEmptyView()
        // Kiểu selector: NotificationCenter tự gỡ khi màn hình được giải phóng.
        NotificationCenter.default.addObserver(
            self, selector: #selector(dataDidChange), name: PaneTabs.didChangeNotification, object: tabs
        )
        reload()
    }

    @objc private func dataDidChange() {
        reload()
    }

    // MARK: Dữ liệu

    private func reload() {
        PerfProbe.count(.tabListReload)
        // Đóng tab riêng tư cuối cùng: danh sách vẫn ở nhóm Riêng tư để thấy trạng thái trống.
        rows = tabs.sessions(in: listedGroup)
        groupControl.selectedSegmentIndex = listedGroup == .normal ? 0 : 1
        for group in TabGroup.allCases {
            let count = tabs.count(in: group)
            groupControl.setTitle(count > 0 ? "\(group.title) (\(count))" : group.title,
                                  forSegmentAt: group == .normal ? 0 : 1)
        }
        toolbarItems?.first?.isEnabled = !rows.isEmpty && !tabs.isClearingData
        toolbarItems?.last?.isEnabled = !tabs.isClearingData
        tableView.backgroundView = rows.isEmpty ? emptyView : nil
        tableView.reloadData()
    }

    private func groupChanged() {
        listedGroup = groupControl.selectedSegmentIndex == 0 ? .normal : .private
        // Đổi nhóm khôi phục lựa chọn gần nhất của nhóm đó; nhóm riêng tư trống chỉ hiện lời mời.
        tabs.show(listedGroup)
        reload()
        UIAccessibility.post(notification: .layoutChanged, argument: tableView)
    }

    // MARK: Thao tác

    private func addTab() {
        guard !tabs.isClearingData else { return }
        tabs.newTab(in: listedGroup)
        dismiss(animated: true)
    }

    private func select(_ session: BrowserSession) {
        guard tabs.session(for: session.tabID) === session else { return }
        tabs.select(session.tabID)
        dismiss(animated: true)
    }

    private func close(_ session: BrowserSession) {
        guard tabs.session(for: session.tabID) === session else { return }
        tabs.close(session.tabID)
    }

    private func confirmCloseAll() {
        let group = listedGroup
        let count = tabs.count(in: group)
        guard count > 0 else { return }
        let kind = group == .normal ? "thường" : "riêng tư"
        let message = group == .normal
            ? "Khung \(paneLabel) sẽ còn một tab trống. Tab riêng tư và khung \(tabs.pane.other.label) không bị ảnh hưởng."
            : "Phiên riêng tư của khung \(paneLabel) kết thúc, cookie tạm của nó bị bỏ. Tab thường không bị ảnh hưởng."
        let alert = UIAlertController(title: "Đóng \(count) tab \(kind) của khung \(paneLabel)?", message: message,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        alert.addAction(UIAlertAction(title: "Đóng \(count) tab", style: .destructive) { [tabs] _ in
            // Chỉ đóng đúng nhóm đã xác nhận của đúng khung này.
            guard !tabs.isClearingData else { return }
            tabs.closeAll(in: group)
        })
        present(alert, animated: true)
    }

    private func configureEmptyView() {
        let title = UILabel()
        title.text = "Chưa có tab riêng tư"
        title.font = .preferredFont(forTextStyle: .headline)
        title.adjustsFontForContentSizeCategory = true
        title.textAlignment = .center

        let message = UILabel()
        message.text = "Tab riêng tư của khung \(paneLabel) dùng kho dữ liệu tạm trong bộ nhớ, tách khỏi khung "
            + "\(tabs.pane.other.label). Không lưu lịch sử hay dấu trang. Đây không phải chế độ ẩn danh."
        message.font = .preferredFont(forTextStyle: .subheadline)
        message.adjustsFontForContentSizeCategory = true
        message.textColor = .secondaryLabel
        message.numberOfLines = 0
        message.textAlignment = .center

        var configuration = UIButton.Configuration.filled()
        configuration.title = "Mở tab riêng tư đầu tiên"
        configuration.image = UIImage(systemName: "eye.slash")
        configuration.imagePadding = Design.Spacing.s
        configuration.baseBackgroundColor = Design.Palette.privateAccent
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            guard let self, !tabs.isClearingData else { return }
            tabs.newTab(in: .private)
            dismiss(animated: true)
        })
        button.accessibilityIdentifier = "tabs.newPrivate.\(tabs.pane.rawValue)"

        let stack = UIStackView(arrangedSubviews: [title, message, button])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Design.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.accessibilityIdentifier = "tabs.empty.\(tabs.pane.rawValue)"
        emptyView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: emptyView.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: emptyView.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: emptyView.trailingAnchor, constant: -32),
        ])
    }

    // MARK: UITableViewDataSource

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard listedGroup == .private, !rows.isEmpty else { return nil }
        return "Tab riêng tư dùng chung một kho dữ liệu tạm của khung \(paneLabel), chỉ nằm trong bộ nhớ. "
            + "Chuyển sang Thường vẫn giữ nhóm riêng tư cho tới khi bạn đóng tab riêng tư cuối cùng. "
            + "Trang web, nhà mạng hoặc quản trị mạng vẫn có thể thấy bạn truy cập gì."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "tab", for: indexPath)
        let session = rows[indexPath.row]
        let summary = tabs.summary(for: session)
        let isSelected = tabs.collection.selection(in: listedGroup) == session.tabID

        var content = UIListContentConfiguration.subtitleCell()
        content.text = summary.title
        content.textProperties.numberOfLines = 1
        content.secondaryText = summary.detail
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 1
        content.image = UIImage(systemName: isSelected ? "checkmark.circle.fill" : "circle")
        content.imageProperties.tintColor = isSelected
            ? (session.isPrivate ? Design.Palette.privateAccent : Design.Palette.accent) : .tertiaryLabel
        cell.contentConfiguration = content

        let closeButton = UIButton(configuration: .plain(), primaryAction: UIAction { [weak self, weak session] _ in
            if let session { self?.close(session) }
        })
        closeButton.configuration?.image = UIImage(systemName: "xmark")
        closeButton.configuration?.baseForegroundColor = .secondaryLabel
        closeButton.frame = CGRect(x: 0, y: 0, width: Design.Metrics.touchTarget, height: Design.Metrics.touchTarget)
        closeButton.accessibilityLabel = "Đóng tab \(summary.title)"
        closeButton.accessibilityIdentifier = "tab.close.\(tabs.pane.rawValue).\(indexPath.row + 1)"
        cell.accessoryView = closeButton

        let position = "Tab \(indexPath.row + 1) trên \(rows.count)"
        cell.accessibilityLabel = "\(summary.title), \(summary.detail)"
        cell.accessibilityValue = isSelected ? "\(position), đang xem" : position
        cell.accessibilityTraits = isSelected ? [.button, .selected] : .button
        cell.accessibilityIdentifier = "tab.row.\(tabs.pane.rawValue).\(indexPath.row + 1)"
        cell.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Đóng tab") { [weak self, weak session] _ in
                guard let self, let session else { return false }
                close(session)
                return true
            },
        ]
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard rows.indices.contains(indexPath.row) else { return }
        select(rows[indexPath.row])
    }

    override func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard rows.indices.contains(indexPath.row) else { return nil }
        let session = rows[indexPath.row]
        let close = UIContextualAction(style: .destructive, title: "Đóng") { [weak self, weak session] _, _, done in
            if let session { self?.close(session) }
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [close])
    }
}
