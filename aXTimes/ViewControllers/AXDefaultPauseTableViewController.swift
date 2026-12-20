import UIKit
import CoreData

@objc(AXDefaultPauseTableViewController)
final class AXDefaultPauseTableViewController: UITableViewController {
    @IBOutlet private var defaultPauseLabel: UILabel!
    @IBOutlet private var defaultPauseSwitch: UISwitch!
    @IBOutlet private var startCell: UITableViewCell!
    @IBOutlet private var endCell: UITableViewCell!
    @IBOutlet private var startPicker: UIDatePicker!
    @IBOutlet private var endPicker: UIDatePicker!
    @IBOutlet private var exceptionsTableViewCell: UITableViewCell!

    private let settings = SettingsManager()
    private let formatter = DateFormatter()
    private var expandedRow: Int?
    private var weekday: (index: Int, name: String)?
    private var context: NSManagedObjectContext!

    static func editor(context: NSManagedObjectContext, weekday: (index: Int, name: String)? = nil)
        -> AXDefaultPauseTableViewController {
        let board = UIStoryboard(name: "MainStoryboard", bundle: nil)
        let editor: AXDefaultPauseTableViewController = board.instantiateViewController(
            identifier: NSStringFromClass(self))
        editor.context = context
        editor.weekday = weekday
        return editor
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let title = "Default pause".localized
        navigationItem.title = title
        defaultPauseLabel.text = weekday.map { "\(title): \($0.name)" } ?? title
        startCell.textLabel?.text = "Start".localized
        endCell.textLabel?.text = "End".localized
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Reset".localized, style: .plain,
                                                           target: self, action: #selector(reset))
        formatter.dateFormat = "HH:mm"
        defaultPauseSwitch.onTintColor = .green
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        for label in [defaultPauseLabel, startCell.textLabel, startCell.detailTextLabel, endCell.textLabel,
                      endCell.detailTextLabel, exceptionsTableViewCell.textLabel, exceptionsTableViewCell.detailTextLabel] {
            label?.font = .preferredFont(forTextStyle: .body)
            label?.adjustsFontForContentSizeCategory = true
        }
        if context == nil { context = AXDataStore.sharedInstance().managedObjectContext }
        var start = settings.defaultPauseStart
        var end = settings.defaultPauseEnd
        if let weekday {
            do {
                let entry = try exception(for: weekday.index)
                defaultPauseSwitch.isOn = entry != nil
                if let entry {
                    if let from = entry.start, let to = entry.end {
                        start = from as Date
                        end = to as Date
                    } else {
                        start = settings.initialPauseStart
                        end = settings.initialPauseEnd
                        entry.start = start as NSDate
                        entry.end = end as NSDate
                    }
                }
            } catch {
                AXDataStore.sharedInstance()?.reportReadFailure(error as NSError)
                defaultPauseSwitch.isEnabled = false
            }
        } else {
            defaultPauseSwitch.isOn = settings.isDefaultPause
        }
        setTimes(start, end)
    }

    override func viewWillAppear(_ animated: Bool) {
        updateCount()
        super.viewWillAppear(animated)
    }

    private func setTimes(_ start: Date, _ end: Date) {
        startPicker.date = start
        endPicker.date = end
        startCell.detailTextLabel?.text = formatter.string(from: start)
        endCell.detailTextLabel?.text = formatter.string(from: end)
    }

    private func exception(for index: Int) throws -> DefaultPauseSetting? {
        let request: NSFetchRequest<DefaultPauseSetting> = DefaultPauseSetting.fetchRequest()
        request.predicate = NSPredicate(format: "dayOfWeek == %d", index)
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    private func updateCount() {
        exceptionsTableViewCell.textLabel?.text = "Exceptions".localized
        do {
            let count = try context.fetch(DefaultPauseSetting.fetchRequest()).count
            exceptionsTableViewCell.detailTextLabel?.text = count == 0 ? "none_pauses".localized : String(count)
        } catch {
            AXDataStore.sharedInstance()?.reportReadFailure(error as NSError)
        }
    }

    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if indexPath == IndexPath(row: 0, section: 0) { return 44 }
        guard defaultPauseSwitch.isOn else { return 0 }
        if indexPath.section == 0 && (indexPath.row == 2 || indexPath.row == 4) {
            return expandedRow == indexPath.row - 1 ? 179 : 0
        }
        return 44
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if indexPath.section == 1 {
            let list = AXDefaultPauseExceptionsTableViewController(context: context)
            navigationController?.pushViewController(list, animated: true)
            return
        }
        let row = indexPath.row
        expandedRow = (row == 1 || row == 3) && expandedRow != row ? row : nil
        if expandedRow == 1 { startPicker.maximumDate = (endPicker.date as NSDate).addingMinutes(-5) }
        if expandedRow == 3 { endPicker.minimumDate = (startPicker.date as NSDate).addingMinutes(5) }
        tableView.beginUpdates()
        tableView.endUpdates()
        tableView.deselectRow(at: indexPath, animated: true)
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? "settingsDefaultPauseFooter".localized : "exceptions_description".localized
    }

    @IBAction private func defaultPauseSwitchAction(_ sender: UISwitch) {
        if let weekday {
            do {
                let existing = try exception(for: weekday.index)
                if sender.isOn {
                    let entry = existing ?? DefaultPauseSetting(context: context)
                    entry.dayOfWeek = NSNumber(value: weekday.index)
                    entry.start = startPicker.date as NSDate
                    entry.end = endPicker.date as NSDate
                } else if let existing {
                    context.delete(existing)
                }
            } catch {
                sender.isOn.toggle()
                AXDataStore.sharedInstance()?.reportReadFailure(error as NSError)
            }
        } else {
            settings.isDefaultPause = sender.isOn
            if sender.isOn {
                settings.defaultPauseStart = startPicker.date
                settings.defaultPauseEnd = endPicker.date
            }
        }
        refreshRows()
    }

    private func refreshRows() {
        expandedRow = nil
        tableView.beginUpdates()
        tableView.endUpdates()
        updateCount()
    }

    @IBAction private func startPickerAction(_ sender: UIDatePicker) {
        startCell.detailTextLabel?.text = formatter.string(from: sender.date)
        if let weekday {
            do { try exception(for: weekday.index)?.start = sender.date as NSDate }
            catch { AXDataStore.sharedInstance()?.reportReadFailure(error as NSError) }
        } else {
            settings.defaultPauseStart = sender.date
        }
    }

    @IBAction private func endPickerAction(_ sender: UIDatePicker) {
        endCell.detailTextLabel?.text = formatter.string(from: sender.date)
        if let weekday {
            do { try exception(for: weekday.index)?.end = sender.date as NSDate }
            catch { AXDataStore.sharedInstance()?.reportReadFailure(error as NSError) }
        } else {
            settings.defaultPauseEnd = sender.date
        }
    }

    // Reset clears all weekday exceptions, including when invoked from a weekday editor.
    @objc private func reset() {
        guard AXDefaultPauseExceptionsTableViewController.clearExceptions(in: context) else { return }
        defaultPauseSwitch.setOn(false, animated: true)
        startPicker.maximumDate = nil
        endPicker.minimumDate = nil
        setTimes(settings.initialPauseStart, settings.initialPauseEnd)
        if weekday == nil {
            settings.isDefaultPause = false
            settings.defaultPauseStart = startPicker.date
            settings.defaultPauseEnd = endPicker.date
        }
        refreshRows()
    }
}
