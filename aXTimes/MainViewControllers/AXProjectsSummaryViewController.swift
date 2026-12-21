import UIKit

@objc(AXProjectsSummaryViewController)
final class AXProjectsSummaryViewController: ProjectHierarchyController {
    override func viewDidLoad() {
        tableView = UITableView(frame: .zero, style: .insetGrouped)
        super.viewDidLoad()
        ReportStyle.configure(tableView)
        for id in ["ProjectSummaryTableViewCell", "ProjectSummarySubTableViewCell"] {
            tableView.register(UINib(nibName: id, bundle: nil), forCellReuseIdentifier: id)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuild()
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let (project, child) = rows[path.row]
        if child {
            let cell = tableView.dequeueReusableCell(withIdentifier: "ProjectSummarySubTableViewCell", for: path)
            cell.backgroundColor = ReportStyle.nested
            if let item = cell as? ProjectSummarySubTableViewCell {
                item.setExpandable(false)
                item.setProject(project)
            }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "ProjectSummaryTableViewCell", for: path)
        guard let item = cell as? ProjectSummaryTableViewCell else { return cell }
        item.setSecondaryColor(ReportStyle.nested)
        item.backgroundColor = .white
        let expandable = !project.sortedSubProjectsWithFilterActivated.isEmpty
        let open = expandable && expanded.contains(project)
        item.setExpandable(expandable)
        item.setExpanded(open)
        item.removeIndicatorView()
        if expandable, let button = item.getExpandButton() {
            button.transform = open ? CGAffineTransform(rotationAngle: .pi) : .identity
            button.addTarget(self, action: #selector(toggleButton(_:)), for: .touchUpInside)
            if open { item.addIndicatorView() }
        }
        item.setProject(project, isProjectSubproject: false)
        return item
    }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        toggle(path)
    }
}
