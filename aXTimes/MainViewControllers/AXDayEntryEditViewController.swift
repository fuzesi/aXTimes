import UIKit
import CoreData

@MainActor
enum EntryEditorStyle {
    static func labels(_ title: UILabel?, _ value: UILabel?, active: Bool, enabled: Bool = true) {
        SettingsStyle.label(title)
        SettingsStyle.label(value, value: true)
        title?.textColor = !enabled ? DetailPalette.secondary : (active ? DetailPalette.teal : DetailPalette.ink)
        value?.textColor = enabled ? DetailPalette.teal : DetailPalette.secondary
        value?.adjustsFontSizeToFitWidth = value?.numberOfLines == 1
        value?.minimumScaleFactor = 0.75
    }

    static func picker(_ picker: UIDatePicker) {
        picker.preferredDatePickerStyle = .wheels
        picker.tintColor = DetailPalette.teal
    }
}

@objc(AXDayEntryEditViewController)
final class AXDayEntryEditViewController: UIViewController, UITableViewDelegate, UITableViewDataSource,
    AXProjectCheckinSettingsViewControllerProtocol, AXNoteViewControllerProtocol {
    @objc var dayEntry: DayEntry?
    @objc var newDayEntry = false
    @objc var date = Date()
    var store: AXDataStore = AXDataStore.sharedInstance()

    private let settings = SettingsManager()
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var draft: NSManagedObjectContext?
    private var pendingComment: String?
    // Keep the stored instant for neighbour queries, even if normalization removes seconds.
    private var storedStart: Date?
    private var needsDefaultPause = false
    private enum Row { case project, start, end, picker }
    private var rows: [Row] = [.project, .start, .end]
    private var active: Row?
    private var start: Date? { dayEntry?.checkInTime as Date? }
    private var end: Date? { dayEntry?.checkOutTime as Date? }
    private var lastPause: Pause? { dayEntry?.lastSortedPause }
    private var canCheckOut: Bool { start != nil && lastPause?.isCurrentlyRunning != true }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = newDayEntry ? "Add entry".localized : "Edit Entry".localized
        SettingsStyle.configure(table, navigationItem)
        view.addSubview(table)
        table.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        table.delegate = self
        table.dataSource = self
        for id in ["AXDatePickerTableViewCell", "AXStandardTableViewCell", "AXPauseTableViewCell", "DeletionCell"] {
            table.register(UINib(nibName: id, bundle: nil), forCellReuseIdentifier: id)
        }
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 44
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
        navigationItem.rightBarButtonItem?.tintColor = DetailPalette.teal
        navigationItem.rightBarButtonItem?.isEnabled = false
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))

        let id = dayEntry?.objectID
        dayEntry = nil
        guard let context = store.editingContext() else { cancel(); return }
        draft = context
        if newDayEntry {
            let item = DayEntry(context: context)
            if let project = store.defaultCheckInProject(withCheckInDate: date) {
                guard let local = store.fetchObjectWithManagedObjectID(withChildContext: project.objectID,
                                                                        andContext: context) as? Project else {
                    cancel()
                    return
                }
                item.project = local
            }
            item.comment = item.project?.actualDefaultComment ?? ""
            item.hourlyWage = settings.hourlyWage
            dayEntry = item
        } else {
            guard let id, let item = store.fetchObjectWithManagedObjectID(withChildContext: id,
                                                                           andContext: context) as? DayEntry else {
                cancel()
                return
            }
            dayEntry = item
        }
        storedStart = start
        dayEntry?.normalize()
        if let start { date = start }
        needsDefaultPause = newDayEntry || (start != nil && end == nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if active == .end && !canCheckOut { setActive(nil) }
        updateDone()
        table.reloadData()
    }

    func numberOfSections(in tableView: UITableView) -> Int { newDayEntry ? 3 : 4 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return rows.count
        case 1: return (dayEntry?.pauses?.count ?? 0) + 1
        case 2: return 2
        default: return 1
        }
    }

    func tableView(_ tableView: UITableView, heightForRowAt path: IndexPath) -> CGFloat {
        path.section == 0 && rows[path.row] == .picker ? 162 : UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        switch path.section {
        case 0:
            switch rows[path.row] {
            case .project:
                let cell = standardRow("Project".localized)
                cell.detailTextLabel?.text = dayEntry?.project?.displayName() ?? "No Project assigned".localized
                cell.accessoryType = .disclosureIndicator
                return cell
            case .start:
                let cell = standardRow("Check-In".localized)
                if start != nil { cell.detailTextLabel?.text = dayEntry?.checkInTimeDisplayValue(forTargetDate: date) }
                EntryEditorStyle.labels(cell.textLabel, cell.detailTextLabel, active: active == .start)
                return cell
            case .end: return checkoutCell(path)
            case .picker: return pickerCell(path)
            }
        case 1:
            let pauses = dayEntry?.sortedPauses ?? []
            guard pauses.indices.contains(path.row) else {
                let cell = standardRow("Add Pause".localized)
                cell.isUserInteractionEnabled = canAddPause
                cell.textLabel?.textColor = canAddPause ? DetailPalette.teal : DetailPalette.secondary
                cell.imageView?.image = UIImage(systemName: "plus.circle")
                cell.imageView?.tintColor = cell.textLabel?.textColor
                return cell
            }
            let cell = table.dequeueReusableCell(withIdentifier: "AXPauseTableViewCell", for: path)
            guard let item = cell as? AXPauseTableViewCell else { return cell }
            let pause = pauses[path.row]
            SettingsStyle.label(item.customTextLabel)
            SettingsStyle.label(item.timeRangeLabel, value: true)
            ReportStyle.style([item.totalTimeLabel], size: 15, color: DetailPalette.secondary, style: .subheadline)
            item.customTextLabel.text = "Pause".localized
            item.timeRangeLabel.text = pause.timeRangeDisplayValue(forTargetDate: date)
            item.totalTimeLabel.text = pause.endTime == nil ? "" : pause.hoursPausedDisplayValue
            return item
        case 2:
            let cell = table.dequeueReusableCell(withIdentifier: "AXStandardTableViewCell", for: path)
            guard let item = cell as? AXStandardTableViewCell else { return cell }
            let enabled = path.row == 0 || dayEntry?.project?.isBasic == true
            item.isUserInteractionEnabled = enabled
            EntryEditorStyle.labels(item.customTextLabel, item.customDetailTextLabel, active: false, enabled: enabled)
            item.selectionStyle = enabled ? .default : .none
            item.accessoryType = enabled ? .disclosureIndicator : .none
            if path.row == 0 {
                item.customTextLabel.text = "Comment".localized
                item.customDetailTextLabel.text = pendingComment ?? dayEntry?.comment
            } else {
                let label = "Hourly wage".localized
                let projectName = dayEntry?.project?.displayNameForHourlyWage() ?? ""
                item.customTextLabel.text = enabled || projectName.isEmpty ? label : "\(label) (\(projectName))"
                item.customDetailTextLabel.text = "\(dayEntry?.hourlyWageAsDecimalString ?? "") \(settings.currencyIso)"
            }
            return item
        default:
            let cell = standardRow("Delete entry".localized)
            cell.textLabel?.textColor = .systemRed
            return cell
        }
    }

    private func standardRow(_ title: String) -> UITableViewCell {
        let cell = table.dequeueReusableCell(withIdentifier: "Cell") ?? UITableViewCell(style: .value1, reuseIdentifier: "Cell")
        cell.accessoryType = .none
        cell.isUserInteractionEnabled = true
        cell.textLabel?.text = title
        cell.detailTextLabel?.text = " "
        cell.imageView?.image = nil
        SettingsStyle.standard(cell)
        cell.detailTextLabel?.numberOfLines = 1
        return cell
    }

    private var canClearEnd: Bool {
        guard canCheckOut, end != nil, let entry = dayEntry else { return false }
        return store.previousDayEntry(withCheckinLesser: Date())?.objectID == entry.objectID
    }

    private func checkoutCell(_ path: IndexPath) -> UITableViewCell {
        let cell = table.dequeueReusableCell(withIdentifier: "DeletionCell", for: path)
        guard let item = cell as? DeletionCell else { return cell }
        item.isUserInteractionEnabled = canCheckOut
        EntryEditorStyle.labels(item.customTextLabel, item.customDetailTextLabel, active: active == .end, enabled: canCheckOut)
        item.selectionStyle = canCheckOut ? .default : .none
        item.customTextLabel.text = "Check-Out".localized
        item.customDetailTextLabel.text = end == nil ? "" : dayEntry?.checkOutTimeDisplayValue(forTargetDate: date)
        item.accessoryView = nil
        if end != nil, dayEntry?.checkOutTimeZone != dayEntry?.checkInTimeZone {
            let tint = UIColor(red: 162/255, green: 21/255, blue: 108/255, alpha: 1)
            item.accessoryView = UIImageView(image: UIImage(named: "globus_fine.png")?.withBurnTint(tint))
        }
        item.deletionButton.setImage(UIImage(systemName: "trash"), for: .normal)
        item.deletionButton.accessibilityLabel = "Check-Out".localized + ", " + "Clear".localized
        item.deletionButton.isHidden = !canClearEnd
        item.deletionButton.addTarget(self, action: #selector(clearEnd), for: .touchUpInside)
        return item
    }

    private var canAddPause: Bool {
        guard canCheckOut else { return false }
        guard let previous = lastPause?.endTime as Date? else { return true }
        return (end ?? Date()).timeIntervalSince(previous) >= 60
    }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        table.deselectRow(at: path, animated: true)
        guard let dayEntry, let draft else { return }
        switch path.section {
        case 0:
            switch rows[path.row] {
            case .project:
                let projects = AXProjectCheckinSettingsViewController()
                projects.projectSelectionDelegate = self
                projects.controllerTitle = "settingsDefaultProject".localized
                projects.childContext = draft
                navigationController?.pushViewController(projects, animated: true)
            case .start, .end: toggle(rows[path.row])
            case .picker: break
            }
        case 1:
            let pauses = dayEntry.sortedPauses
            let editor = AXPauseViewController()
            editor.store = store
            editor.currentDayEntry = dayEntry
            if pauses.indices.contains(path.row) {
                editor.currentPause = pauses[path.row]
                navigationController?.pushViewController(editor, animated: true)
            } else if canAddPause {
                editor.newPause = true
                present(UINavigationController(rootViewController: editor), animated: true)
            }
        case 2:
            if path.row == 0 {
                let storyboard = UIStoryboard(name: "MainStoryboard", bundle: nil)
                guard let note = storyboard.instantiateViewController(withIdentifier: "AXNoteViewController") as? AXNoteViewController else { return }
                note.store = store
                note.textToDisplay = pendingComment ?? dayEntry.comment
                note.delegate = self
                navigationController?.pushViewController(note, animated: true)
            } else if dayEntry.project?.isBasic == true {
                let wage = AXHourlyWageViewController()
                wage.currentDayEntry = dayEntry
                navigationController?.pushViewController(wage, animated: true)
            }
        default:
            let alert = deletionPrompt()
            alert.popoverPresentationController?.sourceView = table
            alert.popoverPresentationController?.sourceRect = table.rectForRow(at: path)
            present(alert, animated: true)
        }
    }

    private func setActive(_ row: Row?) {
        active = row
        rows = [.project, .start, .end]
        if let row, let index = rows.firstIndex(of: row) { rows.insert(.picker, at: index + 1) }
    }

    private func toggle(_ row: Row) {
        if row == active {
            setActive(nil)
        } else {
            guard row != .end || canCheckOut else { return }
            if row == .start && start == nil {
                applyStart(date)
            } else if row == .end && end == nil {
                guard let minimum = earliestCheckout, minimum <= latestCheckout else { return }
                dayEntry?.configure(withEnd: minimum)
            }
            setActive(row)
        }
        updateDone()
        table.reloadSections(IndexSet(integersIn: 0...1), with: .fade)
    }

    private var earliestCheckout: Date? {
        lastPause?.endTime as Date? ?? start?.addingTimeInterval(60)
    }

    private var latestCheckout: Date {
        guard let start, let next = store.nextDayEntry(withCheckinGreater: storedStart ?? start),
              let nextStart = next.checkInTime as Date? else { return Date() }
        return min(Date(), nextStart)
    }

    private func pickerCell(_ path: IndexPath) -> UITableViewCell {
        let cell = table.dequeueReusableCell(withIdentifier: "AXDatePickerTableViewCell", for: path)
        guard let picker = (cell as? AXDatePickerTableViewCell)?.datePicker else { return cell }
        EntryEditorStyle.picker(picker)
        picker.maximumDate = nil
        picker.minimumDate = nil
        let checkingIn = active == .start
        let zone = checkingIn ? dayEntry?.checkInTimeZone : dayEntry?.checkOutTimeZone
        picker.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? NSTimeZone.system
        picker.datePickerMode = checkingIn ? .time : .dateAndTime
        if checkingIn {
            if !newDayEntry, let previous = store.previousDayEntry(withCheckinLesser: storedStart ?? date),
               let boundary = (previous.checkOutTime ?? previous.checkInTime) as Date?,
               Calendar.current.isDate(boundary, inSameDayAs: date) {
                picker.minimumDate = boundary
            }
            let limit = dayEntry?.firstSortedPause?.startTime as Date? ?? end?.addingTimeInterval(-60)
            if let limit {
                picker.maximumDate = min(Date(), limit)
            } else if !newDayEntry {
                picker.maximumDate = min(latestCheckout, Date().truncateSeconds().addingTimeInterval(-60))
            }
            picker.date = start ?? date
        } else {
            picker.minimumDate = earliestCheckout
            picker.maximumDate = latestCheckout
            picker.date = end ?? earliestCheckout ?? date
        }
        picker.addTarget(self, action: #selector(dateChanged(_:)), for: .valueChanged)
        return cell
    }

    private func applyStart(_ proposed: Date) {
        var value = proposed
        if newDayEntry, let previous = store.previousDayEntry(withCheckinEqualLesser: proposed),
           let priorStart = previous.checkInTime as Date?, priorStart <= proposed,
           (previous.checkOutTime as Date?).map({ proposed < $0 }) ?? true {
            let alert = UIAlertController(title: "Ungültiger Check-In",
                                          message: "Der Check-In kann nicht innerhalb eines bestehenden Eintrags erfolgen.",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK".localized, style: .default))
            if view.window != nil { present(alert, animated: true) }
            guard let next = previous.checkOutTime as Date? else { return }
            if let limit = dayEntry?.firstSortedPause?.startTime as Date? ?? end?.addingTimeInterval(-60),
               next > limit { return }
            value = next
        }
        if value != start { dayEntry?.configure(withStart: value) }
    }

    @objc private func dateChanged(_ picker: UIDatePicker) {
        guard let active, let index = rows.firstIndex(of: active) else { return }
        if active == .start {
            applyStart(picker.date)
            if let start, start != picker.date { picker.date = start }
        } else {
            guard canCheckOut else { return }
            if picker.date != end { dayEntry?.configure(withEnd: picker.date) }
        }
        updateDone()
        var changed = [IndexPath(row: index, section: 0)]
        if active == .start, let checkout = rows.firstIndex(of: .end) {
            changed.append(IndexPath(row: checkout, section: 0))
        }
        table.reloadRows(at: changed, with: .none)
        table.reloadSections(IndexSet(integer: 1), with: .none)
    }

    @objc private func clearEnd() {
        guard canClearEnd else { return }
        dayEntry?.checkOutTime = nil
        dayEntry?.checkOutTimeZone = nil
        setActive(nil)
        updateDone()
        table.reloadData()
    }

    private var canSave: Bool {
        guard let entry = dayEntry, let start else { return false }
        if newDayEntry, let previous = store.previousDayEntry(withCheckinEqualLesser: start) {
            guard let previousEnd = previous.checkOutTime as Date?, previousEnd <= start else { return false }
        }
        if let end {
            guard end > start else { return false }
            if let next = store.nextDayEntry(withCheckinGreater: storedStart ?? start)?.checkInTime as Date?,
               end > next { return false }
            return true
        }
        guard let last = store.previousDayEntry(withCheckinLesser: Date()) else { return true }
        if last.objectID == entry.objectID { return true }
        guard let priorEnd = last.checkOutTime as Date? else { return false }
        return start >= priorEnd
    }

    private func updateDone() { navigationItem.rightBarButtonItem?.isEnabled = canSave }

    @objc private func cancel() { dismiss(animated: true) }

    @objc private func done() {
        guard canSave, let draft, let entry = dayEntry else { return }
        if let pendingComment, !AXUtility.updateComment(entry, text: pendingComment) { return }
        if entry.project == nil {
            guard let basic = store.getBasicProject(with: draft) else { return }
            entry.project = basic
        }
        if needsDefaultPause {
            AXAttendanceRecorder.applyDefaultPauseSettings(to: entry)
            needsDefaultPause = false
        }
        guard AXUtility.acceptDraft(draft, store: store, from: self, afterSave: nil) else { return }
        dismiss(animated: true)
    }

    func deletionPrompt() -> UIAlertController {
        let alert = UIAlertController(title: "Question".localized, message: "Do you wish to delete this entry?".localized,
                                      preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "Delete entry".localized, style: .destructive) { [weak self] _ in
            self?.deleteEntry()
        })
        alert.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
        return alert
    }

    func deleteEntry() {
        guard !newDayEntry, let id = dayEntry?.objectID, let deletion = store.editingContext(),
              let target = store.fetchObjectWithManagedObjectID(withChildContext: id, andContext: deletion) as? DayEntry else { return }
        deletion.delete(target)
        guard AXUtility.acceptDraft(deletion, store: store, from: self, afterSave: nil) else { return }
        if let root = presentingViewController as? AXRootViewController,
           let tabs = root.contentViewController as? UITabBarController,
           let controllers = tabs.viewControllers, controllers.indices.contains(1),
           let navigation = controllers[1] as? UINavigationController {
            navigation.popViewController(animated: false)
        }
        dismiss(animated: true)
    }

    func projectSelectionChanged(_ project: Project) {
        guard project.managedObjectContext === draft else { return }
        dayEntry?.project = project
    }

    func relevantProject() -> Project? { dayEntry?.project }
    func projectStart() -> Date { start ?? date.truncateHours() }
    func projectEnd() -> Date { end ?? ((date as NSDate).addingDays(1) ?? date).truncateHours() }
    func doneChangingComment(_ comment: String?) { pendingComment = comment }
}
