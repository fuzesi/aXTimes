import UIKit
import CoreData

@objc(AXGeneralSettingsTableViewController)
final class AXGeneralSettingsTableViewController: UITableViewController, UITextFieldDelegate,
    AXNumbersTextFieldTableViewCellProtocol, AXDefaultCommentViewControllerDelegate,
    AXWorkingWeekTableViewControllerProtocol {
    private enum Row { case week, hours, wage, comment, pause, project, format, currency, shake }
    private let sections: [[Row]] = [
        [.week, .hours, .wage], [.comment, .pause, .project], [.format, .currency], [.shake]
    ]
    private let sectionKeys = ["One", "Two", "Three", "Four"]
    private let settings = SettingsManager()
    private let numberID = NSStringFromClass(AXNumbersTextFieldTableViewCell.self)
    private let commentID = NSStringFromClass(AXStandardTableViewCell.self)
    private let switchID = NSStringFromClass(AXSwitchTableViewCell.self)
    private let formatID = "SegmentedControlCell"
    private var previousWage: NSDecimalNumber?
    private lazy var dismissTap = UITapGestureRecognizer(target: self, action: #selector(donePressed))

    override init(style: UITableView.Style = .grouped) {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        SettingsStyle.configure(tableView, navigationItem)
        title = "General".localized
        for id in [numberID, commentID, switchID, formatID] {
            tableView.register(UINib(nibName: id, bundle: nil), forCellReuseIdentifier: id)
        }
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "settingsGeneralSection\(sectionKeys[section])Header".localized
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "settingsGeneralSection\(sectionKeys[section])Footer".localized
    }

    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        switch sections[indexPath.section][indexPath.row] {
        case .hours, .wage, .shake:
            // Match UIKit’s previous 55-point fallback for vertically centered controls.
            return max(55, ceil(UIFont.preferredFont(forTextStyle: .body).lineHeight) + 16)
        default:
            return UITableView.automaticDimension
        }
    }

    private var projectName: String? {
        if settings.isCheckinSettingNoProject { return "No project".localized }
        if settings.isCheckinSettingLastProject { return "Last project".localized }
        return AXDataStore.sharedInstance().defaultProject()?.displayName()
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sections[indexPath.section][indexPath.row]
        switch row {
        case .hours, .wage:
            let cell = tableView.dequeueReusableCell(withIdentifier: numberID, for: indexPath)
            guard let input = cell as? AXNumbersTextFieldTableViewCell else { return cell }
            SettingsStyle.input(input)
            input.customTextLabel.text = row == .hours ? "Hours per day".localized : "Hourly wage".localized
            input.textField.text = row == .hours ? settings.hoursPerDayDisplayValue : settings.hourlyWageDisplayValue
            input.textField.tag = row == .hours ? 0 : 1
            input.delegate = self
            input.textField.delegate = self
            input.textField.addTarget(self, action: #selector(saveNumber(_:)), for: .editingChanged)
            return input
        case .comment:
            let cell = tableView.dequeueReusableCell(withIdentifier: commentID, for: indexPath)
            guard let comment = cell as? AXStandardTableViewCell else { return cell }
            SettingsStyle.label(comment.customTextLabel)
            SettingsStyle.label(comment.customDetailTextLabel, value: true)
            comment.selectionStyle = .default
            comment.customTextLabel.text = "Comment".localized
            comment.customDetailTextLabel.text = settings.defaultComment
            comment.accessoryType = .disclosureIndicator
            return comment
        case .shake:
            let cell = tableView.dequeueReusableCell(withIdentifier: switchID, for: indexPath)
            guard let option = cell as? AXSwitchTableViewCell else { return cell }
            SettingsStyle.toggle(option)
            option.customTextLabel.text = "Shake to undo".localized
            option.switchControl.isOn = settings.isShakeToUndo
            option.switchControl.addTarget(self, action: #selector(changeShake(_:)), for: .valueChanged)
            return option
        case .format:
            let cell = tableView.dequeueReusableCell(withIdentifier: formatID, for: indexPath)
            guard let format = cell as? SegmentedControlCell else { return cell }
            SettingsStyle.label(format.customTextLabel)
            format.segmentedControl.selectedSegmentTintColor = DetailPalette.teal
            format.segmentedControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
            format.customTextLabel.text = "Time Format".localized
            let decimal = String(format: "8%@50h".localized, NumberFormatter().decimalSeparator ?? ".")
            format.segmentedControl.setTitle(decimal, forSegmentAt: TimeFormatting.default.rawValue)
            format.segmentedControl.setTitle("8h 30m".localized, forSegmentAt: TimeFormatting.hhmm.rawValue)
            format.segmentedControl.selectedSegmentIndex = settings.timeFormatting.rawValue
            format.segmentedControl.addTarget(self, action: #selector(changeFormat(_:)), for: .valueChanged)
            return format
        case .week: return detailCell("Working week".localized, "")
        case .pause: return detailCell("Pause".localized, settings.isDefaultPause ? "On".localized : "Off".localized)
        case .project: return detailCell("Project".localized, projectName)
        case .currency: return detailCell("Currency".localized, settings.currencyIso)
        }
    }

    private func detailCell(_ title: String, _ detail: String?) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Value")
            ?? UITableViewCell(style: .value1, reuseIdentifier: "Value")
        cell.textLabel?.text = title
        SettingsStyle.standard(cell)
        cell.detailTextLabel?.text = detail
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let page: UIViewController
        switch sections[indexPath.section][indexPath.row] {
        case .week:
            let week = AXWorkingWeekTableViewController()
            week.delegate = self
            week.hidesBottomBarWhenPushed = true
            page = week
        case .currency:
            page = CurrencyTableViewController(style: .plain)
        case .comment:
            let comment = AXDefaultCommentViewController()
            comment.delegate = self
            comment.controllerTitle = "Default Comment".localized
            comment.initialString = settings.defaultComment
            page = comment
        case .pause:
            guard let context = AXDataStore.sharedInstance()?.managedObjectContext else { return }
            page = AXDefaultPauseTableViewController.editor(context: context)
        case .project:
            let project = AXProjectCheckinSettingsViewController()
            project.controllerTitle = "Projects".localized
            project.firstSectionFooterTitle = "settingsDefaultProjectFooter".localized
            page = project
        default: return
        }
        navigationController?.pushViewController(page, animated: true)
    }

    @objc private func changeShake(_ sender: UISwitch) { settings.isShakeToUndo = sender.isOn }

    @objc private func changeFormat(_ sender: UISegmentedControl) {
        if let value = TimeFormatting(rawValue: sender.selectedSegmentIndex) { settings.timeFormatting = value }
    }

    func setStringFromTextView(_ text: String?) { settings.defaultComment = text ?? "" }

    func textFieldShouldBeginEditing(_ textField: UITextField) -> Bool {
        previousWage = settings.hourlyWage
        if dismissTap.view == nil { view.addGestureRecognizer(dismissTap) }
        return true
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        view.removeGestureRecognizer(dismissTap)
        saveNumber(textField)
        if let previousWage, previousWage.compare(settings.hourlyWage) != .orderedSame {
            offerActiveEntryUpdate()
        }
        previousWage = nil
        if let cell = tableView.visibleCells.first(where: { textField.isDescendant(of: $0) }),
           let path = tableView.indexPath(for: cell) {
            tableView.reloadRows(at: [path], with: .automatic)
        }
    }

    func donePressed() { view.endEditing(false) }

    static func roundedInput(_ text: String) -> NSNumber {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        formatter.minimumFractionDigits = 2
        formatter.roundingIncrement = 0.01
        formatter.roundingMode = .halfUp
        guard let number = formatter.number(from: (text as NSString).trim()),
              let formatted = formatter.string(from: number) else { return 0 }
        return formatter.number(from: formatted) ?? 0
    }

    @objc private func saveNumber(_ field: UITextField) {
        let value = Self.roundedInput(field.text ?? "")
        if field.tag == 0 { settings.hoursPerDay = value }
        if field.tag == 1 { settings.hourlyWage = value.decimalNumber }
    }

    private func offerActiveEntryUpdate() {
        guard let entry = AXDataStore.sharedInstance().previousDayEntry(withCheckinLesser: Date()),
              entry.checkOutTime == nil else { return }
        let message = "Do you wish to take over the changes for the currently active entry?"
        let alert = UIAlertController(title: "Question".localized, message: message.localized, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Yes".localized, style: .default) { [settings] _ in
            entry.hourlyWage = settings.hourlyWage
        })
        alert.addAction(UIAlertAction(title: "No".localized, style: .cancel))
        present(alert, animated: true)
    }

    func trySaveWorkWeekSetting(_ week: NSMutableArray?) {
        guard let days = week as? [NSNumber], days.count == 7, days != settings.workingWeek else { return }
        let message = "Do you wish to take over the changes for the entire calendar or only starting from today?"
        let alert = UIAlertController(title: "Question".localized, message: message.localized, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "From today".localized, style: .default) { [self] _ in
            applyWeek(days, fromToday: true)
        })
        alert.addAction(UIAlertAction(title: "Entire calendar".localized, style: .default) { [self] _ in
            applyWeek(days, fromToday: false)
        })
        present(alert, animated: true)
    }

    private func applyWeek(_ days: [NSNumber], fromToday: Bool) {
        guard let store = AXDataStore.sharedInstance(), let context = store.managedObjectContext else { return }
        if fromToday {
            let yesterday = Date().addingTimeInterval(-86400)
            var failed = false
            let latest = store.getLatestWorkingWeekSetting(for: yesterday, readFailed: &failed)
            guard !failed else { return }
            let formatter = DateFormatter()
            formatter.locale = .current
            formatter.dateFormat = "YYYY_MM_dd"
            if let latest, latest.validUntilString == formatter.string(from: yesterday) {
                if latest.isWorkingWeekEqual(workingWeekArray: days) { context.delete(latest) }
            } else {
                let entry = context.newWorkingWeekSettingEntity(withValidUntilDate: yesterday)
                entry.configure(withWorkingWeek: settings.workingWeek)
            }
        } else {
            do {
                for entry in try context.fetch(WorkingWeekSetting.fetchRequest()) { context.delete(entry) }
            } catch {
                store.reportReadFailure(error as NSError)
                return
            }
        }
        settings.workingWeek = days
    }
}
