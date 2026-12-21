import UIKit

/// Dấu trang của một hồ sơ (khung A hoặc B): tìm theo tiêu đề hoặc tên miền, mở trong tab hiện tại
/// hoặc tab thường mới của cùng khung, sửa và xóa. Chỉ mở từ tab thường.
final class BookmarkListViewController: UITableViewController, UISearchResultsUpdating {
    private let pane: SessionID
    private let library: ProfileLibrary
    private let classifier: AddressClassifier
    private weak var navigator: (any LibraryNavigator)?
    private var rows: [Bookmark] = []
    private var notice: LibraryStatus.Notice?
    private var query = ""
    private let emptyLabel = UILabel()

    init(pane: SessionID, library: ProfileLibrary, classifier: AddressClassifier, navigator: any LibraryNavigator) {
        self.pane = pane
        self.library = library
        self.classifier = classifier
        self.navigator = navigator
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Dấu trang · Khung \(pane.label)"
        tableView.accessibilityIdentifier = "bookmarks.\(pane.rawValue)"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        let done = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.dismissSheet()
        })
        done.accessibilityIdentifier = "bookmarks.done.\(pane.rawValue)"
        navigationItem.rightBarButtonItem = done
        installSearch(placeholder: "Tìm theo tên hoặc tên miền", identifier: "bookmarks.search.\(pane.rawValue)",
                      updater: self)

        emptyLabel.text = "Chưa có dấu trang nào của khung \(pane.label).\n"
            + "Mở một trang HTTPS rồi chọn Thêm dấu trang trong menu Thêm."
        emptyLabel.font = .preferredFont(forTextStyle: .subheadline)
        emptyLabel.adjustsFontForContentSizeCategory = true
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.accessibilityIdentifier = "bookmarks.empty.\(pane.rawValue)"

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
        PerfProbe.count(.bookmarkListReload)
        rows = library.bookmarks.search(query)
        notice = LibraryStatus.notice(for: library.bookmarksHealth, part: .bookmarks, library: library, presenter: self)
        if rows.isEmpty, notice == nil {
            emptyLabel.text = query.isEmpty
                ? "Chưa có dấu trang nào của khung \(pane.label).\nMở một trang HTTPS rồi chọn Thêm dấu trang trong menu Thêm."
                : "Không có dấu trang khớp “\(query)”."
            tableView.backgroundView = emptyLabel
        } else {
            tableView.backgroundView = nil
        }
        tableView.reloadData()
    }

    // MARK: Thao tác

    private func open(_ bookmark: Bookmark, inNewTab: Bool) {
        navigator?.openFromLibrary(bookmark.url, inNewTab: inNewTab, pane: pane, profileID: library.profileID)
        dismissSheet()
    }

    private func edit(_ bookmark: Bookmark) {
        let editor = BookmarkEditorViewController(
            pane: pane, library: library, classifier: classifier, editing: bookmark,
            suggestedTitle: bookmark.title, suggestedURL: bookmark.url, note: nil
        )
        presentOnTop(UINavigationController(rootViewController: editor))
    }

    private func delete(_ bookmark: Bookmark) {
        guard library.bookmarks.bookmark(id: bookmark.id) != nil else { return }
        library.removeBookmark(id: bookmark.id)
        UIAccessibility.post(notification: .announcement, argument: "Đã xóa dấu trang \(bookmark.title)")
    }

    // MARK: UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? (notice == nil ? 0 : 1) : rows.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        cell.accessoryView = nil
        cell.accessibilityCustomActions = nil
        if indexPath.section == 0, let notice {
            LibraryStatus.configure(cell, with: notice, identifier: "bookmarks.status.\(pane.rawValue)")
            return cell
        }
        let bookmark = rows[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = bookmark.title
        content.textProperties.numberOfLines = 2
        content.secondaryText = bookmark.host
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = UIImage(systemName: "book")
        cell.contentConfiguration = content
        cell.selectionStyle = .default
        cell.accessibilityIdentifier = "bookmark.row.\(pane.rawValue).\(indexPath.row + 1)"
        cell.accessibilityLabel = "\(bookmark.title), \(bookmark.host)"
        cell.accessibilityHint = "Mở trong tab hiện tại của khung \(pane.label)"
        cell.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Mở trong tab mới") { [weak self] _ in
                self?.open(bookmark, inNewTab: true)
                return true
            },
            UIAccessibilityCustomAction(name: "Sửa") { [weak self] _ in
                self?.edit(bookmark)
                return true
            },
            UIAccessibilityCustomAction(name: "Xóa") { [weak self] _ in
                self?.delete(bookmark)
                return true
            },
        ]
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1, rows.indices.contains(indexPath.row) else { return }
        open(rows[indexPath.row], inNewTab: false)
    }

    override func tableView(
        _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard indexPath.section == 1, rows.indices.contains(indexPath.row) else { return nil }
        let bookmark = rows[indexPath.row]
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Mở trong tab mới", image: UIImage(systemName: "plus.square.on.square")) { _ in
                    self?.open(bookmark, inNewTab: true)
                },
                UIAction(title: "Sửa", image: UIImage(systemName: "pencil")) { _ in self?.edit(bookmark) },
                UIAction(title: "Xóa", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                    self?.delete(bookmark)
                },
            ])
        })
    }

    override func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard indexPath.section == 1, rows.indices.contains(indexPath.row) else { return nil }
        let bookmark = rows[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: "Xóa") { [weak self] _, _, done in
            self?.delete(bookmark)
            done(true)
        }
        let edit = UIContextualAction(style: .normal, title: "Sửa") { [weak self] _, _, done in
            self?.edit(bookmark)
            done(true)
        }
        let configuration = UISwipeActionsConfiguration(actions: [delete, edit])
        // Vuốt hết cỡ không tự xóa: luôn phải bấm nút Xóa.
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }
}
