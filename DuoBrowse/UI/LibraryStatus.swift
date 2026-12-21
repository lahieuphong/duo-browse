import UIKit

/// Nơi mở một trang từ dấu trang hoặc lịch sử. Màn hình chính kiểm tra lại khung, hồ sơ, loại tab
/// và URL (kể cả dữ liệu đọc từ đĩa) trước khi mở.
@MainActor
protocol LibraryNavigator: AnyObject {
    func openFromLibrary(_ url: URL, inNewTab: Bool, pane: SessionID, profileID: UUID)
}

/// Thông báo trạng thái đọc/ghi của dấu trang hoặc lịch sử, kèm hành động khôi phục.
@MainActor
enum LibraryStatus {
    struct Notice {
        var message: String
        var actions: [UIAction]
    }

    /// `nil` khi mọi thứ bình thường.
    static func notice(
        for health: ProfileLibrary.Health, part: ProfileLibrary.Part, library: ProfileLibrary,
        presenter: UIViewController
    ) -> Notice? {
        let name = part == .bookmarks ? "dấu trang" : "lịch sử"
        switch health {
        case .ready:
            return nil
        case .loading:
            return Notice(message: "Đang đọc \(name)…", actions: [])
        case .unreadable(let error):
            let retry = UIAction(title: "Thử đọc lại") { [weak library] _ in
                guard let library else { return }
                Task { await library.load(part) }
            }
            let startOver = UIAction(title: "Bắt đầu danh sách mới…") { [weak library, weak presenter] _ in
                guard let library, let presenter else { return }
                confirmStartOver(part: part, library: library, presenter: presenter)
            }
            return Notice(
                message: "Không đọc được \(name) đã lưu: \(error.userMessage) Tệp cũ được giữ nguyên, "
                    + "không bị ghi đè.",
                actions: [retry, startOver]
            )
        case .writeFailed(let error):
            let retry = UIAction(title: "Thử lưu lại") { [weak library] _ in library?.retryWrites() }
            return Notice(message: "Chưa lưu được thay đổi mới nhất của \(name): \(error.userMessage)",
                          actions: [retry])
        }
    }

    private static func confirmStartOver(part: ProfileLibrary.Part, library: ProfileLibrary, presenter: UIViewController) {
        let name = part == .bookmarks ? "dấu trang" : "lịch sử"
        let alert = UIAlertController(
            title: "Bắt đầu danh sách \(name) mới?",
            message: "Tệp không đọc được sẽ được đổi tên và giữ lại trong thư mục của app; danh sách mới bắt đầu trống.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        alert.addAction(UIAlertAction(title: "Bắt đầu mới", style: .destructive) { [weak library, weak presenter] _ in
            guard let library else { return }
            Task {
                if await library.startOver(part) == false, let presenter {
                    let failure = UIAlertController(title: "Chưa làm được", message: "Không đổi tên được tệp cũ. "
                        + "Danh sách được giữ ở trạng thái chỉ đọc.", preferredStyle: .alert)
                    failure.addAction(UIAlertAction(title: "OK", style: .default))
                    presenter.presentOnTop(failure)
                }
            }
        })
        presenter.presentOnTop(alert)
    }

    /// Ô hiển thị thông báo và các nút hành động.
    static func configure(_ cell: UITableViewCell, with notice: Notice, identifier: String) {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = notice.message
        content.textProperties.numberOfLines = 0
        content.textProperties.font = .preferredFont(forTextStyle: .subheadline)
        content.image = UIImage(systemName: "exclamationmark.triangle")
        content.imageProperties.tintColor = .systemOrange
        cell.contentConfiguration = content
        cell.selectionStyle = .none
        cell.accessibilityIdentifier = identifier
        cell.accessibilityCustomActions = notice.actions.map { action in
            UIAccessibilityCustomAction(name: action.title) { _ in
                action.performWithSender(nil, target: nil)
                return true
            }
        }
        if let first = notice.actions.first {
            let menu = notice.actions.count > 1 ? UIMenu(children: notice.actions) : nil
            var configuration = UIButton.Configuration.tinted()
            configuration.title = notice.actions.count > 1 ? "Xử lý" : first.title
            configuration.buttonSize = .small
            let button = menu == nil
                ? UIButton(configuration: configuration, primaryAction: first)
                : UIButton(configuration: configuration)
            if let menu {
                button.menu = menu
                button.showsMenuAsPrimaryAction = true
            }
            button.sizeToFit()
            button.accessibilityIdentifier = identifier + ".action"
            cell.accessoryView = button
        } else {
            cell.accessoryView = nil
        }
    }
}

extension UIViewController {
    /// Đóng cả sheet chứa màn hình này. Khi thanh tìm đang mở, `dismiss(animated:)` gọi trên chính
    /// màn hình chỉ đóng thanh tìm, nên nhờ màn hình đã trình bày sheet đóng cả chuỗi.
    func dismissSheet() {
        let sheet = navigationController ?? self
        (sheet.presentingViewController ?? sheet).dismiss(animated: true)
    }

    /// Trình bày lên trên cùng. Thanh tìm đang mở cũng là một màn hình được trình bày, và UIKit
    /// bỏ qua `present` từ một màn hình đang trình bày thứ khác.
    func presentOnTop(_ controller: UIViewController) {
        var top: UIViewController = navigationController ?? self
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        top.present(controller, animated: true)
    }
}

extension UITableViewController {
    /// Thanh tìm kiếm luôn hiện của các danh sách dấu trang và lịch sử.
    func installSearch(placeholder: String, identifier: String, updater: any UISearchResultsUpdating) {
        let search = UISearchController(searchResultsController: nil)
        search.obscuresBackgroundDuringPresentation = false
        search.searchResultsUpdater = updater
        search.searchBar.placeholder = placeholder
        search.searchBar.searchTextField.accessibilityIdentifier = identifier
        search.searchBar.autocapitalizationType = .none
        search.searchBar.autocorrectionType = .no
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
    }
}
