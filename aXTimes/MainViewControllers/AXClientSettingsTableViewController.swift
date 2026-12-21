import UIKit
import CoreData

/// Both lists show active customers, but a project draft has its own managed object context.
class CustomerListViewController: UITableViewController, @MainActor NSFetchedResultsControllerDelegate {
    private var results: NSFetchedResultsController<NSFetchRequestResult>?
    private var customerSection = 0

    override init(style: UITableView.Style = .grouped) {
        super.init(style: style)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Clients".localized
        navigationItem.rightBarButtonItem = tableView.style == .insetGrouped
            ? SettingsStyle.addButton("New Client".localized, target: self, action: #selector(addCustomer))
            : UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addCustomer))
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
    }

    func loadCustomers(in context: NSManagedObjectContext, section: Int) {
        customerSection = section
        results = AXDataStore.sharedInstance().getAllActiveCustomers(with: context)
        results?.delegate = self
    }

    var customerCount: Int { results?.fetchedObjects?.count ?? 0 }

    func customer(at path: IndexPath) -> Customer? {
        guard path.section == customerSection, path.row < customerCount else { return nil }
        return results?.object(at: IndexPath(row: path.row, section: 0)) as? Customer
    }

    @objc private func addCustomer() {
        let editor = AXEditCustomerTableViewController()
        editor.newCustomer = true
        let navigation = UINavigationController(rootViewController: editor)
        navigation.extendedLayoutIncludesOpaqueBars = true
        if customerSection == 1 { navigation.navigationBar.isTranslucent = true }
        present(navigation, animated: true)
    }

    func controllerWillChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        tableView.beginUpdates()
    }

    func controller(_ controller: NSFetchedResultsController<NSFetchRequestResult>, didChange object: Any,
                    at indexPath: IndexPath?, for type: NSFetchedResultsChangeType, newIndexPath: IndexPath?) {
        let old = indexPath.map { IndexPath(row: $0.row, section: customerSection) }
        let new = newIndexPath.map { IndexPath(row: $0.row, section: customerSection) }
        switch type {
        case .insert:
            if let new { tableView.insertRows(at: [new], with: .fade) }
        case .delete:
            if let old { tableView.deleteRows(at: [old], with: .fade) }
        case .move:
            if let old, let new {
                tableView.deleteRows(at: [old], with: .fade)
                tableView.insertRows(at: [new], with: .fade)
            }
        case .update:
            if let old { tableView.reloadRows(at: [old], with: .none) }
        @unknown default: break
        }
    }

    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        tableView.endUpdates()
    }
}

@objc(AXClientSettingsTableViewController)
final class AXClientSettingsTableViewController: CustomerListViewController {
    private let cellID = "ColorLeftSideTableViewCell"
    private let context: NSManagedObjectContext

    init(context: NSManagedObjectContext = AXDataStore.sharedInstance().managedObjectContext) {
        self.context = context
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        context = AXDataStore.sharedInstance().managedObjectContext
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        SettingsStyle.configure(tableView, navigationItem)
        tableView.register(UINib(nibName: cellID, bundle: nil), forCellReuseIdentifier: cellID)
        loadCustomers(in: context, section: 0)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        let count = customerCount
        if count == 0 {
            tableView.setupHintView(withText: "AddClientsHint".localized)
            SettingsStyle.label(tableView.backgroundView as? UILabel)
        }
        else { tableView.resetHintView() }
        return count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: cellID, for: indexPath)
        guard let item = cell as? ColorLeftSideTableViewCell, let customer = customer(at: indexPath) else { return cell }
        item.accessoryType = .disclosureIndicator
        SettingsStyle.label(item.customTextLabel)
        item.customDetailTextLabel.text = ""
        item.customTextLabel.text = customer.displayName
        item.colorView.backgroundColor = customer.color
        return item
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !isEditing, let customer = customer(at: indexPath) else { return }
        let details = DisplayClientTableViewController(style: .grouped)
        details.customer = customer
        navigationController?.pushViewController(details, animated: true)
    }
}
