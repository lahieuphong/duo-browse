import UIKit

/// Thêm hoặc sửa một dấu trang: người dùng xem và sửa tên, địa chỉ trước khi bấm Lưu.
///
/// Địa chỉ không hợp lệ không bao giờ bị đổi thành tìm kiếm; chỉ lưu HTTPS đã qua `URLSafetyPolicy`.
/// Trùng địa chỉ (sau chuẩn hóa) trong cùng hồ sơ thì sửa mục đang có.
final class BookmarkEditorViewController: UITableViewController, UITextFieldDelegate {
    private let pane: SessionID
    private let library: ProfileLibrary
    private let classifier: AddressClassifier
    private let editingID: UUID?
    private let note: String?
    private let titleField = UITextField()
    private let urlField = UITextField()
    private var errorMessage: String?

    init(
        pane: SessionID, library: ProfileLibrary, classifier: AddressClassifier, editing bookmark: Bookmark?,
        suggestedTitle: String?, suggestedURL: URL?, note: String?
    ) {
        self.pane = pane
        self.library = library
        self.classifier = classifier
        editingID = bookmark?.id
        self.note = note
        super.init(style: .insetGrouped)
        titleField.text = suggestedTitle
        urlField.text = suggestedURL?.absoluteString
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = editingID == nil ? "Thêm dấu trang · Khung \(pane.label)" : "Sửa dấu trang · Khung \(pane.label)"
        tableView.accessibilityIdentifier = "bookmarkEditor.\(pane.rawValue)"
        // Mỗi ô nhập có ô riêng (không tái sử dụng chéo giữa hai trường).
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "title")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "url")

        let cancel = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        cancel.accessibilityIdentifier = "bookmark.cancel"
        let save = UIBarButtonItem(title: "Lưu", primaryAction: UIAction { [weak self] _ in self?.save() })
        save.style = .done
        save.accessibilityIdentifier = "bookmark.save"
        navigationItem.leftBarButtonItem = cancel
        navigationItem.rightBarButtonItem = save

        configure(titleField, placeholder: "Tên dấu trang", identifier: "bookmark.title", label: "Tên")
        titleField.autocapitalizationType = .sentences
        titleField.returnKeyType = .next
        configure(urlField, placeholder: "https://…", identifier: "bookmark.url", label: "Địa chỉ")
        urlField.keyboardType = .URL
        urlField.textContentType = .URL
        urlField.autocapitalizationType = .none
        urlField.autocorrectionType = .no
        urlField.spellCheckingType = .no
        urlField.returnKeyType = .done
    }

    private func configure(_ field: UITextField, placeholder: String, identifier: String, label: String) {
        field.placeholder = placeholder
        field.accessibilityIdentifier = identifier
        field.accessibilityLabel = label
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.clearButtonMode = .whileEditing
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        field.addAction(UIAction { [weak self] _ in self?.clearError() }, for: .editingChanged)
    }

    private func clearError() {
        guard errorMessage != nil else { return }
        errorMessage = nil
        tableView.reloadSections(IndexSet(integer: 1), with: .none)
    }

    private func save() {
        let text = urlField.text ?? ""
        let url: URL
        switch URLSafetyPolicy.parseUserURL(text, classifier: classifier) {
        case .success(let parsed):
            url = parsed
        case .failure(let rejection):
            showError(rejection.message)
            return
        }
        guard let result = library.saveBookmark(title: titleField.text ?? "", url: url, editing: editingID) else {
            showError("Danh sách dấu trang đang không đọc được nên chưa thể lưu. Mở Dấu trang để xử lý.")
            return
        }
        switch result {
        case .success(let bookmark):
            UIAccessibility.post(notification: .announcement, argument: "Đã lưu dấu trang \(bookmark.title)")
            dismiss(animated: true)
        case .failure(let rejection):
            showError(rejection.message)
        }
    }

    private func showError(_ message: String) {
        errorMessage = message
        tableView.reloadSections(IndexSet(integer: 1), with: .none)
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    // MARK: UITextFieldDelegate

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === titleField {
            urlField.becomeFirstResponder()
        } else {
            save()
        }
        return false
    }

    // MARK: UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 1 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Tên" : "Địa chỉ"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1 else { return nil }
        if let errorMessage { return errorMessage }
        let base = "Chỉ lưu địa chỉ HTTPS. Địa chỉ trông như chứa mã đăng nhập hoặc token tạm sẽ không được lưu. "
            + "Dấu trang chỉ thuộc khung \(pane.label)."
        return note.map { $0 + " " + base } ?? base
    }

    override func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        guard section == 1, let footer = view as? UITableViewHeaderFooterView else { return }
        footer.textLabel?.textColor = errorMessage == nil ? .secondaryLabel : .systemRed
        footer.accessibilityIdentifier = errorMessage == nil ? "bookmark.note" : "bookmark.error"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: indexPath.section == 0 ? "title" : "url", for: indexPath)
        cell.selectionStyle = .none
        let field = indexPath.section == 0 ? titleField : urlField
        if field.superview !== cell.contentView {
            field.removeFromSuperview()
            cell.contentView.addSubview(field)
            let margins = cell.contentView.layoutMarginsGuide
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
                field.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
                field.topAnchor.constraint(equalTo: margins.topAnchor),
                field.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
                field.heightAnchor.constraint(greaterThanOrEqualToConstant: 32),
            ])
        }
        return cell
    }
}
