import UIKit
import CoreData

@MainActor @objc protocol AXProjectCheckinSettingsViewControllerProtocol: NSObjectProtocol {
    func projectSelectionChanged(_ project: Project)
    func relevantProject() -> Project?
    func projectStart() -> Date
    func projectEnd() -> Date
}

@MainActor @objc protocol AXInitiateCheckInOnSpecificProjectProtocol: NSObjectProtocol {
    @objc(triggerCheckInOnProject:)
    func triggerCheckIn(on project: Project)
}

@objc(AXProjectCheckinSettingsViewController)
final class AXProjectCheckinSettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate,
    @MainActor NSFetchedResultsControllerDelegate {
    @objc weak var projectSelectionDelegate: AXProjectCheckinSettingsViewControllerProtocol?
    @objc weak var checkInOnProjectDelegate: AXInitiateCheckInOnSpecificProjectProtocol?
    @objc var childContext: NSManagedObjectContext?
    @objc var controllerTitle: String?
    @objc var firstSectionFooterTitle: String?
    @objc var doneButtonTitle: String?
    @objc var isShowCancelAndDone = false
    var isOldDataImport = false
    var selectedProjectBlock: ((Project) -> Void)?

    @objc private let tableView = UITableView(frame: .zero, style: .grouped)
    @objc var fetchedResultsController: NSFetchedResultsController<NSFetchRequestResult>?
    private let settings = SettingsManager()
    private let store: AXDataStore = AXDataStore.sharedInstance()
    private let cellID = "ColorSimpleProjectListTableViewCell"
    private let secondary = UIColor(red: 240/255, green: 240/255, blue: 240/255, alpha: 1)
    private enum Choice: Equatable { case unset, none, last, project(Project) }
    private var selection = Choice.unset
    private var expanded = Set<Project>()
    private var rows: [(project: Project, child: Bool)] = []
    private var projects: [Project] { fetchedResultsController?.fetchedObjects as? [Project] ?? [] }
    private var selectingEntry: Bool { projectSelectionDelegate != nil || checkInOnProjectDelegate != nil }
    private var context: NSManagedObjectContext? { childContext ?? store.managedObjectContext }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = controllerTitle
        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        tableView.dataSource = self
        tableView.delegate = self
        if isShowCancelAndDone {
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: doneButtonTitle, style: .done, target: self, action: #selector(done))
            navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        }
        tableView.register(UINib(nibName: cellID, bundle: nil), forCellReuseIdentifier: cellID)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        if projectSelectionDelegate == nil && !isOldDataImport { settings.defaultProjectCheck() }
        if fetchedResultsController == nil {
            if let delegate = projectSelectionDelegate {
                fetchedResultsController = store.runningProjects(context, withinStart: delegate.projectStart(), andEnd: delegate.projectEnd())
            } else if isOldDataImport {
                fetchedResultsController = store.getAllActiveProjects(with: context)
            } else {
                fetchedResultsController = store.runningProjects(context, withinStart: nil, andEnd: nil)
            }
        }
        fetchedResultsController?.delegate = self
        initializeSelection()
        rebuild()
    }

    private func initializeSelection() {
        if let delegate = projectSelectionDelegate {
            selection = choice(for: delegate.relevantProject())
        } else if settings.isCheckinSettingNoProject {
            selection = .none
        } else if settings.isCheckinSettingLastProject {
            selection = selectingEntry || isOldDataImport ? choice(for: store.lastProjectCheckedInOn()) : .last
        } else {
            for project in projects {
                if project.defaultProject?.boolValue == true { selection = .project(project) }
                for child in project.sortedSubProjects where child.defaultProject?.boolValue == true {
                    selection = .project(child)
                }
            }
        }
        if case let .project(item) = selection, let parent = item.parent { expanded.insert(parent) }
    }

    private func choice(for project: Project?) -> Choice {
        guard let project, !project.isBasic else { return .none }
        return .project(project)
    }

    private func rebuild() {
        let parents = projects
        expanded.formIntersection(parents)
        rows.removeAll(keepingCapacity: true)
        for project in parents {
            rows.append((project, false))
            if expanded.contains(project) {
                rows.append(contentsOf: project.sortedSubProjects.map { ($0, true) })
            }
        }
        if case let .project(item) = selection, item.isDeleted || item.managedObjectContext == nil {
            selection = .unset
        }
        navigationItem.rightBarButtonItem?.isEnabled = selection != .unset
    }

    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        rebuild()
        tableView.reloadData()
    }

    func numberOfSections(in tableView: UITableView) -> Int { 2 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return selectingEntry || isOldDataImport ? 1 : 2 }
        return rows.count
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 1 ? firstSectionFooterTitle ?? "" : ""
    }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        if path.section == 0 {
            let id = "ProjectSelectionOption"
            let cell = tableView.dequeueReusableCell(withIdentifier: id) ?? UITableViewCell(style: .default, reuseIdentifier: id)
            cell.textLabel?.text = path.row == 0 ? "No project".localized : "Last project".localized
            cell.accessoryType = selection == (path.row == 0 ? .none : .last) ? .checkmark : .none
            return cell
        }
        let row = rows[path.row]
        let project = row.project
        let accessory: UITableViewCell.AccessoryType = selection == .project(project) ? .checkmark : .none
        if row.child {
            let id = "ProjectSelectionChild"
            let cell = tableView.dequeueReusableCell(withIdentifier: id) ?? UITableViewCell(style: .default, reuseIdentifier: id)
            cell.backgroundColor = secondary
            cell.textLabel?.text = project.name
            cell.accessoryType = accessory
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: cellID, for: path)
        guard let item = cell as? ColorSimpleProjectListTableViewCell else { return cell }
        item.setSecondaryColor(secondary)
        item.customTextLabel.text = project.name
        item.colorView.backgroundColor = project.color
        let expandable = (project.subProjects?.count ?? 0) > 0
        let isOpen = expandable && expanded.contains(project)
        item.accessoryType = expandable ? .none : accessory
        item.setExpandable(expandable)
        item.setExpanded(isOpen)
        item.removeIndicatorView()
        if expandable, let button = item.getExpandButton() {
            button.transform = isOpen ? CGAffineTransform(rotationAngle: .pi) : .identity
            button.removeTarget(self, action: #selector(toggleButton(_:)), for: .touchUpInside)
            button.addTarget(self, action: #selector(toggleButton(_:)), for: .touchUpInside)
            if isOpen { item.addIndicatorView() }
        }
        return item
    }

    @objc private func toggleButton(_ button: UIButton) {
        let point = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: tableView)
        guard let path = tableView.indexPathForRow(at: point), path.section == 1,
              rows.indices.contains(path.row) else { return }
        toggle(rows[path.row].project)
    }

    private func toggle(_ project: Project) {
        if expanded.remove(project) == nil { expanded.insert(project) }
        rebuild()
        tableView.reloadSections(IndexSet(integer: 1), with: .none)
    }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        let next: Choice
        if path.section == 0 {
            next = path.row == 0 ? .none : .last
        } else {
            guard rows.indices.contains(path.row) else { return }
            let row = rows[path.row]
            if !row.child && (row.project.subProjects?.count ?? 0) > 0 {
                toggle(row.project)
                return
            }
            next = .project(row.project)
        }
        guard next != selection else { return }
        selection = next
        navigationItem.rightBarButtonItem?.isEnabled = true
        if let delegate = projectSelectionDelegate, let selected = getSelectedProject() {
            delegate.projectSelectionChanged(selected)
        } else if !selectingEntry && !isOldDataImport {
            saveDefault()
        }
        tableView.reloadData()
    }

    private func saveDefault() {
        guard let basic = store.getBasicProject(with: context) else { initializeSelection(); return }
        settings.isCheckinSettingNoProject = selection == .none
        settings.isCheckinSettingLastProject = selection == .last
        basic.defaultProject = NSNumber(value: selection == .none)
        for project in projects {
            project.defaultProject = NSNumber(value: selection == .project(project))
            for child in project.sortedSubProjects {
                child.defaultProject = NSNumber(value: selection == .project(child))
            }
        }
    }

    @objc func getSelectedProject() -> Project? {
        switch selection {
        case .none: return store.getBasicProject(with: context)
        case .project(let item): return item.isDeleted ? nil : item
        default: return nil
        }
    }

    @objc private func done() {
        guard let project = getSelectedProject() else { return }
        checkInOnProjectDelegate?.triggerCheckIn(on: project)
        dismiss(animated: true) { [selectedProjectBlock] in selectedProjectBlock?(project) }
    }

    @objc private func cancel() { dismiss(animated: true) }
}
