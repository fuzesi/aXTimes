import UIKit
import CoreData

@objc(AXPauseViewController)
final class AXPauseViewController: UITableViewController {
    @objc var currentPause: Pause?
    @objc var currentDayEntry: DayEntry?
    @objc var newPause = false

    var store: AXDataStore = AXDataStore.sharedInstance()
    private enum Row { case start, end, picker }
    private var rows: [Row] = [.start, .end]
    private var active: Row?
    private let pickerID = "AXDatePickerTableViewCell"

    override init(style: UITableView.Style = .grouped) {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    override func viewDidLoad() {
        super.viewDidLoad()
        SettingsStyle.configure(tableView, navigationItem)
        title = newPause ? "Add Pause".localized : "Edit Pause".localized
        if newPause {
            navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
            navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
            navigationItem.rightBarButtonItem?.tintColor = DetailPalette.teal
            // A swipe to dismiss must not leave an unlinked pause in the entry's context.
            if let context = currentDayEntry?.managedObjectContext,
               let entity = NSEntityDescription.entity(forEntityName: "Pause", in: context) {
                currentPause = Pause(entity: entity, insertInto: nil)
            }
        }
        navigationItem.rightBarButtonItem?.isEnabled = false
        tableView.register(UINib(nibName: pickerID, bundle: nil), forCellReuseIdentifier: pickerID)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationItem.rightBarButtonItem?.isEnabled = currentPause?.startTime != nil
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { newPause ? 1 : 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? rows.count : 1
    }

    override func tableView(_ tableView: UITableView, heightForRowAt path: IndexPath) -> CGFloat {
        path.section == 0 && rows[path.row] == .picker ? 162 : UITableView.automaticDimension
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        if path.section == 0 && rows[path.row] == .picker {
            let cell = tableView.dequeueReusableCell(withIdentifier: pickerID, for: path)
            if let picker = (cell as? AXDatePickerTableViewCell)?.datePicker, let active {
                configure(picker, for: active)
            }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "Cell")
            ?? UITableViewCell(style: .value1, reuseIdentifier: "Cell")
        cell.isUserInteractionEnabled = true
        cell.selectionStyle = .default
        cell.detailTextLabel?.text = " "
        SettingsStyle.standard(cell)
        if path.section == 1 {
            cell.textLabel?.text = "Delete Pause".localized
            cell.textLabel?.textColor = .systemRed
            return cell
        }
        let row = rows[path.row]
        let enabled = row == .start || currentPause?.startTime != nil
        cell.textLabel?.text = row == .start ? "Start".localized : "End".localized
        cell.isUserInteractionEnabled = enabled
        cell.selectionStyle = enabled ? .default : .none
        EntryEditorStyle.labels(cell.textLabel, cell.detailTextLabel, active: row == active, enabled: enabled)
        if let date = currentDayEntry?.checkInTime as Date?, let pause = currentPause {
            if row == .start {
                cell.detailTextLabel?.text = pause.startTimeDisplayValue(forTargetDate: date)
            } else if enabled && pause.endTime != nil {
                cell.detailTextLabel?.text = pause.endTimeDisplayValue(forTargetDate: date)
            }
        }
        return cell
    }

    private struct Selection {
        let minimum: Date
        let maximum: Date
        let value: Date
    }

    private func selection(for row: Row) -> Selection? {
        guard let day = currentDayEntry, let pause = currentPause, let checkIn = day.checkInTime as Date? else { return nil }
        let pauses = day.sortedPauses
        let index = pauses.firstIndex { $0 === pause } ?? pauses.endIndex
        let next = index + 1 < pauses.count ? pauses[index + 1].startTime as Date? : nil
        let now = Date()
        let minimum: Date
        let maximum: Date
        let existing: Date?
        if row == .start {
            if index > 0 {
                guard let previousEnd = pauses[index - 1].endTime as Date? else { return nil }
                minimum = previousEnd
            } else {
                minimum = checkIn
            }
            existing = pause.startTime as Date?
            if let end = pause.endTime as Date? {
                maximum = min(now, end.addingTimeInterval(-60))
            } else if let next {
                maximum = min(now, next)
            } else if let checkout = day.checkOutTime as Date? {
                maximum = min(now, checkout.addingTimeInterval(-60))
            } else if store.nextDayEntry(withCheckinGreater: minimum) != nil,
                      let interval = Calendar.current.dateInterval(of: .day, for: checkIn) {
                maximum = interval.end.addingTimeInterval(-1)
            } else {
                maximum = now.truncateSeconds().addingTimeInterval(-60)
            }
        } else {
            guard let start = pause.startTime as Date? else { return nil }
            minimum = start.addingTimeInterval(60)
            maximum = min(now, next ?? (day.checkOutTime as Date?) ?? now)
            existing = pause.endTime as Date?
        }
        guard minimum <= maximum else { return nil }
        return Selection(minimum: minimum, maximum: maximum, value: min(maximum, max(minimum, existing ?? minimum)))
    }

    private func configure(_ picker: UIDatePicker, for row: Row) {
        EntryEditorStyle.picker(picker)
        picker.minimumDate = nil
        picker.maximumDate = nil
        picker.datePickerMode = .dateAndTime
        guard let range = selection(for: row) else { picker.isEnabled = false; return }
        picker.isEnabled = true
        picker.minimumDate = range.minimum
        picker.maximumDate = range.maximum
        picker.date = range.value
        picker.addTarget(self, action: #selector(dateChanged(_:)), for: .valueChanged)
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        if path.section == 1 {
            guard !newPause, let pause = currentPause, let day = currentDayEntry,
                  pause.dayentry === day, let context = day.managedObjectContext else { return }
            pause.dayentry = nil
            context.delete(pause)
            navigationController?.popViewController(animated: true)
            return
        }
        let row = rows[path.row]
        guard row != .picker else { return }
        if row == active {
            active = nil
            rows = [.start, .end]
        } else {
            guard let range = selection(for: row) else { return }
            active = row
            rows = row == .start ? [.start, .picker, .end] : [.start, .end, .picker]
            if row == .start && currentPause?.startTime == nil { currentPause?.configure(withStart: range.value) }
            if row == .end && currentPause?.endTime == nil { currentPause?.configure(withEnd: range.value) }
        }
        navigationItem.rightBarButtonItem?.isEnabled = currentPause?.startTime != nil
        tableView.reloadSections(IndexSet(integer: 0), with: .fade)
    }

    @objc private func dateChanged(_ picker: UIDatePicker) {
        guard let active, let range = selection(for: active),
              picker.date >= range.minimum, picker.date <= range.maximum else { return }
        if active == .start { currentPause?.configure(withStart: picker.date) }
        else { currentPause?.configure(withEnd: picker.date) }
        let paths = rows.indices.filter { rows[$0] != .picker }.map { IndexPath(row: $0, section: 0) }
        tableView.reloadRows(at: paths, with: .none)
    }

    @objc private func done() {
        guard newPause, let pause = currentPause, pause.startTime != nil, pause.managedObjectContext == nil,
              let day = currentDayEntry, let context = day.managedObjectContext else { return }
        context.insert(pause)
        pause.dayentry = day
        dismiss(animated: true)
    }

    @objc private func cancel() {
        currentPause = nil
        dismiss(animated: true)
    }
}
