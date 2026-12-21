import UIKit

@MainActor @objc protocol AXTimeUnitSettingsTableViewControllerDelegate: NSObjectProtocol {
    func setSelectedTimeUnit(_ timeUnitInMinutes: UInt)
}

@MainActor @objc protocol AXRoundingSettingsTableViewControllerDelegate: NSObjectProtocol {
    func setSelectedRoundingBehaviour(_ roundingBehaviour: RoundingBehaviour)
}

/// A grouped list with exactly one selection, shared by project, report and export settings.
class SettingsChoiceTableViewController: UITableViewController {
    fileprivate var labels: [String] = []
    fileprivate var selectedRow: Int?

    override init(style: UITableView.Style = .grouped) {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        SettingsStyle.configure(tableView, navigationItem)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Cell")
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        labels.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Cell", for: indexPath)
        SettingsStyle.standard(cell)
        cell.textLabel?.text = labels[indexPath.row]
        cell.accessoryType = selectedRow == indexPath.row ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        selectedRow = indexPath.row
        tableView.toggleCheckmark(indexPath)
        selected(indexPath.row)
    }

    fileprivate func selected(_ row: Int) {}
}

@objc(AXTimeUnitSettingsTableViewController)
final class AXTimeUnitSettingsTableViewController: SettingsChoiceTableViewController {
    @objc weak var delegate: AXTimeUnitSettingsTableViewControllerDelegate?
    @objc var initialValue: UInt = 0
    private let minutes: [UInt] = [1, 5, 10, 15, 30]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = LocalizationConstants.timeUnit
        let formatter = NumberFormatter()
        labels = minutes.map { value in
            let number = formatter.string(from: NSNumber(value: value)) ?? String(value)
            return number.append(withWhiteSpace: LocalizationConstants.minuteShort)
        }
        selectedRow = minutes.firstIndex(of: initialValue)
    }

    override func selected(_ row: Int) {
        delegate?.setSelectedTimeUnit(minutes[row])
    }
}

@objc(AXRoundingSettingsTableViewController)
final class AXRoundingSettingsTableViewController: SettingsChoiceTableViewController {
    @objc weak var delegate: AXRoundingSettingsTableViewControllerDelegate?
    @objc var initialValue: RoundingBehaviour = .default

    override func viewDidLoad() {
        super.viewDidLoad()
        title = LocalizationConstants.rounding
        labels = GlobalConstants.roundingBehaviourNames
        selectedRow = Int(initialValue.rawValue)
    }

    override func selected(_ row: Int) {
        guard let value = RoundingBehaviour(rawValue: UInt(row)) else { return }
        delegate?.setSelectedRoundingBehaviour(value)
    }
}

@objc(AXDecimalSeparatorTableViewController)
final class AXDecimalSeparatorTableViewController: SettingsChoiceTableViewController {
    private let settings = SettingsManager()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Decimal Separator".localized
        labels = settings.decimalSeparators.map { value in
            guard value == GlobalConstants.nullString else { return value }
            return "\(LocalizationConstants.system) (\(NumberFormatter().decimalSeparator ?? ""))"
        }
        selectedRow = settings.decimalSeparators.firstIndex(of: settings.exportDecimalSeparator)
    }

    override func selected(_ row: Int) {
        settings.exportDecimalSeparator = settings.decimalSeparators[row]
    }
}
