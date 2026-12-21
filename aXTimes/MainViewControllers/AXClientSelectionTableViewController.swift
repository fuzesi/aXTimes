import UIKit
import CoreData

@objc(AXClientSelectionTableViewController)
final class AXClientSelectionTableViewController: CustomerListViewController {
    @objc var project: Project?

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let context = project?.managedObjectContext else { return }
        loadCustomers(in: context, section: 1)
        if let parent = context.parent {
            NotificationCenter.default.addObserver(self, selector: #selector(parentDidSave(_:)),
                                                   name: .NSManagedObjectContextDidSave, object: parent)
        }
    }

    // Merge customers added in the modal editor after the parent has finished saving.
    @objc private func parentDidSave(_ notification: Notification) {
        Task { @MainActor [weak self] in
            self?.project?.managedObjectContext?.mergeChanges(fromContextDidSave: notification)
        }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : customerCount
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let id = indexPath.section == 0 ? "NoClient" : "Client"
        let cell = tableView.dequeueReusableCell(withIdentifier: id)
            ?? UITableViewCell(style: .default, reuseIdentifier: id)
        SettingsStyle.standard(cell)
        if indexPath.section == 0 {
            cell.textLabel?.text = "No Client".localized
            cell.accessoryType = project?.customer == nil ? .checkmark : .none
        } else if let item = customer(at: indexPath) {
            cell.backgroundColor = .white
            cell.selectionStyle = .none
            cell.textLabel?.text = item.displayName
            cell.imageView?.image = UIImage(systemName: "circle.fill")?.withTintColor(item.color, renderingMode: .alwaysOriginal)
            cell.accessoryType = project?.customer === item ? .checkmark : .none
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let project else { return }
        if indexPath.section == 0 {
            project.customer = nil
        } else if let item = customer(at: indexPath) {
            project.customer = item
        } else {
            return
        }
        tableView.toggleCheckmark(indexPath)
    }
}
