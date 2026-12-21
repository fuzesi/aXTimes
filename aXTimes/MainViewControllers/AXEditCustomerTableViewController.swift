import UIKit
import CoreData

@objc(AXEditCustomerTableViewController)
final class AXEditCustomerTableViewController: UITableViewController, UITextFieldDelegate,
    AXDefaultCommentViewControllerDelegate {
    private enum Field: Int {
        case name, code, email, phone

        var title: String {
            switch self {
            case .name: "Name".localized
            case .code: "Code".localized
            case .email: "E-Mail".localized
            case .phone: "Phone".localized
            }
        }

        var key: ReferenceWritableKeyPath<Customer, String?> {
            switch self {
            case .name: \.displayName
            case .code: \.code
            case .email: \.email
            case .phone: \.phone
            }
        }
    }

    private enum Row: Equatable { case input(Field), color, notes, projects, delete }
    private let sections: [[Row]] = [
        [.input(.name), .input(.code), .color, .notes],
        [.input(.email), .input(.phone)], [.projects], [.delete]
    ]
    private let inputID = NSStringFromClass(AXTextFieldTableViewCell.self)
    private let colorID = "ColorRightSideTableViewCell"
    private let notesID = "AXStandardTableViewCell"
    private let settings = SettingsManager()
    private let store: AXDataStore
    private var draft: NSManagedObjectContext?
    private lazy var dismissTap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
    var customer: Customer?
    var newCustomer = false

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
        title = newCustomer ? "New Client".localized : "Edit Client".localized
        for id in [inputID, colorID, notesID] {
            tableView.register(UINib(nibName: id, bundle: nil), forCellReuseIdentifier: id)
        }
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
        navigationItem.rightBarButtonItem?.tintColor = DetailPalette.teal
        navigationItem.rightBarButtonItem?.isEnabled = false
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        let originalID = customer?.objectID
        customer = nil
        guard let context = store.editingContext() else { cancel(); return }
        draft = context
        if newCustomer {
            let item = Customer(context: context)
            item.active = true
            item.colourAsHex = settings.colorForClient().hex
            item.displayName = ""
            item.code = ""
            item.notes = ""
            item.email = ""
            item.phone = ""
            item.addressAddition = ""
            item.addressCity = ""
            item.addressCountry = ""
            item.addressPostalCode = ""
            item.addressState = ""
            item.addressStreet = ""
            item.addressStreetNumber = ""
            customer = item
        } else if let originalID,
                  let item = store.fetchObjectWithManagedObjectID(withChildContext: originalID, andContext: context) as? Customer {
            customer = item
        } else {
            cancel()
        }
        SettingsStyle.configure(tableView, navigationItem)
    }

    override func viewWillAppear(_ animated: Bool) {
        updateDoneButton()
        tableView.reloadData()
        super.viewWillAppear(animated)
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        newCustomer ? sections.count - 1 : sections.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].count
    }

    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        // The text and color cells center their contents without vertical edge constraints.
        switch sections[indexPath.section][indexPath.row] {
        case .input, .color:
            return max(55, ceil(UIFont.preferredFont(forTextStyle: .body).lineHeight) + 16)
        default: return UITableView.automaticDimension
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch sections[indexPath.section][indexPath.row] {
        case .input(let field):
            let cell = tableView.dequeueReusableCell(withIdentifier: inputID, for: indexPath)
            guard let input = cell as? AXTextFieldTableViewCell else { return cell }
            SettingsStyle.input(input)
            input.customTextLabel.text = field.title
            input.textField.tag = field.rawValue
            input.textField.text = customer?[keyPath: field.key]
            input.textField.placeholder = field == .name ? "Required".localized : ""
            input.textField.delegate = self
            input.textField.addTarget(self, action: #selector(updateField(_:)), for: .editingChanged)
            return input
        case .color:
            let cell = tableView.dequeueReusableCell(withIdentifier: colorID, for: indexPath)
            guard let color = cell as? ColorRightSideTableViewCell else { return cell }
            SettingsStyle.label(color.customTextLabel)
            color.customTextLabel.text = "Colour".localized
            color.colorView.backgroundColor = customer?.color
            color.accessoryType = .disclosureIndicator
            return color
        case .notes:
            let cell = tableView.dequeueReusableCell(withIdentifier: notesID, for: indexPath)
            guard let notes = cell as? AXStandardTableViewCell else { return cell }
            EntryEditorStyle.labels(notes.customTextLabel, notes.customDetailTextLabel, active: false)
            notes.selectionStyle = .default
            notes.customTextLabel.text = "Description".localized
            notes.customDetailTextLabel.text = customer?.notes
            notes.accessoryType = .disclosureIndicator
            return notes
        case .projects, .delete:
            let deleting = sections[indexPath.section][indexPath.row] == .delete
            let id = deleting ? "Delete" : "Projects"
            let cell = tableView.dequeueReusableCell(withIdentifier: id)
                ?? UITableViewCell(style: .value1, reuseIdentifier: id)
            cell.backgroundColor = .white
            cell.detailTextLabel?.text = " "
            SettingsStyle.standard(cell)
            cell.textLabel?.text = deleting ? "Delete Client".localized : "Projects".localized
            if deleting { cell.textLabel?.textColor = .systemRed }
            cell.accessoryType = deleting ? .none : .disclosureIndicator
            return cell
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let customer else { return }
        let page: UIViewController
        switch sections[indexPath.section][indexPath.row] {
        case .color:
            let colors = ColorPickerViewController()
            colors.viewModel = ColorPickerViewModel(colors: settings.colorPool, currentColorProvider: customer)
            page = colors
        case .notes:
            let notes = AXDefaultCommentViewController()
            notes.delegate = self
            notes.controllerTitle = "Description".localized
            notes.initialString = customer.notes
            page = notes
        case .projects:
            let projects = ClientProjectsTableViewController(style: .grouped)
            projects.client = customer
            page = projects
        case .delete:
            askDelete(at: indexPath)
            return
        case .input:
            return
        }
        navigationController?.pushViewController(page, animated: true)
    }

    func setStringFromTextView(_ text: String?) { customer?.notes = text }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        if dismissTap.view == nil { view.addGestureRecognizer(dismissTap) }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        updateField(textField)
        view.removeGestureRecognizer(dismissTap)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    @objc private func dismissKeyboard() { view.endEditing(false) }

    @objc private func updateField(_ sender: UITextField) {
        guard let field = Field(rawValue: sender.tag) else { return }
        customer?[keyPath: field.key] = ((sender.text ?? "") as NSString).trim()
        updateDoneButton()
    }

    private func updateDoneButton() {
        navigationItem.rightBarButtonItem?.isEnabled = customer?.displayName?.isEmpty == false
    }

    @objc private func done() {
        dismissKeyboard()
        guard customer?.displayName?.isEmpty == false, let draft,
              AXUtility.acceptDraft(draft, store: store, from: self, afterSave: { [settings] in
                  settings.advanceClientColorRotation()
              }) else { return }
        dismiss(animated: true)
    }

    @objc private func cancel() {
        dismissKeyboard()
        dismiss(animated: true)
    }

    private func askDelete(at indexPath: IndexPath) {
        let alert = UIAlertController(title: "Question".localized,
                                      message: "Do you wish to delete this customer?".localized,
                                      preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "Delete Client".localized, style: .destructive) { [weak self] _ in
            self?.deleteCustomer()
        })
        alert.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
        alert.popoverPresentationController?.sourceView = tableView
        alert.popoverPresentationController?.sourceRect = tableView.rectForRow(at: indexPath)
        present(alert, animated: true)
    }

    func deleteCustomer() {
        // A rejected deletion must leave the open edit draft intact.
        guard !newCustomer, let id = customer?.objectID, let deletion = store.editingContext(),
              let target = store.fetchObjectWithManagedObjectID(withChildContext: id, andContext: deletion) else { return }
        deletion.delete(target)
        guard AXUtility.acceptDraft(deletion, store: store, from: self, afterSave: nil) else { return }
        if let root = presentingViewController as? AXRootViewController,
           let tabs = root.contentViewController as? UITabBarController,
           let controllers = tabs.viewControllers, controllers.indices.contains(3),
           let navigation = controllers[3] as? UINavigationController {
            navigation.popViewController(animated: false)
        }
        dismiss(animated: true)
    }
}
