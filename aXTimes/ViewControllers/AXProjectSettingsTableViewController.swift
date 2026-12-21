import UIKit
import CoreData

@objc(AXProjectSettingsTableViewController)
final class AXProjectSettingsTableViewController: UITableViewController, @MainActor NSFetchedResultsControllerDelegate {
    private let store: AXDataStore
    private let cellID = "ColorProjectListTableViewCell"
    private var results: NSFetchedResultsController<NSFetchRequestResult>?
    private var sections: [[Project]] = [[]]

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
        SettingsStyle.configure(tableView, navigationItem)
        title = "Projects".localized
        navigationItem.rightBarButtonItem = SettingsStyle.addButton("New Project".localized, target: self, action: #selector(addProject))
        tableView.register(UINib(nibName: cellID, bundle: nil), forCellReuseIdentifier: cellID)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = UITableView.automaticDimension
        refreshProjects()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshProjects()
    }

    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        refreshProjects()
    }

    private func refreshProjects() {
        if results == nil {
            results = store.getAllProjectsWithoutBasic()
            results?.delegate = self
        }
        // Keep the fetch order and use the same section mapping for rendering and selection.
        var active: [Project] = []
        var inactive: [Project] = []
        for project in results?.fetchedObjects as? [Project] ?? [] {
            if project.isRunning { active.append(project) }
            else { inactive.append(project) }
        }
        if active.isEmpty && inactive.isEmpty {
            sections = [[]]
            tableView.setupHintView(withText: "AddProjectsHint".localized)
            SettingsStyle.label(tableView.backgroundView as? UILabel)
        } else {
            sections = [active, inactive]
            tableView.resetHintView()
        }
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard sections.count == 2 else { return "" }
        return section == 0 ? "Active".localized : "Inactive".localized
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard sections.count == 2 else { return "" }
        return section == 0 ? "Active_projects_description".localized : "Inactive_projects_description".localized
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool { false }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: cellID, for: indexPath)
        cell.accessoryType = .disclosureIndicator
        if let item = cell as? ColorProjectListTableViewCell {
            item.setProject(sections[indexPath.section][indexPath.row])
            SettingsStyle.label(item.customTextLabel)
            SettingsStyle.label(item.customDetailTextLabel, value: true)
            SettingsStyle.label(item.customDetailTwoTextLabel, value: true)
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !isEditing else { return }
        let details = AXDisplayProjectTableViewController(style: .grouped)
        details.project = sections[indexPath.section][indexPath.row]
        navigationController?.pushViewController(details, animated: true)
    }

    @objc private func addProject() {
        let unlocked = IAPProducts.store.isProductPurchased(IAPProducts.projects)
        if let page = creationPage(unlocked: unlocked) { present(page, animated: true) }
    }

    func creationPage(unlocked: Bool) -> UIViewController? {
        // The purchase limit counts all top-level projects, including the hidden basic project.
        guard let projects = store.getAllProjects() else { return nil }
        if !unlocked && (projects.fetchedObjects?.count ?? 0) > 2 {
            let alert = UIAlertController(title: "premiumFeatures".localized, message: "premiumFeatureInfo".localized,
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "buy".localized, style: .default) { [weak self] _ in
                guard let navigation = self?.navigationController else { return }
                navigation.popViewController(animated: true)
                navigation.pushViewController(ProductsViewController(), animated: true)
            })
            alert.addAction(UIAlertAction(title: "OK".localized, style: .cancel))
            return alert
        }
        let editor = AXEditProjectTableViewController()
        editor.controllerTitle = "New Project".localized
        editor.newProject = true
        let navigation = UINavigationController(rootViewController: editor)
        navigation.extendedLayoutIncludesOpaqueBars = true
        return navigation
    }
}
