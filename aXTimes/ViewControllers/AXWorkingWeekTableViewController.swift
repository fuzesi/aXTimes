import UIKit

@MainActor @objc protocol AXWorkingWeekTableViewControllerProtocol: NSObjectProtocol {
    func trySaveWorkWeekSetting(_ week: NSMutableArray?)
}

@objc(AXWorkingWeekTableViewController)
final class AXWorkingWeekTableViewController: UITableViewController {
    @objc weak var delegate: AXWorkingWeekTableViewControllerProtocol?
    private var weekdays: [String] = []
    private var workingWeek: [NSNumber] = []

    override init(style: UITableView.Style = .grouped) {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        SettingsStyle.configure(tableView, navigationItem)
        title = "Working week".localized
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Locale.preferredLanguages.first ?? Locale.current.identifier)
        let symbols = formatter.weekdaySymbols ?? Calendar.current.weekdaySymbols
        // Working-week settings always start with Monday, even in Sunday-first regions.
        weekdays = Array(symbols.dropFirst()) + symbols.prefix(1)
        workingWeek = SettingsManager().workingWeek
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Cell")
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // The parent decides when the changed schedule takes effect.
        delegate?.trySaveWorkWeekSetting(NSMutableArray(array: workingWeek))
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        min(weekdays.count, workingWeek.count)
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Cell", for: indexPath)
        cell.backgroundColor = .white
        SettingsStyle.standard(cell)
        cell.textLabel?.text = weekdays[indexPath.row]
        cell.accessoryType = workingWeek[indexPath.row].boolValue ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        workingWeek[indexPath.row] = NSNumber(value: !workingWeek[indexPath.row].boolValue)
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "settingsWorkingWeekFooter".localized
    }
}
