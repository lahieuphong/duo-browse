import UIKit

/// Lịch sử duyệt web của một hồ sơ (khung A hoặc B), tách khỏi Quay lại/Tiến.
///
/// Mặc định tắt: màn hình giải thích và có nút bật riêng cho khung này; có thể tắt lại. Tắt và xóa là
/// hai thao tác riêng. Mới nhất trước, nhóm Hôm nay/Hôm qua/ngày cụ thể, tìm kiếm, xóa từng mục
/// (vuốt rồi bấm Xóa) hoặc xóa tất cả (có xác nhận).
final class HistoryListViewController: UITableViewController, UISearchResultsUpdating {
    private enum Row {
        case recording
        case toggle
        case status(LibraryStatus.Notice)
    }

    private let pane: SessionID
    private let library: ProfileLibrary
    private weak var navigator: (any LibraryNavigator)?
    private var topRows: [Row] = []
    private var sections: [HistoryLog.Section] = []
    private var query = ""
    private lazy var clearItem: UIBarButtonItem = {
        let item = UIBarButtonItem(title: "Xóa lịch sử…", primaryAction: UIAction { [weak self] _ in
            self?.confirmClear()
        })
        item.accessibilityIdentifier = "history.clear.\(pane.rawValue)"
        return item
    }()

    init(pane: SessionID, library: ProfileLibrary, navigator: any LibraryNavigator) {
        self.pane = pane
        self.library = library
        self.navigator = navigator
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Lịch sử · Khung \(pane.label)"
        tableView.accessibilityIdentifier = "history.\(pane.rawValue)"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        let done = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.dismissSheet()
        })
        done.accessibilityIdentifier = "history.done.\(pane.rawValue)"
        navigationItem.rightBarButtonItem = done
        toolbarItems = [.flexibleSpace(), clearItem]
        installSearch(placeholder: "Tìm theo tên hoặc tên miền", identifier: "history.search.\(pane.rawValue)",
                      updater: self)

        // Kiểu selector: NotificationCenter tự gỡ khi màn hình được giải phóng.
        NotificationCenter.default.addObserver(
            self, selector: #selector(dataDidChange), name: ProfileLibrary.didChangeNotification, object: library
        )
        reload()
    }

    @objc private func dataDidChange() {
        reload()
    }

    func updateSearchResults(for searchController: UISearchController) {
        query = searchController.searchBar.text ?? ""
        reload()
    }

    private func reload() {
        PerfProbe.count(.historyListReload)
        topRows = []
        if let notice = LibraryStatus.notice(for: library.historyHealth, part: .history, library: library, presenter: self) {
            topRows.append(.status(notice))
        }
        if library.historyHealth.allowsWriting { topRows.insert(contentsOf: [.recording, .toggle], at: 0) }
        sections = HistoryLog.sections(for: library.history.search(query))
        let isLoading = if case .loading = library.historyHealth { true } else { false }
        clearItem.isEnabled = !isLoading && (!library.history.entries.isEmpty || !library.historyHealth.allowsWriting)
        tableView.reloadData()
    }

    // MARK: Thao tác

    private func setRecording(_ isOn: Bool) {
        library.setHistoryRecording(isOn)
        UIAccessibility.post(
            notification: .announcement,
            argument: isOn ? "Đã bật lưu lịch sử cho khung \(pane.label)" : "Đã tắt lưu lịch sử cho khung \(pane.label)"
        )
    }

    private func open(_ entry: HistoryEntry, inNewTab: Bool) {
        navigator?.openFromLibrary(entry.url, inNewTab: inNewTab, pane: pane, profileID: library.profileID)
        dismissSheet()
    }

    private func delete(_ entry: HistoryEntry) {
        library.removeHistoryEntry(id: entry.id)
    }

    private func confirmClear() {
        let alert = UIAlertController(
            title: "Xóa toàn bộ lịch sử khung \(pane.label)?",
            message: "Chỉ xóa danh sách lịch sử của khung \(pane.label). Không đăng xuất trang web, không xóa dấu "
                + "trang, không đổi Quay lại/Tiến của các tab và không đổi tùy chọn bật/tắt lưu lịch sử.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        alert.addAction(UIAlertAction(title: "Xóa lịch sử", style: .destructive) { [weak self] _ in
            self?.clearHistory()
        })
        presentOnTop(alert)
    }

    private func clearHistory() {
        Task { [weak self, library, pane] in
            let cleared = await library.clearHistory()
            guard let self else { return }
            if cleared {
                UIAccessibility.post(notification: .announcement, argument: "Đã xóa lịch sử khung \(pane.label)")
                return
            }
            let failure = UIAlertController(
                title: "Chưa xóa xong lịch sử",
                message: "Danh sách đã trống trong app nhưng chưa ghi được xuống máy. Thử lại?",
                preferredStyle: .alert
            )
            failure.addAction(UIAlertAction(title: "Để sau", style: .cancel))
            failure.addAction(UIAlertAction(title: "Thử lại", style: .default) { [weak self] _ in self?.clearHistory() })
            presentOnTop(failure)
        }
    }

    // MARK: UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { 1 + sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? topRows.count : sections[section - 1].entries.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? nil : sections[section - 1].title
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 0, sections.isEmpty, library.history.isRecording else { return nil }
        return query.isEmpty ? "Chưa có mục nào." : "Không có mục khớp “\(query)”."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        cell.accessoryView = nil
        cell.accessibilityCustomActions = nil
        cell.accessibilityHint = nil
        cell.accessibilityTraits = .none
        cell.selectionStyle = .default
        if indexPath.section == 0 {
            switch topRows[indexPath.row] {
            case .recording:
                configureRecordingCell(cell)
            case .toggle:
                configureToggleCell(cell)
            case .status(let notice):
                LibraryStatus.configure(cell, with: notice, identifier: "history.status.\(pane.rawValue)")
            }
            return cell
        }
        let section = indexPath.section - 1
        let entry = sections[section].entries[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        let title = entry.title ?? entry.host
        content.text = title
        content.textProperties.numberOfLines = 2
        content.secondaryText = entry.host + " · " + entry.visited.formatted(date: .omitted, time: .shortened)
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
        let position = sections[..<section].reduce(0) { $0 + $1.entries.count } + indexPath.row + 1
        cell.accessibilityIdentifier = "history.row.\(pane.rawValue).\(position)"
        cell.accessibilityLabel = "\(title), \(entry.host)"
        cell.accessibilityHint = "Mở trong tab hiện tại của khung \(pane.label)"
        cell.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Mở trong tab mới") { [weak self] _ in
                self?.open(entry, inNewTab: true)
                return true
            },
            UIAccessibilityCustomAction(name: "Xóa mục này") { [weak self] _ in
                self?.delete(entry)
                return true
            },
        ]
        return cell
    }

    private func configureRecordingCell(_ cell: UITableViewCell) {
        let isOn = library.history.isRecording
        var content = UIListContentConfiguration.subtitleCell()
        content.text = isOn ? "Đang lưu lịch sử cho khung \(pane.label)" : "Lịch sử của khung \(pane.label) đang tắt"
        content.textProperties.font = .preferredFont(forTextStyle: .headline)
        content.secondaryText = isOn
            ? "Chỉ lưu trang HTTPS mở xong trong tab thường của khung \(pane.label), tối đa 500 mục, trên máy này. "
                + "Tắt sẽ ngừng ghi nhưng giữ các mục đã có; muốn bỏ chúng hãy chọn Xóa lịch sử."
            : "Khi bật, DuoBrowse lưu trên máy này địa chỉ và tiêu đề các trang HTTPS mở xong trong tab thường của "
                + "khung \(pane.label). Không lưu tab riêng tư, trang gửi biểu mẫu, trang lỗi và địa chỉ trông như chứa "
                + "mã đăng nhập. Những trang đã mở trước khi bật không được thêm vào."
        content.secondaryTextProperties.numberOfLines = 0
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = UIImage(systemName: isOn ? "clock.arrow.circlepath" : "clock.badge.xmark")
        cell.contentConfiguration = content
        cell.selectionStyle = .none
        cell.accessibilityIdentifier = "history.recording.\(pane.rawValue)"
    }

    private func configureToggleCell(_ cell: UITableViewCell) {
        let isOn = library.history.isRecording
        var content = UIListContentConfiguration.cell()
        content.text = isOn ? "Tắt lưu lịch sử cho khung \(pane.label)" : "Bật lưu lịch sử cho khung \(pane.label)"
        content.textProperties.color = isOn ? .systemRed : Design.Palette.accent
        content.textProperties.alignment = .center
        cell.contentConfiguration = content
        cell.accessibilityTraits = .button
        cell.accessibilityIdentifier = isOn ? "history.disable.\(pane.rawValue)" : "history.enable.\(pane.rawValue)"
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section > 0 else {
            if case .toggle = topRows[indexPath.row] { setRecording(!library.history.isRecording) }
            return
        }
        open(sections[indexPath.section - 1].entries[indexPath.row], inNewTab: false)
    }

    override func tableView(
        _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard indexPath.section > 0 else { return nil }
        let entry = sections[indexPath.section - 1].entries[indexPath.row]
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Mở trong tab mới", image: UIImage(systemName: "plus.square.on.square")) { _ in
                    self?.open(entry, inNewTab: true)
                },
                UIAction(title: "Xóa mục này", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                    self?.delete(entry)
                },
            ])
        })
    }

    override func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard indexPath.section > 0 else { return nil }
        let entry = sections[indexPath.section - 1].entries[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: "Xóa") { [weak self] _, _, done in
            self?.delete(entry)
            done(true)
        }
        let configuration = UISwipeActionsConfiguration(actions: [delete])
        // Xóa một mục cần hai bước (vuốt rồi bấm Xóa); vuốt hết cỡ không tự xóa.
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }
}
