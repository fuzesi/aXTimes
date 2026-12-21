import UIKit

@objc(AXDisplaySubProjectTableViewController)
final class AXDisplaySubProjectTableViewController: UITableViewController {
    private enum Row: CaseIterable { case name, code, description, budget, remaining }
    private let descriptionID = NSStringFromClass(AXStandardTableViewCell.self)
    var subProject: Project?

    override init(style: UITableView.Style = .grouped) {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        SettingsStyle.configure(tableView, navigationItem)
        title = "Subproject Details".localized
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .edit, target: self,
                                                           action: #selector(edit))
        navigationItem.rightBarButtonItem?.tintColor = DetailPalette.teal
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        tableView.register(UINib(nibName: descriptionID, bundle: nil), forCellReuseIdentifier: descriptionID)
    }

    override func viewWillAppear(_ animated: Bool) {
        tableView.reloadData()
        super.viewWillAppear(animated)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        subProject?.parent?.useSubProjectsBudget?.boolValue == true ? Row.allCases.count : 3
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Row.allCases[indexPath.row] {
        case .name:
            return valueCell("Name".localized, subProject?.name)
        case .code:
            return valueCell("Code".localized, subProject?.code)
        case .description:
            let cell = tableView.dequeueReusableCell(withIdentifier: descriptionID, for: indexPath)
            if let description = cell as? AXStandardTableViewCell {
                EntryEditorStyle.labels(description.customTextLabel, description.customDetailTextLabel, active: false)
                description.customTextLabel.text = "Description".localized
                description.customDetailTextLabel.text = subProject?.projectDescription
            }
            return cell
        case .budget:
            let budget = subProject?.budget?.stringValueNumberFormatted().append(withWhiteSpace: "days".localized)
            return valueCell("Budget".localized, budget)
        case .remaining:
            return valueCell("Remaining Budget".localized, subProject?.remainingBudgetDaysTotalDisplayValue())
        }
    }

    private func valueCell(_ title: String, _ detail: String?) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Cell")
            ?? UITableViewCell(style: .value1, reuseIdentifier: "Cell")
        cell.selectionStyle = .none
        cell.textLabel?.text = title
        SettingsStyle.standard(cell)
        cell.detailTextLabel?.text = detail
        return cell
    }

    @objc private func edit() {
        if let page = editingPage() { present(page, animated: true) }
    }

    func editingPage() -> UINavigationController? {
        guard let subProject else { return nil }
        let editor = AXEditSubProjectTableViewController()
        editor.parentProject = subProject.parent
        editor.subProject = subProject
        editor.controllerTitle = "Edit Subproject".localized
        editor.newSubProject = false
        let navigation = UINavigationController(rootViewController: editor)
        navigation.extendedLayoutIncludesOpaqueBars = true
        return navigation
    }
}
