import UIKit
import CoreData

@objc(AXDayEntryDetailsTableViewController)
final class AXDayEntryDetailsTableViewController: UITableViewController {
    @objc var dayEntry: DayEntry?
    var store: AXDataStore = AXDataStore.sharedInstance()
    private let settings = SettingsManager()
    private var clock: Task<Void, Never>?
    private let summaryPath = IndexPath(row: 0, section: 2)

    override init(style: UITableView.Style = .grouped) {
        super.init(style: .grouped)
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        hidesBottomBarWhenPushed = true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        for id in ["AXDayEntrySummaryTableViewCell", "AXStandardTableViewCell", "ColorRightSideTableViewCell"] {
            tableView.register(UINib(nibName: id, bundle: nil), forCellReuseIdentifier: id)
        }
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .edit, target: self, action: #selector(edit))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        NotificationCenter.default.addObserver(self, selector: #selector(contextSaved(_:)),
                                               name: .NSManagedObjectContextDidSave, object: store.managedObjectContext)
        setup()
        navigationController?.isToolbarHidden = false
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        NotificationCenter.default.removeObserver(self, name: .NSManagedObjectContextDidSave, object: store.managedObjectContext)
        stopClock()
        navigationController?.isToolbarHidden = true
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 3 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        [4, 2, 1][section]
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        guard let entry = dayEntry else { return UITableViewCell() }
        switch (path.section, path.row) {
        case (0, 0):
            let time = (entry.checkInTime as Date?).map { entry.timeRangeDisplayValue(forTargetDate: $0) }
            return valueCell("Working_time".localized, time)
        case (0, 1):
            return standardCell(path, "Comment".localized, entry.comment)
        case (0, 2):
            let cell = tableView.dequeueReusableCell(withIdentifier: "ColorRightSideTableViewCell", for: path)
            guard let color = cell as? ColorRightSideTableViewCell else { return cell }
            color.customTextLabel.text = "Project".localized
            color.colorView.backgroundColor = entry.project?.color
            color.selectionStyle = .none
            color.customDetailTextLabel.text = entry.project?.isBasic == false
                ? entry.project?.displayName() : "No Project assigned".localized
            return color
        case (0, 3):
            let wage = "Hourly wage".localized
            let label = entry.project?.isBasic == false ? "\(wage) (\(entry.project?.displayNameForHourlyWage() ?? ""))" : wage
            return standardCell(path, label, "\(entry.hourlyWageAsDecimalString) \(settings.currencyIso)")
        case (1, 0):
            return standardCell(path, "Pause time".localized, entry.pauseTimesDisplayValue)
        case (1, 1):
            return valueCell("Hourly wage".localized, "\(entry.hourlyWageAsDecimalString) \(settings.currencyIso)")
        default:
            let cell = tableView.dequeueReusableCell(withIdentifier: "AXDayEntrySummaryTableViewCell", for: path)
            if let summary = cell as? AXDayEntrySummaryTableViewCell { configure(summary, entry: entry) }
            return cell
        }
    }

    private func valueCell(_ title: String, _ detail: String?) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Cell") ?? UITableViewCell(style: .value1, reuseIdentifier: "Cell")
        cell.selectionStyle = .none
        cell.detailTextLabel?.textColor = .black
        cell.textLabel?.text = title
        cell.detailTextLabel?.text = detail
        return cell
    }

    private func standardCell(_ path: IndexPath, _ title: String, _ detail: String?) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "AXStandardTableViewCell", for: path)
        guard let item = cell as? AXStandardTableViewCell else { return cell }
        item.customTextLabel.text = title
        item.customDetailTextLabel.text = detail
        return item
    }

    private func configure(_ cell: AXDayEntrySummaryTableViewCell, entry: DayEntry) {
        if entry.checkOutTime != nil {
            cell.grossTimeLabel.text = entry.hoursDisplayValue
            cell.netTimeLabel.text = entry.netHoursDisplayValue
            cell.salaryLabel.text = entry.incomeWithCurrencyDisplayValue
        } else if clock != nil {
            updateClock(cell, entry: entry, now: Date())
        } else {
            cell.grossTimeLabel.text = "-"
            cell.netTimeLabel.text = "-"
            cell.salaryLabel.text = "-"
        }
    }

    // A sheet can close without sending another viewWillAppear to the visible details.
    @objc private func contextSaved(_ notification: Notification) {
        guard let entry = dayEntry, !entry.isDeleted, entry.managedObjectContext != nil else { return }
        setup()
    }

    private func setup() {
        stopClock()
        let start = dayEntry?.checkInTime as Date?
        title = start.map { DateFormatter.dayAbbreviatedMonthYear(isStatic: true).string(from: $0) } ?? "Details".localized
        let copy = button("copy", #selector(copyEntry))
        let previous = button("collapse_arrow", #selector(previousEntry))
        let next = button("expand_arrow", #selector(nextEntry))
        previous.isEnabled = adjacent(previous: true) != nil
        next.isEnabled = adjacent(previous: false) != nil
        let space = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        setToolbarItems([copy, space, previous, next], animated: false)
        if let entry = dayEntry, start != nil, entry.checkOutTime == nil,
           entry === store.previousDayEntry(withCheckinLesser: Date()) {
            clock = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                    guard let self, let entry = dayEntry, !entry.isDeleted, entry.checkOutTime == nil else { return }
                    if let cell = tableView.cellForRow(at: summaryPath) as? AXDayEntrySummaryTableViewCell {
                        updateClock(cell, entry: entry, now: Date())
                    }
                }
            }
        }
        tableView.reloadData()
    }

    private func stopClock() {
        clock?.cancel()
        clock = nil
    }

    func updateClock(_ cell: AXDayEntrySummaryTableViewCell, entry: DayEntry, now: Date) {
        let minutes = entry.secondsWorkedUntil(targetDate: now).dividing(by: .sixty)
        let net = entry.netMinutes(fromGrossMinutes: minutes)
        let salary = entry.income(withMinutesWorked: minutes)
        cell.grossTimeLabel.text = minutes.dividing(by: .sixty).displayTime
        cell.netTimeLabel.text = net.dividing(by: .sixty).displayTime
        cell.salaryLabel.text = "\(salary.stringValueNumberFormatted()) \(settings.currencyIso)"
    }

    private func button(_ image: String, _ action: Selector) -> UIBarButtonItem {
        let item = UIBarButtonItem(image: UIImage(named: image), style: .plain, target: self, action: action)
        item.tintColor = ColorPalette.signature
        return item
    }

    private func adjacent(previous: Bool) -> DayEntry? {
        guard let start = dayEntry?.checkInTime as Date? else { return nil }
        return previous ? store.previousDayEntry(withCheckinLesser: start, honouringProjectFilter: true)
                        : store.nextDayEntry(withCheckinGreater: start, honouringProjectFilter: true)
    }

    private func move(previous: Bool) {
        guard let item = adjacent(previous: previous) else { return }
        dayEntry = item
        setup()
        NotificationCenter.default.post(name: Notification.Name("jumpToDate"), object: item.checkInTime)
    }

    @objc private func previousEntry() { move(previous: true) }
    @objc private func nextEntry() { move(previous: false) }

    @objc private func edit() {
        guard let dayEntry else { return }
        let editor = AXDayEntryEditViewController()
        editor.store = store
        editor.dayEntry = dayEntry
        let navigation = UINavigationController(rootViewController: editor)
        navigation.extendedLayoutIncludesOpaqueBars = true
        present(navigation, animated: true)
    }

    @objc func copyEntry() {
        if let dayEntry { Self.presentCopy(for: dayEntry, from: self) }
    }

    @objc(presentCopyForEntry:from:)
    static func presentCopy(for entry: DayEntry, from presenter: UIViewController) {
        guard entry.checkOutTime != nil, entry.checkInTime != nil else {
            AXUtility.showWarning("You cannot copy an incomplete entry.".localized, from: presenter)
            return
        }
        let storyboard = UIStoryboard(name: "MainStoryboard", bundle: nil)
        guard let navigation = storyboard.instantiateViewController(withIdentifier: "CopyNavigationController") as? UINavigationController,
              let copy = navigation.viewControllers.first as? AXCpyViewController else { return }
        navigation.modalPresentationStyle = .formSheet
        navigation.modalTransitionStyle = .coverVertical
        copy.currentDayEntry = entry
        presenter.present(navigation, animated: true)
    }
}
