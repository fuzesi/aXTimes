import UIKit
import CoreData

@objc(AXSummaryCalendarViewController)
final class AXSummaryCalendarViewController: AXSuperCalendarViewController, UITableViewDataSource, UITableViewDelegate {
    @IBOutlet private var nextButton: UIButton!
    @IBOutlet private var previousButton: UIButton!
    @IBOutlet private var tableViewConstraint: NSLayoutConstraint!
    @IBOutlet private var tableView2Constraint: NSLayoutConstraint!
    @IBOutlet var tableView: UITableView!
    @IBOutlet private var tableView2: UITableView!
    @IBOutlet private var headerLabel: UILabel!
    @IBOutlet private var calendarSegmentedControl: UISegmentedControl!
    @IBOutlet private var headerView: UIView!
    @IBOutlet private var dateHeaderView: UIView!
    @IBOutlet private var dateHeaderViewHeight: NSLayoutConstraint!

    @objc var selectedDateViewModel = SelectedDateViewModel(date: Date())
    @objc var fetchedResultsController: NSFetchedResultsController<NSFetchRequestResult>?
    @objc var calculationResult: AXSummaryCalculationResult?
    @objc var projectResults: [NSManagedObjectID: AXSummaryCalculationResult] = [:]
    private var projects: [Project] { fetchedResultsController?.fetchedObjects as? [Project] ?? [] }
    private let projectReport = AXProjectsSummaryViewController()
    private let store: AXDataStore = AXDataStore.sharedInstance()
    private let calculator = AXCalculation()
    private var entries: [DayEntry] = []
    private var active: UITableView!
    private var date: Date { selectedDateViewModel.currentlySelectedDate }
    private enum Segment: Int { case week, month, year, projects }
    private var segment: Segment { Segment(rawValue: calendarSegmentedControl.selectedSegmentIndex) ?? .week }
    private var yearFormat = false

    private struct Row: Hashable {
        let metric: Int
        let project: Project?
        let child: Bool
        init(_ metric: Int, _ project: Project? = nil, child: Bool = false) {
            self.metric = metric
            self.project = project
            self.child = child
        }
    }
    private var expanded = Set<Row>()
    private var rows = (0..<4).map { Row($0) }
    private let titles = ["Working_time", "Overtime", "Average time per day", "Salary"]
    private let icons = [
        ("working_time", UIColor(red: 102/255, green: 204/255, blue: 1, alpha: 1)),
        ("overtime", UIColor(red: 128/255, green: 0, blue: 64/255, alpha: 1)),
        ("average", UIColor(red: 128/255, green: 84/255, blue: 0, alpha: 1)),
        ("income", UIColor(red: 64/255, green: 128/255, blue: 0, alpha: 1))
    ].map { UIImage(named: $0.0)?.withBurnTint($0.1) }

    private func styleHeader() {
        DetailPalette.style(navigationItem)
        navigationItem.leftBarButtonItems?.first?.accessibilityLabel = "Filter".localized
        navigationItem.leftBarButtonItems?.last?.setTitleTextAttributes([.foregroundColor: DetailPalette.teal], for: .normal)
        navigationItem.rightBarButtonItem?.accessibilityLabel = "Export".localized
        view.backgroundColor = DetailPalette.canvas
        headerView.backgroundColor = .white
        dateHeaderView.backgroundColor = .white
        headerLabel.textColor = DetailPalette.ink
        headerLabel.font = ReportStyle.light(20)
        headerLabel.adjustsFontSizeToFitWidth = true
        headerLabel.minimumScaleFactor = 0.75
        for (button, symbol) in [(previousButton!, "chevron.left"), (nextButton!, "chevron.right")] {
            button.setTitle(nil, for: .normal)
            button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .light)), for: .normal)
            button.tintColor = DetailPalette.teal
        }
        calendarSegmentedControl.selectedSegmentTintColor = DetailPalette.teal
        calendarSegmentedControl.setTitleTextAttributes([.foregroundColor: DetailPalette.ink], for: .normal)
        calendarSegmentedControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
        NSLayoutConstraint.activate([
            calendarSegmentedControl.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16),
            headerLabel.leadingAnchor.constraint(greaterThanOrEqualTo: previousButton.trailingAnchor, constant: 4)
        ])
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Report_tab_title".localized
        func icon(_ name: String) -> UIImage? {
            UIImage(systemName: name)?.withTintColor(DetailPalette.teal, renderingMode: .alwaysOriginal)
        }
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: icon("square.and.arrow.up"), style: .plain,
                                                            target: self, action: #selector(shareAction))
        navigationItem.leftBarButtonItems = [
            UIBarButtonItem(image: icon("line.3.horizontal.decrease"), style: .plain, target: self, action: #selector(showSideMenu)),
            UIBarButtonItem(title: "Today".localized, style: .plain, target: self, action: #selector(today))
        ]
        styleHeader()
        for (index, key) in ["Week", "Month", "Year", "Projects"].enumerated() {
            calendarSegmentedControl.setTitle(key.localized, forSegmentAt: index)
        }
        tableView2Constraint.constant = view.bounds.width
        for table in [tableView!, tableView2!] {
            for (name, id) in [("AXSummaryAllTableViewCell", "SummaryAllCell"),
                               ("AXSummaryRegularTableViewCell", "SummaryRegularCell"),
                               ("DayTypesSummaryTableViewCell", "DayTypesSummaryTableViewCell")] {
                table.register(UINib(nibName: name, bundle: nil), forCellReuseIdentifier: id)
            }
            table.rowHeight = UITableView.automaticDimension
            table.estimatedRowHeight = 44
            ReportStyle.configure(table)
        }
        active = tableView
        active.dataSource = self
        active.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .NSManagedObjectContextDidSave,
                                               object: store.managedObjectContext)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        active.reloadData()
    }

    @objc private func showSideMenu() { menuRoot?.presentLeftMenuViewController() }
    @objc private func today() { setup(Date()) }
    @objc private func refresh() { setup(date) }

    @objc func rebuildVisibleReportRows() {
        rows.removeAll()
        for metric in 0..<4 {
            let main = Row(metric)
            rows.append(main)
            guard metric != 1, expanded.contains(main) else { continue }
            for project in projects {
                let parent = Row(metric, project)
                rows.append(parent)
                if expanded.contains(parent) {
                    rows += project.sortedSubProjectsWithFilterActivated.map { Row(metric, $0, child: true) }
                }
            }
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { 2 }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : rows.count
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { 1 }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        if path.section == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "DayTypesSummaryTableViewCell", for: path) as! DayTypesSummaryTableViewCell
            let info = calculationResult?.displayInfo
            cell.workDayLabel.text = info?.plannedWorkingTimeDays
            cell.dayOffLabel.text = info?.dayOff
            cell.publicHolidayLabel.text = info?.publicHolidays
            cell.vacationLabel.text = info?.vacation
            cell.sicknessLabel.text = info?.sickness
            return cell
        }

        let row = rows[path.row]
        let main = row.project == nil
        let info = (main ? calculationResult : row.project.flatMap { projectResults[$0.objectID] })?.displayInfo
        let name = main ? titles[row.metric].localized : (row.child ? row.project?.name : row.project?.displayName())
        let icon = main ? icons[row.metric] : nil
        let canExpand = row.metric != 1 && !row.child && (main || row.project?.sortedSubProjectsWithFilterActivated.isEmpty == false)
        let cell: UITableViewCell & AXExpandableCell
        if row.metric < 2 {
            let item = tableView.dequeueReusableCell(withIdentifier: "SummaryAllCell", for: path) as! AXSummaryAllTableViewCell
            let overtime = row.metric == 1
            item.setExpandable(canExpand)
            item.customTextLabel.text = name
            item.customImageView.image = icon
            item.timeRangeLabel.text = overtime ? info?.overtimeHours : info?.netWorkingTimeHours
            item.totalTimeLabel.text = overtime ? info?.overtimeDays : info?.netWorkingTimeDays
            for label in [item.timeRangeLabel!, item.totalTimeLabel!] {
                label.textAlignment = .right
                label.textColor = overtime && info?.overtimeUseColor == true ? info?.overTimeColor : DetailPalette.teal
            }
            item.selectionStyle = overtime ? .none : .default
            cell = item
        } else {
            let item = tableView.dequeueReusableCell(withIdentifier: "SummaryRegularCell", for: path) as! AXSummaryRegularTableViewCell
            item.setExpandable(canExpand)
            item.customTextLabel.text = name
            item.customImageView.image = icon
            item.customDetailTextLabel.text = row.metric == 2 ? info?.averageTimePerDay : info?.income
            cell = item
        }
        let secondary = ReportStyle.nested
        cell.backgroundColor = main || row.child ? .white : secondary
        cell.setSecondaryColor(main ? secondary : .white)
        let open = canExpand && expanded.contains(row)
        cell.setExpanded(open)
        cell.removeIndicatorView()
        if canExpand, let button = cell.getExpandButton() {
            button.transform = open ? CGAffineTransform(rotationAngle: .pi) : .identity
            button.removeTarget(self, action: #selector(toggleButton(_:)), for: .touchUpInside)
            button.addTarget(self, action: #selector(toggleButton(_:)), for: .touchUpInside)
            if open { cell.addIndicatorView() }
        }
        return cell
    }

    private func toggle(_ path: IndexPath, in table: UITableView) {
        guard path.section == 1, rows.indices.contains(path.row),
              let cell = table.cellForRow(at: path) as? AXExpandableCell, cell.isExpandable() else { return }
        let row = rows[path.row]
        if expanded.remove(row) == nil {
            expanded.insert(row)
        } else if row.project == nil {
            expanded = expanded.filter { $0.metric != row.metric }
        }
        rebuildVisibleReportRows()
        table.reloadSections([1], with: .none)
    }

    @objc private func toggleButton(_ sender: UIButton) {
        if let path = active.indexPathForRow(at: sender.convert(.zero as CGPoint, to: active)) { toggle(path, in: active) }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        toggle(indexPath, in: tableView)
    }

    @IBAction private func segementedControlAction(_ sender: Any) {
        let showingProjects = segment == .projects
        dateHeaderViewHeight.constant = showingProjects ? 0 : 44
        nextButton.isHidden = showingProjects
        previousButton.isHidden = showingProjects
        headerLabel.isHidden = showingProjects
        if showingProjects && projectReport.parent == nil {
            addChild(projectReport)
            let panel = projectReport.view!
            view.addSubview(panel)
            panel.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                panel.topAnchor.constraint(equalTo: dateHeaderView.bottomAnchor),
                panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                panel.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            projectReport.didMove(toParent: self)
        } else if !showingProjects && projectReport.parent != nil {
            projectReport.willMove(toParent: nil)
            projectReport.view.removeFromSuperview()
            projectReport.removeFromParent()
        }
        refresh()
    }

    @IBAction private func nextAction(_ sender: Any) { navigateForward(true) }
    @IBAction private func previousAction(_ sender: Any) { navigateForward(false) }

    private func formatted(_ date: Date, export: Bool = false) -> String {
        if segment == .week { return (date as NSDate).formattedWeek() }
        if !yearFormat && !export { return DateFormatter.monthYear(isStatic: false).string(from: date) }
        let formatter = DateFormatter()
        formatter.dateFormat = yearFormat ? "yyyy" : "yyyy_MM"
        return formatter.string(from: date)
    }

    private func setup(_ newDate: Date) {
        fetchedResultsController = store.getAllProjectsWithFilterAndPartialFilterActivated()
        let unit: SummaryUnit
        switch segment {
        case .week:
            unit = .week
            entries = store.currentWeekEntries(forDate: newDate)
        case .month:
            unit = .month
            yearFormat = false
            entries = store.getListDayEntry(forMonth: newDate) ?? []
        case .year:
            unit = .year
            yearFormat = true
            entries = store.getListDayEntry(forYear: newDate) ?? []
        case .projects:
            projectReport.fetchedResultsController = fetchedResultsController
            return
        }
        selectedDateViewModel.currentlySelectedDate = newDate
        headerLabel.text = formatted(newDate).capitalized
        let days = calculator.getTargetWorkingDays(forTime: unit, andDate: newDate, andLast: entries.last)
        projectResults.removeAll()
        func calculate(_ project: Project) -> AXSummaryCalculationResult? {
            let result = calculator.calculationResult(forFetchedEntries: entries.filter { $0.project == project },
                                                      for: days, andProject: project)
            projectResults[project.objectID] = result
            return result
        }
        let totals = projects.compactMap { project -> AXSummaryCalculationResult? in
            guard let children = project.subProjects?.allObjects as? [Project], !children.isEmpty else {
                return calculate(project)
            }
            let results = children.filter { $0.filterActive?.boolValue == true }.compactMap { calculate($0) }
            let result = AXSummaryCalculationResult(calculationResults: results, with: days)
            projectResults[project.objectID] = result
            return result
        }
        calculationResult = AXSummaryCalculationResult(calculationResults: totals, with: days)
        expanded.removeAll()
        rebuildVisibleReportRows()
        active.reloadData()
    }

    override func navigateForward(_ forward: Bool) {
        let calendar = Calendar.defaultCalendar(isStatic: true)
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let delta = forward ? 1 : -1
        switch segment {
        case .week: parts.day = (parts.day ?? 1) + 7 * delta
        case .month:
            parts.day = 1
            parts.month = (parts.month ?? 1) + delta
        case .year: parts.year = (parts.year ?? 1) + delta
        case .projects: return
        }
        guard let next = calendar.date(from: parts), let old = active else { return }
        let left = old === tableView
        let outgoing = left ? tableViewConstraint! : tableView2Constraint!
        let incoming = left ? tableView2Constraint! : tableViewConstraint!
        let distance = view.bounds.width * CGFloat(delta)
        incoming.constant = distance
        view.layoutIfNeeded()
        active = left ? tableView2 : tableView
        old.dataSource = nil
        old.delegate = nil
        active.dataSource = self
        active.delegate = self
        setup(next)
        active.setContentOffset(CGPoint(x: 0, y: -active.adjustedContentInset.top), animated: false)
        incoming.constant = 0
        outgoing.constant = -distance
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
            self.view.layoutIfNeeded()
        }
    }

    @objc private func shareAction() {
        do {
            let report = try makeReportShare()
            let sheet = try report.makeSheet(anchor: navigationItem.rightBarButtonItem)
            present(sheet, animated: true)
        } catch {
            AXUtility.showWarning(error.localizedDescription, from: self)
        }
    }

    func makeReportShare() throws -> ReportShare {
        let settings = SettingsManager()
        let visible = Set(projects)
        let filtered = entries.filter { entry in
            guard let project = entry.project else { return false }
            return visible.contains(project.parent ?? project)
        }
        let data: Data
        switch segment {
        case .projects:
            data = try ProjectExport(projects: projects, settingsManager: settings).data()
        case .year:
            data = try EntriesYearExport(entries: filtered, settingsManager: settings, calculation: AXCalculation()).data()
        case .week, .month:
            guard let calculationResult else { throw ExportError.dataConstructionFailed }
            data = try EntriesExport(entries: filtered, projects: projects, mainResult: calculationResult,
                                     projectResults: projectResults, settingsManager: settings).data()
        }

        let bundle = Bundle.main
        let app = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "aXTimes"
        let scope = calendarSegmentedControl.titleForSegment(at: segment.rawValue) ?? ""
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return ReportShare(data: data,
                           filename: "\(app)_\(scope)_\(formatted(date, export: true)).csv",
                           recipient: settings.exportEmail,
                           subject: "\(app) \("Report".localized) \(formatted(date))",
                           body: "\(app) (\(version)_\(build)),\nCopyright © 2018 aXimilate Technology GmbH")
    }
}
