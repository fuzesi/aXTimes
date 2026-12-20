import UIKit
import CoreData

class ProjectHierarchyController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    var filtering: Bool { false }
    var section: Int { filtering ? 1 : 0 }
    let secondary = UIColor(red: 240/255, green: 240/255, blue: 240/255, alpha: 1)
    @objc lazy var tableView = UITableView(frame: .zero, style: filtering ? .plain : .grouped)
    @objc var fetchedResultsController: NSFetchedResultsController<NSFetchRequestResult>? {
        didSet { if isViewLoaded && oldValue !== fetchedResultsController { reload() } }
    }
    var projects: [Project] { fetchedResultsController?.fetchedObjects as? [Project] ?? [] }
    var expanded = Set<Project>()
    var rows: [(project: Project, child: Bool)] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        tableView.separatorStyle = .none
        tableView.delegate = self
        tableView.dataSource = self
        rebuild()
    }

    func rebuild() {
        expanded.formIntersection(projects)
        rows.removeAll(keepingCapacity: true)
        for project in projects {
            rows.append((project, false))
            if expanded.contains(project) {
                let children = filtering ? project.sortedSubProjects : project.sortedSubProjectsWithFilterActivated
                rows.append(contentsOf: children.map { ($0, true) })
            }
        }
    }

    @objc func reload() {
        expanded.removeAll()
        rebuild()
        tableView.reloadData()
    }

    func numberOfSections(in tableView: UITableView) -> Int { section + 1 }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == self.section ? rows.count : 4
    }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        preconditionFailure("Missing project row implementation")
    }

    @objc func toggleButton(_ sender: UIButton) {
        let point = sender.convert(CGPoint(x: sender.bounds.midX, y: sender.bounds.midY), to: tableView)
        if let path = tableView.indexPathForRow(at: point) { toggle(path) }
    }

    func toggle(_ path: IndexPath) {
        guard path.section == section, rows.indices.contains(path.row), !rows[path.row].child else { return }
        let project = rows[path.row].project
        if !filtering && project.sortedSubProjectsWithFilterActivated.isEmpty { return }
        if expanded.remove(project) == nil { expanded.insert(project) }
        rebuild()
        tableView.reloadSections(IndexSet(integer: section), with: .none)
    }
}

@objc(AXLeftMenuViewController)
final class AXLeftMenuViewController: ProjectHierarchyController {
    override var filtering: Bool { true }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Filter".localized
        tableView.isOpaque = false
        tableView.backgroundColor = .clear
        tableView.backgroundView = nil
        tableView.register(UINib(nibName: "AXProjectFilterCell", bundle: nil), forCellReuseIdentifier: "AXProjectFilterCell")
        if fetchedResultsController == nil { fetchedResultsController = AXDataStore.sharedInstance().getAllProjects() }
        NotificationCenter.default.addObserver(self, selector: #selector(saved(_:)), name: .NSManagedObjectContextDidSave,
                                               object: AXDataStore.sharedInstance().managedObjectContext)
    }

    @objc private func saved(_ notification: Notification) {
        func hasProjects(_ key: String) -> Bool {
            (notification.userInfo?[key] as? Set<NSManagedObject>)?.contains { $0 is Project } == true
        }
        if hasProjects(NSInsertedObjectsKey) || hasProjects(NSDeletedObjectsKey) {
            let open = expanded
            fetchedResultsController = AXDataStore.sharedInstance().getAllProjects()
            expanded = open
        } else if !hasProjects(NSUpdatedObjectsKey) { return }
        rebuild()
        tableView.reloadData()
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Options".localized : "Projects".localized
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        if path.section == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "FilterOption") ?? UITableViewCell(style: .default, reuseIdentifier: "FilterOption")
            cell.textLabel?.text = ["All_projects", "Active", "Inactive", "None"][path.row].localized
            return cell
        }
        let (project, child) = rows[path.row]
        if child {
            let cell = tableView.dequeueReusableCell(withIdentifier: "FilterSubproject") ?? UITableViewCell(style: .default, reuseIdentifier: "FilterSubproject")
            cell.backgroundColor = secondary
            cell.textLabel?.text = project.name
            cell.accessoryType = project.isFilterActive ? .checkmark : .none
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "AXProjectFilterCell", for: path)
        guard let item = cell as? AXProjectFilterCell else { return cell }
        item.setSecondaryColor(secondary)
        item.tintColor = project.isFilterActive ? ColorPalette.signature : .lightGray
        item.customTextLabel.text = project.displayName()
        item.colorView.backgroundColor = project.color
        item.setExpandable((project.subProjects?.count ?? 0) > 0)
        item.accessoryType = project.isFilterActive || project.isFilterActiveForAtLeastOneSubProject ? .checkmark : .none
        item.setExpanded(expanded.contains(project))
        item.removeIndicatorView()
        item.expandButton.imageView?.transform = item.isExpanded() ? CGAffineTransform(rotationAngle: .pi) : .identity
        if item.isExpanded() { item.addIndicatorView() }
        item.expandButton.addTarget(self, action: #selector(toggleButton(_:)), for: .touchUpInside)
        item.expandButton.isEnabled = item.isExpandable()
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        if path.section == 0 {
            for project in projects {
                let active = path.row == 0 || (path.row == 1 && project.isRunning) || (path.row == 2 && !project.isRunning)
                project.configureFilter(active)
            }
        } else {
            let (project, child) = rows[path.row]
            project.configureFilter(!(project.isFilterActive || (!child && project.isFilterActiveForAtLeastOneSubProject)))
        }
        tableView.reloadData()
    }
}
