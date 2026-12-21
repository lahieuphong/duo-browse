import UIKit

/// Tạo, lưu từ hai trang đang mở, hoặc sửa một cặp website.
///
/// Bản nháp chỉ nằm trong màn hình này: đổi tên, địa chỉ, thứ tự hay tỉ lệ không đụng tới tab hay bố cục
/// của màn hình chính. Hủy giữ nguyên mọi thứ. Địa chỉ hiện đầy đủ để người dùng kiểm tra; địa chỉ sai
/// không bao giờ bị đổi thành tìm kiếm. Chỉ báo “đã lưu” sau khi đã ghi xuống máy.
final class PairEditorViewController: UITableViewController, UITextFieldDelegate {
    enum Purpose: Equatable {
        case create
        /// Giá trị lấy từ hai tab thường đang chọn lúc mở trình sửa (không tự cập nhật nếu trang đổi sau đó).
        case saveCurrent
        case edit(UUID)
    }

    struct Values {
        var name: String
        var urlA: String
        var urlB: String
        var layout: LayoutSettings
    }

    private enum Section: Int, CaseIterable {
        case name
        case profileA
        case profileB
        case layout

        static func profile(_ id: SessionID) -> Section { id == .a ? .profileA : .profileB }
    }

    private enum LayoutRow: Int, CaseIterable {
        case preview
        case swap
        case ratio
        case equalize
    }

    private let library: PairLibrary
    private let classifier: AddressClassifier
    private weak var navigator: (any PairNavigator)?
    private let purpose: Purpose
    private var placement: PairPlacement
    private let nameField = UITextField()
    private var urlFields: [SessionID: UITextField] = [:]
    private let preview = PairLayoutPreview(showsDetails: true)
    private let slider = RatioSlider()
    private let ratioLabel = UILabel()
    private var errors: [Section: String] = [:]
    private var isSaving = false
    private lazy var saveItem = UIBarButtonItem(title: "Lưu", primaryAction: UIAction { [weak self] _ in self?.save() })

    init(library: PairLibrary, classifier: AddressClassifier, navigator: any PairNavigator, purpose: Purpose,
         values: Values) {
        self.library = library
        self.classifier = classifier
        self.navigator = navigator
        self.purpose = purpose
        placement = PairPlacement(first: values.layout.first, firstFraction: values.layout.firstFraction)
        super.init(style: .insetGrouped)
        nameField.text = values.name
        for id in SessionID.allCases {
            let field = UITextField()
            field.text = id == .a ? values.urlA : values.urlB
            urlFields[id] = field
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    private var editingID: UUID? {
        if case .edit(let id) = purpose { return id }
        return nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = switch purpose {
        case .create: "Tạo cặp website"
        case .saveCurrent: "Lưu cặp hiện tại"
        case .edit: "Sửa cặp website"
        }
        tableView.accessibilityIdentifier = "pairEditor"
        tableView.keyboardDismissMode = .interactive
        // Bản nháp chỉ bị bỏ khi người dùng bấm Hủy, không vì vuốt nhầm.
        isModalInPresentation = true

        let cancel = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        cancel.accessibilityIdentifier = "pair.cancel"
        saveItem.style = .done
        saveItem.accessibilityIdentifier = "pair.save"
        navigationItem.leftBarButtonItem = cancel
        navigationItem.rightBarButtonItem = saveItem

        configure(nameField, placeholder: "Ví dụ: Theo dõi triển khai", identifier: "pair.name", label: "Tên cặp")
        nameField.autocapitalizationType = .sentences
        nameField.returnKeyType = .next
        for (id, field) in urlFields {
            configure(field, placeholder: "https://…", identifier: "pair.url.\(id.rawValue)",
                      label: "Địa chỉ hồ sơ \(id.label)")
            field.keyboardType = .URL
            field.textContentType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.spellCheckingType = .no
            field.returnKeyType = id == .a ? .next : .done
            field.addAction(UIAction { [weak self] _ in self?.updatePreviewHosts() }, for: .editingChanged)
        }

        slider.minimumValue = Float(SplitRatio.minimum)
        slider.maximumValue = Float(SplitRatio.maximum)
        slider.accessibilityIdentifier = "pair.ratio"
        slider.addAction(UIAction { [weak self] _ in self?.sliderChanged() }, for: .valueChanged)
        slider.onStep = { [weak self] direction in self?.step(direction) }
        ratioLabel.font = .preferredFont(forTextStyle: .subheadline)
        ratioLabel.adjustsFontForContentSizeCategory = true
        ratioLabel.numberOfLines = 0
        ratioLabel.isAccessibilityElement = false
        preview.accessibilityIdentifier = "pair.preview"
        updatePlacement(movesSlider: true)
        updatePreviewHosts()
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
        field.addAction(UIAction { [weak self] _ in self?.clearErrors() }, for: .editingChanged)
    }

    // MARK: Bố cục của bản nháp

    private func updatePlacement(movesSlider: Bool) {
        preview.placement = placement
        if movesSlider { slider.value = Float(placement.firstFraction) }
        let percent = SplitRatio.percentages(firstFraction: placement.firstFraction)
        ratioLabel.text = "Vị trí đầu (trên khi cầm dọc, trái khi xoay ngang): \(placement.first.label) \(percent.first)%"
        slider.accessibilityLabel = "Tỉ lệ chia"
        slider.accessibilityValue = placement.description(axis: .vertical)
    }

    private func updatePreviewHosts() {
        var hosts: [SessionID: String] = [:]
        for (id, field) in urlFields {
            if case .website(let url) = classifier.resolve(field.text ?? ""), let host = url.host() { hosts[id] = host }
        }
        preview.hosts = hosts
    }

    private func sliderChanged() {
        // Kéo thanh trượt chọn theo từng 1%; giá trị lấy từ màn hình chính được giữ nguyên cho tới khi kéo.
        placement.firstFraction = SplitRatio.clamped((Double(slider.value) * 100).rounded() / 100)
        updatePlacement(movesSlider: false)
    }

    private func step(_ direction: Int) {
        let target = (placement.firstFraction * 100).rounded() / 100 + Double(direction) * SplitRatio.accessibilityStep
        placement.firstFraction = SplitRatio.clamped(target)
        updatePlacement(movesSlider: true)
    }

    /// Đổi chỗ: địa chỉ vẫn gắn với A/B; mỗi hồ sơ mang theo phần diện tích của mình.
    private func swapPlacement() {
        placement = PairPlacement(first: placement.first.other, firstFraction: SplitRatio.clamped(1 - placement.firstFraction))
        updatePlacement(movesSlider: true)
        UIAccessibility.post(notification: .announcement, argument: placement.description(axis: .vertical))
    }

    private func equalize() {
        placement.firstFraction = SplitRatio.balanced
        updatePlacement(movesSlider: true)
    }

    private func pickBookmark(for id: SessionID) {
        let bookmarks = navigator?.bookmarks(for: id) ?? []
        let picker = PairBookmarkPickerViewController(profile: id, bookmarks: bookmarks) { [weak self] url in
            self?.urlFields[id]?.text = url.absoluteString
            self?.clearErrors()
            self?.updatePreviewHosts()
            self?.navigationController?.popViewController(animated: true)
        }
        navigationController?.pushViewController(picker, animated: true)
    }

    // MARK: Lưu

    private func clearErrors() {
        guard !errors.isEmpty else { return }
        errors = [:]
        tableView.reloadData()
    }

    private func show(_ newErrors: [Section: String]) {
        errors = newErrors
        tableView.reloadData()
        if let first = Section.allCases.first(where: { newErrors[$0] != nil }), let message = newErrors[first] {
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }

    private func save() {
        guard !isSaving else { return }
        var urls: [SessionID: URL] = [:]
        var problems: [Section: String] = [:]
        for id in SessionID.allCases {
            switch URLSafetyPolicy.parseUserURL(urlFields[id]?.text ?? "", classifier: classifier) {
            case .success(let url): urls[id] = url
            case .failure(let rejection): problems[.profile(id)] = "Hồ sơ \(id.label): \(rejection.message)"
            }
        }
        // Kiểm tra lại bối cảnh ngay trước khi lưu: không lưu ngầm khi một khung đã sang tab riêng tư hay hồ sơ đổi.
        if let problem = navigator?.pairContextProblem() {
            problems[.layout] = problem + " Đóng trình sửa, kiểm tra lại rồi lưu."
        }
        guard problems.isEmpty, let urlA = urls[.a], let urlB = urls[.b] else {
            show(problems)
            return
        }
        let draft = PairDraft(name: nameField.text ?? "", urlA: urlA, urlB: urlB, first: placement.first,
                              firstFraction: placement.firstFraction)
        commit(draft, editing: editingID)
    }

    private func commit(_ draft: PairDraft, editing id: UUID?) {
        isSaving = true
        saveItem.isEnabled = false
        Task { [weak self, library] in
            let result = await library.save(draft, editing: id)
            guard let self else { return }
            isSaving = false
            saveItem.isEnabled = true
            switch result {
            case .success(let pair):
                UIAccessibility.post(notification: .announcement, argument: "Đã lưu cặp \(pair.name)")
                dismiss(animated: true)
            case .failure(.problem(.duplicate(let existingID))):
                offerExisting(existingID, draft: draft)
            case .failure(let error):
                show([.layout: error.message])
            }
        }
    }

    /// Trùng hoàn toàn: đề nghị mở hoặc cập nhật mục cũ có xác nhận, không tự tạo bản sao.
    private func offerExisting(_ existingID: UUID, draft: PairDraft) {
        let existing = library.pair(id: existingID)
        let alert = UIAlertController(
            title: "Đã có cặp giống hệt",
            message: "“\(existing?.name ?? "Cặp đã lưu")” có cùng hai địa chỉ theo hồ sơ A/B, cùng thứ tự và tỉ lệ.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Mở cặp đã có", style: .default) { [weak self] _ in
            self?.navigator?.openPair(existingID)
        })
        if editingID == nil {
            let update = existing.map(draft.updating) ?? draft
            alert.addAction(UIAlertAction(title: "Cập nhật cặp đã có", style: .default) { [weak self] _ in
                self?.commit(update, editing: existingID)
            })
        }
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        presentOnTop(alert)
    }

    // MARK: UITextFieldDelegate

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === nameField {
            urlFields[.a]?.becomeFirstResponder()
        } else if textField === urlFields[.a] {
            urlFields[.b]?.becomeFirstResponder()
        } else {
            textField.resignFirstResponder()
        }
        return false
    }

    // MARK: UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .name: 1
        case .profileA, .profileB: 2
        case .layout: LayoutRow.allCases.count
        case nil: 0
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section) {
        case .name: "Tên"
        case .profileA: "Hồ sơ A"
        case .profileB: "Hồ sơ B"
        case .layout: "Thứ tự và tỉ lệ"
        case nil: nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard let kind = Section(rawValue: section) else { return nil }
        if let error = errors[kind] { return error }
        switch kind {
        case .name:
            return "Để trống thì dùng hai tên miền."
        case .profileA, .profileB:
            return nil
        case .layout:
            var text = "Chỉ lưu tên, hai địa chỉ HTTPS theo hồ sơ A/B, thứ tự và tỉ lệ. Không lưu đăng nhập, cookie, "
                + "nội dung trang hay dữ liệu biểu mẫu."
            if purpose == .saveCurrent {
                text = "Địa chỉ và bố cục được lấy lúc mở màn hình này; trang có đổi sau đó cũng không tự cập nhật. " + text
            }
            return text
        }
    }

    override func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        guard let footer = view as? UITableViewHeaderFooterView, let kind = Section(rawValue: section) else { return }
        let isError = errors[kind] != nil
        footer.textLabel?.textColor = isError ? .systemRed : .secondaryLabel
        footer.accessibilityIdentifier = isError ? "pair.error" : "pair.note.\(section)"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        // Mỗi ô có định danh riêng: ô nhập và điều khiển không bị tái sử dụng chéo.
        let identifier = "s\(indexPath.section)r\(indexPath.row)"
        let cell = tableView.dequeueReusableCell(withIdentifier: identifier)
            ?? UITableViewCell(style: .default, reuseIdentifier: identifier)
        cell.selectionStyle = .none
        switch Section(rawValue: indexPath.section) {
        case .name:
            embed(nameField, in: cell)
        case .profileA, .profileB:
            let id: SessionID = indexPath.section == Section.profileA.rawValue ? .a : .b
            if indexPath.row == 0, let field = urlFields[id] {
                embed(field, in: cell)
            } else {
                var content = UIListContentConfiguration.cell()
                content.text = "Chọn từ dấu trang của hồ sơ \(id.label)"
                content.textProperties.color = view.tintColor
                content.image = UIImage(systemName: "book")
                cell.contentConfiguration = content
                cell.selectionStyle = .default
                cell.accessibilityIdentifier = "pair.bookmarks.\(id.rawValue)"
                cell.accessibilityTraits = .button
            }
        case .layout:
            switch LayoutRow(rawValue: indexPath.row) {
            case .preview:
                embed(preview, in: cell, height: 150)
            case .swap:
                configureButtonCell(cell, title: "Đổi chỗ", symbol: "arrow.up.arrow.down", identifier: "pair.swap")
            case .ratio:
                if slider.superview !== cell.contentView {
                    let stack = UIStackView(arrangedSubviews: [ratioLabel, slider])
                    stack.axis = .vertical
                    stack.spacing = Design.Spacing.s
                    embed(stack, in: cell)
                }
            case .equalize:
                configureButtonCell(cell, title: "Chia đều 50/50", symbol: "equal.square", identifier: "pair.equalize")
            case nil:
                break
            }
        case nil:
            break
        }
        return cell
    }

    private func configureButtonCell(_ cell: UITableViewCell, title: String, symbol: String, identifier: String) {
        var content = UIListContentConfiguration.cell()
        content.text = title
        content.textProperties.color = view.tintColor
        content.image = UIImage(systemName: symbol)
        cell.contentConfiguration = content
        cell.selectionStyle = .default
        cell.accessibilityIdentifier = identifier
        cell.accessibilityTraits = .button
    }

    private func embed(_ content: UIView, in cell: UITableViewCell, height: CGFloat? = nil) {
        guard content.superview !== cell.contentView else { return }
        content.removeFromSuperview()
        content.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(content)
        let margins = cell.contentView.layoutMarginsGuide
        var constraints = [
            content.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            content.topAnchor.constraint(equalTo: margins.topAnchor),
            content.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            content.heightAnchor.constraint(greaterThanOrEqualToConstant: 32),
        ]
        if let height { constraints.append(content.heightAnchor.constraint(equalToConstant: height)) }
        NSLayoutConstraint.activate(constraints)
    }

    // MARK: UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch Section(rawValue: indexPath.section) {
        case .profileA where indexPath.row == 1: pickBookmark(for: .a)
        case .profileB where indexPath.row == 1: pickBookmark(for: .b)
        case .layout:
            switch LayoutRow(rawValue: indexPath.row) {
            case .swap: swapPlacement()
            case .equalize: equalize()
            default: break
            }
        default:
            break
        }
    }
}

/// Thanh tỉ lệ: VoiceOver tăng/giảm theo từng 5%, đọc thứ tự và phần trăm của hai hồ sơ.
final class RatioSlider: UISlider {
    var onStep: (@MainActor (Int) -> Void)?

    override func accessibilityIncrement() { onStep?(1) }
    override func accessibilityDecrement() { onStep?(-1) }
}

/// Chọn một dấu trang của đúng hồ sơ cho một bên của cặp.
final class PairBookmarkPickerViewController: UITableViewController {
    private let profile: SessionID
    private let bookmarks: [Bookmark]
    private let onPick: @MainActor (URL) -> Void

    init(profile: SessionID, bookmarks: [Bookmark], onPick: @escaping @MainActor (URL) -> Void) {
        self.profile = profile
        self.bookmarks = bookmarks
        self.onPick = onPick
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) không được hỗ trợ") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Dấu trang · Hồ sơ \(profile.label)"
        tableView.accessibilityIdentifier = "pairBookmarks.\(profile.rawValue)"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        if bookmarks.isEmpty {
            let label = UILabel()
            label.text = "Hồ sơ \(profile.label) chưa có dấu trang nào."
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .secondaryLabel
            label.textAlignment = .center
            label.numberOfLines = 0
            tableView.backgroundView = label
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { bookmarks.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        let bookmark = bookmarks[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = bookmark.title
        content.secondaryText = bookmark.host
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = UIImage(systemName: "book")
        cell.contentConfiguration = content
        cell.accessibilityIdentifier = "pairBookmark.\(profile.rawValue).\(indexPath.row + 1)"
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard bookmarks.indices.contains(indexPath.row) else { return }
        onPick(bookmarks[indexPath.row].url)
    }
}
