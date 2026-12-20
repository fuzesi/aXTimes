import UIKit
import CoreData

@objc(AXCalendarWeekdayHeader)
final class AXCalendarWeekdayHeader: UIView {
    @objc var calendar = NSCalendar(calendarIdentifier: .gregorian)!
    private let labels = (0..<7).map { _ in UILabel() }

    @objc func reload() {
        let formatter = DateFormatter()
        formatter.locale = calendar.locale
        formatter.timeZone = calendar.timeZone
        for (index, label) in labels.enumerated() {
            if label.superview == nil {
                label.textAlignment = .center
                label.textColor = .black
                label.font = .systemFont(ofSize: 11)
                addSubview(label)
            }
            let day = (calendar.firstWeekday - 1 + index) % 7
            label.text = formatter.shortStandaloneWeekdaySymbols[day].uppercased(with: calendar.locale)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width / 7
        for (index, label) in labels.enumerated() {
            label.frame = CGRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height)
        }
    }
}

@objc(AXCalendarDayCell)
final class AXCalendarDayCell: UIView {
    weak var owner: AXOverviewViewController?
    let squareView = UIView()
    let circleView = UIView()
    let textLabel = UILabel()
    @objc private let axDotsContainer = UIView()
    @objc private var axDots: [UIView] = []
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd"
        return formatter
    }()
    var date = Date() {
        didSet {
            textLabel.text = Self.formatter.string(from: date)
            accessibilityLabel = DateFormatter.localizedString(from: date, dateStyle: .full, timeStyle: .none)
            owner?.prepareDayView(self)
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        squareView.isHidden = true
        squareView.layer.borderWidth = 2
        squareView.layer.cornerRadius = 2
        circleView.isHidden = true
        axDotsContainer.isHidden = true
        textLabel.textAlignment = .center
        textLabel.font = .systemFont(ofSize: UIFont.systemFontSize)
        for part in [squareView, circleView, axDotsContainer, textLabel] { addSubview(part) }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(axDidTouch)))
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { nil }

    @objc private func axDidTouch() { owner?.selectDate(date) }

    func setDotViewColors(_ colors: [UIColor]) {
        for dot in axDots { dot.removeFromSuperview() }
        axDots = colors.prefix(4).map { color in
            let dot = UIView()
            dot.backgroundColor = color
            axDotsContainer.addSubview(dot)
            return dot
        }
        axDotsContainer.isHidden = axDots.isEmpty
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = min(bounds.width, bounds.height)
        let center = CGPoint(x: bounds.midX, y: bounds.midY - 5)
        let square = max(0, round(size * 0.9) - 10)
        squareView.bounds.size = CGSize(width: square, height: square)
        squareView.center = center
        let circle = max(0, round(size * 0.55 - 1))
        circleView.bounds.size = CGSize(width: circle, height: circle)
        circleView.center = center
        circleView.layer.cornerRadius = circle / 2
        textLabel.frame = bounds
        textLabel.center = center
        let diameter = round(size / 9)
        let spacing = diameter * 1.3
        let width = CGFloat(axDots.count) * spacing
        axDotsContainer.frame = CGRect(x: center.x - width / 2, y: center.y + size * 0.27, width: width, height: diameter)
        for (index, dot) in axDots.enumerated() {
            dot.frame = CGRect(x: CGFloat(index) * spacing, y: 0, width: diameter, height: diameter)
            dot.layer.cornerRadius = diameter / 2
        }
    }
}

@objc(AXCalendarGridView)
final class AXCalendarGridView: UIView {
    weak var owner: AXOverviewViewController?
    @objc let weekdayHeader = AXCalendarWeekdayHeader()
    @objc let dayCells = (0..<42).map { _ in AXCalendarDayCell() }
    @objc var weekModeEnabled = false
    @objc var date = Date() {
        didSet {
            guard let owner else { return }
            let calendar = owner.displayCalendar
            weekdayHeader.calendar = calendar as NSCalendar
            weekdayHeader.reload()
            let first = weekModeEnabled ? date : calendar.dateInterval(of: .month, for: date)?.start ?? date
            guard let start = calendar.dateInterval(of: .weekOfYear, for: first)?.start else { return }
            for (index, day) in dayCells.enumerated() {
                day.isHidden = weekModeEnabled && index >= 7
                if !day.isHidden, let value = calendar.date(byAdding: .day, value: index, to: start) {
                    day.owner = owner
                    day.date = value
                }
            }
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        addSubview(weekdayHeader)
        for cell in dayCells { addSubview(cell) }
        installSwipes(on: self)
    }

    required init?(coder: NSCoder) { nil }

    func installSwipes(on target: UIView) {
        for direction: UISwipeGestureRecognizer.Direction in [.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swipePage(_:)))
            swipe.direction = direction
            target.addGestureRecognizer(swipe)
        }
    }

    @objc func swipePage(_ swipe: UISwipeGestureRecognizer) {
        guard let owner else { return }
        let calendar = owner.displayCalendar
        let step = swipe.direction == .left ? 1 : -1
        guard let next = calendar.date(byAdding: weekModeEnabled ? .weekOfYear : .month, value: step, to: date) else { return }
        owner.selectDate(weekModeEnabled ? next : calendar.dateInterval(of: .month, for: next)?.start ?? next)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width / 7
        let height = bounds.height / (weekModeEnabled ? 2 : 7)
        weekdayHeader.frame = CGRect(x: 0, y: 0, width: bounds.width, height: height)
        for (index, cell) in dayCells.enumerated() {
            cell.frame = CGRect(x: CGFloat(index % 7) * width, y: CGFloat(1 + index / 7) * height, width: width, height: height)
        }
    }
}

@objc(AXOverviewViewController)
final class AXOverviewViewController: UIViewController, @preconcurrency NSFetchedResultsControllerDelegate {
    @objc var selectedDateViewModel = SelectedDateViewModel(date: Date())
    let curDaySelectionArray = NSMutableArray()
    @objc let calendarMenuView = UILabel()
    @objc let calendarContentView = AXCalendarGridView()
    @objc let containerView = UIView()
    @objc lazy var calendarContentViewHeightConstraint = calendarContentView.heightAnchor.constraint(equalToConstant: 300)
    @objc let aXDayEntriesListViewController = AXDayEntriesListViewController()
    @objc var displayCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        calendar.timeZone = .current
        return calendar
    }()
    private let store: AXDataStore = AXDataStore.sharedInstance()
    private typealias Results = NSFetchedResultsController<NSFetchRequestResult>
    private var entries: Results?
    private var types: Results?
    private var weeks: Results?
    private var entrySections: [String: Int] = [:]
    private var typeSections: [String: Int] = [:]
    private var workingWeek = SettingsManager().workingWeek
    private lazy var switchButton = UIBarButtonItem(image: UIImage(named: "week"), style: .plain, target: self, action: #selector(switchView))
    private lazy var add = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(insertNewObject))

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Detail".localized
        view.backgroundColor = .white
        calendarMenuView.textAlignment = .center
        calendarMenuView.isUserInteractionEnabled = true
        calendarContentView.owner = self
        calendarContentView.installSwipes(on: calendarMenuView)
        for part in [calendarMenuView, calendarContentView, containerView] {
            view.addSubview(part)
            part.translatesAutoresizingMaskIntoConstraints = false
            part.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
            part.trailingAnchor.constraint(equalTo: view.trailingAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            calendarMenuView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            calendarMenuView.heightAnchor.constraint(equalToConstant: 50),
            calendarContentView.topAnchor.constraint(equalTo: calendarMenuView.bottomAnchor),
            calendarContentViewHeightConstraint,
            containerView.topAnchor.constraint(equalTo: calendarContentView.bottomAnchor),
            containerView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        let filter = UIBarButtonItem(image: UIImage(named: "filter"), style: .plain, target: self, action: #selector(showMenu))
        let today = UIBarButtonItem(title: "Today".localized, style: .plain, target: self, action: #selector(showToday))
        today.setTitleTextAttributes([.foregroundColor: UIColor.black], for: .normal)
        navigationItem.leftBarButtonItems = [filter, today]
        switchButton.accessibilityLabel = "calendar_show_week".localized
        navigationItem.rightBarButtonItems = [add, switchButton]
        let list = aXDayEntriesListViewController
        addChild(list)
        list.view.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(list.view)
        NSLayoutConstraint.activate([
            list.view.topAnchor.constraint(equalTo: containerView.topAnchor),
            list.view.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            list.view.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            list.view.trailingAnchor.constraint(equalTo: containerView.trailingAnchor)
        ])
        list.didMove(toParent: self)
        loadResults()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(saved(_:)), name: .NSManagedObjectContextDidSave, object: store.managedObjectContext)
        center.addObserver(self, selector: #selector(loadResults), name: .importDataFinished, object: nil)
        center.addObserver(self, selector: #selector(settingsChanged), name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
        center.addObserver(self, selector: #selector(jump(_:)), name: Notification.Name("jumpToDate"), object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        selectDate(selectedDateViewModel.currentlySelectedDate)
    }

    @objc private func showMenu() { menuRoot?.presentLeftMenuViewController() }
    @objc private func showToday() { selectDate(Date()) }

    @objc private func switchView() {
        calendarContentView.weekModeEnabled.toggle()
        let week = calendarContentView.weekModeEnabled
        switchButton.image = UIImage(named: week ? "month" : "week")
        switchButton.accessibilityLabel = (week ? "calendar_show_month" : "calendar_show_week").localized
        calendarContentViewHeightConstraint.constant = week ? 86 : 300
        selectDate(selectedDateViewModel.currentlySelectedDate)
        view.layoutIfNeeded()
    }

    @objc private func insertNewObject() {
        let date = selectedDateViewModel.currentlySelectedDate
        if let last = dayEntries(date).last,
           last.checkOutTime?.isSameDay(date, receiver: last.checkInTimeZone, input: NSTimeZone.system.identifier) != true {
            AXUtility.showWarning("You cannot add a new entry as long as there is another incomplete entry for the same day or because you checked out on another date.".localized, from: self)
            return
        }
        if let prior = store.previousDayEntry(withCheckinLesser: date),
           let start = prior.checkInTime as Date?, let end = prior.checkOutTime as Date?,
           start < date, date < end, !start.isSameDay(date), !end.isSameDay(date) {
            AXUtility.showWarning("You cannot create a new entry since there is already an entry with a Check-In time before this date and a Check-Out time after this date.".localized, from: self)
            return
        }
        let editor = AXDayEntryEditViewController()
        editor.newDayEntry = true
        editor.date = date
        let navigation = UINavigationController(rootViewController: editor)
        navigation.extendedLayoutIncludesOpaqueBars = true
        present(navigation, animated: true)
    }

    @objc private func handleLongPress(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, let day = press.view as? AXCalendarDayCell else { return }
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        curDaySelectionArray.setArray(dates(from: selectedDateViewModel.currentlySelectedDate, through: day.date))
        showDayArrayTypeChooserAlert()
    }

    @objc(datesFromDate:throughDate:)
    func dates(from first: Date, through last: Date) -> [Date] {
        var day = displayCalendar.startOfDay(for: min(first, last))
        let end = displayCalendar.startOfDay(for: max(first, last))
        var result: [Date] = []
        while day <= end {
            result.append(day)
            guard let next = displayCalendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    @objc func prepareDayView(_ day: AXCalendarDayCell) {
        let name = "com.aximilate.axtimes.calendar.rangeSelection"
        if day.gestureRecognizers?.contains(where: { $0.name == name }) != true {
            let press = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            press.name = name
            press.minimumPressDuration = 0.45
            day.addGestureRecognizer(press)
        }
        let date = day.date
        let sameMonth = displayCalendar.isDate(date, equalTo: calendarContentView.date, toGranularity: .month)
        let selected = displayCalendar.isDate(selectedDateViewModel.currentlySelectedDate, inSameDayAs: date)
        let today = sameMonth && displayCalendar.isDateInToday(date)
        day.squareView.isHidden = !selected
        day.squareView.backgroundColor = .clear
        day.squareView.layer.borderColor = (selected ? UIColor(white: 66/255, alpha: 1) : .clear).cgColor
        day.circleView.isHidden = !today
        day.circleView.backgroundColor = UIColor(red: 37/255, green: 30/255, blue: 49/255, alpha: 1)
        day.textLabel.textColor = today ? .white : .black
        guard sameMonth else {
            day.setDotViewColors([])
            day.textLabel.textColor = UIColor(white: 238/255, alpha: 1)
            return
        }
        day.setDotViewColors(DayEntry.distinctParentProjects(forArray: dayEntries(date)).map(\.color))
        if let type = dayType(date) {
            if type.isWork && !type.isVacation && !type.isSickness {
                day.textLabel.textColor = .black
            } else {
                day.squareView.backgroundColor = type.primaryColor
                day.squareView.isHidden = false
                day.textLabel.textColor = .white
            }
        } else if !working(date) {
            day.textLabel.textColor = UIColor(white: 158/255, alpha: 1)
        }
    }

    private func working(_ date: Date) -> Bool {
        let parts = displayCalendar.dateComponents([.year, .month, .day, .weekday], from: date)
        let key = (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
        let settings = weeks?.fetchedObjects as? [WorkingWeekSetting] ?? []
        let match = settings.filter { item in
            let year = item.year?.intValue ?? 0
            let month = item.month?.intValue ?? 0
            return year * 10000 + month * 100 + (item.day?.intValue ?? 0) >= key
        }.min { ($0.validUntil as Date? ?? .distantFuture) < ($1.validUntil as Date? ?? .distantFuture) }
        let week = match?.workingWeek ?? workingWeek
        let index = Int(AXUtility.mondayBasedWeekday(UInt(parts.weekday ?? 1)))
        return week.indices.contains(index) && week[index].boolValue
    }

    @objc func selectDate(_ date: Date) {
        selectedDateViewModel.currentlySelectedDate = date
        add.isEnabled = date <= Date()
        calendarContentView.date = date
        calendarMenuView.text = DateFormatter.monthYear(isStatic: true).string(from: date)
        let list = aXDayEntriesListViewController
        list.date = date
        list.entries = dayEntries(date)
        list.dayType = dayType(date)
        list.working = working(date)
        list.refresh()
    }

    private func dayEntries(_ date: Date) -> [DayEntry] {
        guard let i = entrySections[(date as NSDate).dayKey()], let sections = entries?.sections,
              sections.indices.contains(i) else { return [] }
        return sections[i].objects as? [DayEntry] ?? []
    }

    private func dayType(_ date: Date) -> DayType? {
        guard let i = typeSections[(date as NSDate).dayKey()], let sections = types?.sections,
              sections.indices.contains(i) else { return nil }
        return sections[i].objects?.first as? DayType
    }

    @objc private func loadResults() {
        entries = store.getAllDayEntryEntitiesHonouringFilter()
        types = store.getAllDayTypeEntities()
        weeks = store.getAllWorkingWeekSettingEntities()
        for result in [entries, types, weeks] { result?.delegate = self }
        refresh()
    }

    private func refresh() {
        func index(_ result: Results?) -> [String: Int] {
            Dictionary(uniqueKeysWithValues: (result?.sections ?? []).enumerated().map { ($0.element.name, $0.offset) })
        }
        entrySections = index(entries)
        typeSections = index(types)
        selectDate(selectedDateViewModel.currentlySelectedDate)
    }

    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) { refresh() }

    @objc private func saved(_ notification: Notification) {
        for key in [NSInsertedObjectsKey, NSDeletedObjectsKey, NSUpdatedObjectsKey] {
            if (notification.userInfo?[key] as? Set<NSManagedObject>)?.contains(where: { $0 is Project }) == true {
                loadResults()
                return
            }
        }
    }

    @objc private nonisolated func settingsChanged() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let week = SettingsManager().workingWeek
            if workingWeek != week {
                workingWeek = week
                selectDate(selectedDateViewModel.currentlySelectedDate)
            }
        }
    }

    @objc private func jump(_ notification: Notification) {
        if let date = notification.object as? Date { selectDate(date) }
    }
}
