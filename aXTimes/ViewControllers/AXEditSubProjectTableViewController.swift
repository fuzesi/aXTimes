import UIKit
import CoreData

@objc(AXEditSubProjectTableViewController)
final class AXEditSubProjectTableViewController: UITableViewController, UITextFieldDelegate,
    AXDefaultCommentViewControllerDelegate, AXNumbersTextFieldTableViewCellProtocol {
    private enum Row: Int { case name, code, budget, description, delete }
    private var sections: [[Row]] = [[.name, .code, .description]]
    private let inputID = NSStringFromClass(AXTextFieldTableViewCell.self)
    private let numberID = NSStringFromClass(AXNumbersTextFieldTableViewCell.self)
    private let store: AXDataStore
    private var draft: NSManagedObjectContext?
    private lazy var dismissTap = UITapGestureRecognizer(target: self, action: #selector(donePressed))
    var parentProject: Project?
    var subProject: Project?
    var controllerTitle: String?
    var newSubProject = false

    init(store: AXDataStore = AXDataStore.sharedInstance()) {
        self.store = store
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        store = AXDataStore.sharedInstance()
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = controllerTitle
        for id in [inputID, numberID] {
            tableView.register(UINib(nibName: id, bundle: nil), forCellReuseIdentifier: id)
        }
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
        navigationItem.rightBarButtonItem?.tintColor = DetailPalette.teal
        navigationItem.rightBarButtonItem?.isEnabled = false
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44

        let id = (newSubProject ? parentProject : subProject)?.objectID
        subProject = nil
        guard let id, let context = store.editingContext(),
              let project = store.fetchObjectWithManagedObjectID(withChildContext: id, andContext: context) as? Project else {
            cancel()
            return
        }
        draft = context
        if newSubProject {
            parentProject = project
            let child = Project(context: context)
            child.active = true
            child.basicProject = false
            child.colourAsHex = UIColor.white.hex
            child.defaultProject = false
            child.code = ""
            child.name = ""
            child.projectDescription = ""
            child.budget = .zero
            child.filterActive = true
            child.partialFilterActive = false
            child.useSubProjectsBudget = false
            subProject = child
        } else {
            subProject = project
            parentProject = project.parent
            if project.parent?.useSubProjectsBudget?.boolValue == true { sections.append([.budget]) }
            sections.append([.delete])
        }
        SettingsStyle.configure(tableView, navigationItem)
    }

    override func viewWillAppear(_ animated: Bool) {
        updateDoneButton()
        tableView.reloadData()
        super.viewWillAppear(animated)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].count
    }

    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        switch sections[indexPath.section][indexPath.row] {
        case .name, .code, .budget:
            return max(55, ceil(UIFont.preferredFont(forTextStyle: .body).lineHeight) + 16)
        default: return UITableView.automaticDimension
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sections[indexPath.section][indexPath.row]
        switch row {
        case .name, .code:
            let cell = tableView.dequeueReusableCell(withIdentifier: inputID, for: indexPath)
            guard let input = cell as? AXTextFieldTableViewCell else { return cell }
            SettingsStyle.input(input)
            input.customTextLabel.text = row == .name ? "Name".localized : "Code".localized
            input.textField.text = row == .name ? subProject?.name : subProject?.code
            input.textField.placeholder = row == .name ? "Required".localized : ""
            configure(input.textField, for: row)
            return input
        case .budget:
            let cell = tableView.dequeueReusableCell(withIdentifier: numberID, for: indexPath)
            guard let number = cell as? AXNumbersTextFieldTableViewCell else { return cell }
            number.customTextLabel.text = "Budget in days".localized
            number.textField.text = subProject?.budget?.stringValueNumberFormatted()
            number.textField.placeholder = ""
            SettingsStyle.input(number)
            number.delegate = self
            configure(number.textField, for: row)
            return number
        case .description, .delete:
            let deleting = row == .delete
            let id = deleting ? "Delete" : "Description"
            let cell = tableView.dequeueReusableCell(withIdentifier: id)
                ?? UITableViewCell(style: .value1, reuseIdentifier: id)
            cell.backgroundColor = .white
            SettingsStyle.standard(cell)
            cell.detailTextLabel?.text = deleting ? " " : subProject?.projectDescription
            cell.textLabel?.text = deleting ? "Delete Subproject".localized : "Description".localized
            if deleting { cell.textLabel?.textColor = .systemRed }
            cell.selectionStyle = deleting ? .none : .default
            cell.accessoryType = deleting ? .none : .disclosureIndicator
            return cell
        }
    }

    private func configure(_ field: UITextField, for row: Row) {
        field.tag = row.rawValue
        field.delegate = self
        field.addTarget(self, action: #selector(updateField(_:)), for: .editingChanged)
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch sections[indexPath.section][indexPath.row] {
        case .description:
            let notes = AXDefaultCommentViewController()
            notes.delegate = self
            notes.controllerTitle = "Description".localized
            notes.initialString = subProject?.projectDescription
            navigationController?.pushViewController(notes, animated: true)
        case .delete:
            let alert = deletionPrompt()
            alert.popoverPresentationController?.sourceView = tableView
            alert.popoverPresentationController?.sourceRect = tableView.rectForRow(at: indexPath)
            present(alert, animated: true)
        default: break
        }
    }

    func setStringFromTextView(_ text: String?) { subProject?.projectDescription = text }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        if dismissTap.view == nil { view.addGestureRecognizer(dismissTap) }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        view.removeGestureRecognizer(dismissTap)
        updateField(textField)
        if let cell = tableView.visibleCells.first(where: { textField.isDescendant(of: $0) }),
           let path = tableView.indexPath(for: cell) {
            tableView.reloadRows(at: [path], with: .automatic)
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func donePressed() { view.endEditing(false) }

    @objc private func updateField(_ sender: UITextField) {
        let text = sender.text ?? ""
        let trimmed = (text as NSString).trim()
        switch Row(rawValue: sender.tag) {
        case .name: subProject?.name = trimmed
        case .code: subProject?.code = trimmed
        case .budget:
            let formatter = NumberFormatter.reportFormatter(cached: true)
            subProject?.budget = formatter.number(from: trimmed.isEmpty ? "0" : text)?.decimalNumber
        default: return
        }
        updateDoneButton()
    }

    private func updateDoneButton() {
        navigationItem.rightBarButtonItem?.isEnabled = subProject?.name?.isEmpty == false
    }

    @objc private func cancel() {
        donePressed()
        dismiss(animated: true)
    }

    @objc private func done() {
        donePressed()
        guard let draft, let child = subProject, child.name?.isEmpty == false else { return }
        if newSubProject {
            guard let parent = parentProject else { return }
            // Check before linking the new child. Only the first child inherits existing entries.
            if (parent.subProjects?.count ?? 0) == 0 {
                for case let entry as DayEntry in parent.dayEntries?.allObjects ?? [] { entry.project = child }
            }
            child.parent = parent
            if parent.defaultProject?.boolValue == true {
                parent.defaultProject = false
                child.defaultProject = true
            }
        }
        guard AXUtility.acceptDraft(draft, store: store, from: self, afterSave: nil) else { return }
        dismiss(animated: true)
    }

    func deletionPrompt() -> UIAlertController {
        if (subProject?.dayEntries?.count ?? 0) > 0 {
            let alert = UIAlertController(title: "Warning".localized, message: "projectDeletionForbidden".localized,
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK".localized, style: .default))
            return alert
        }
        let alert = UIAlertController(title: "Question".localized,
                                      message: "Do you wish to delete this subproject?".localized,
                                      preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "Delete Subproject".localized, style: .destructive) { [weak self] _ in
            self?.deleteSubproject()
        })
        alert.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
        return alert
    }

    func deleteSubproject() {
        // Recheck the stored relationship in a separate context before deleting.
        guard !newSubProject, let id = subProject?.objectID, let deletion = store.editingContext(),
              let target = store.fetchObjectWithManagedObjectID(withChildContext: id, andContext: deletion) as? Project,
              target.parent != nil, (target.dayEntries?.count ?? 0) == 0 else { return }
        let resetDefault = target.defaultProject?.boolValue == true
        if resetDefault {
            guard let basic = store.getBasicProject(with: deletion), basic !== target else { return }
            basic.defaultProject = true
        }
        deletion.delete(target)
        guard AXUtility.acceptDraft(deletion, store: store, from: self, afterSave: {
            if resetDefault {
                let settings = SettingsManager()
                settings.isCheckinSettingNoProject = true
                settings.isCheckinSettingLastProject = false
            }
        }) else { return }
        if let root = presentingViewController as? AXRootViewController,
           let tabs = root.contentViewController as? UITabBarController,
           let controllers = tabs.viewControllers, controllers.indices.contains(3),
           let navigation = controllers[3] as? UINavigationController {
            navigation.popViewController(animated: false)
        }
        dismiss(animated: true)
    }
}
