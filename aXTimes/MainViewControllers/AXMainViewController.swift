import UIKit
import CoreData

@objc(AXMainViewController)
final class AXMainViewController: UIViewController, UIScrollViewDelegate,
                                  AXInitiateCheckInOnSpecificProjectProtocol, AXNoteViewControllerProtocol {
    @IBOutlet private var topView: UIView!
    @IBOutlet private var scrollView: UIScrollView!
    @IBOutlet private var pageControl: UIPageControl!
    @IBOutlet private var buttonView: UIView!
    @IBOutlet private weak var dataBarButtonItem: UIBarButtonItem!

    var store: AXDataStore = AXDataStore.sharedInstance()
    private let settings = SettingsManager()
    private let pauseColor = UIColor(red: 0.62, green: 0.32, blue: 0.05, alpha: 1)
    private var entry: DayEntry?
    private var pause: Pause?
    private var month: [DayEntry] = []
    private var year: [DayEntry] = []
    private var today = Date()
    private var clock: Timer?
    private let amount: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.roundingIncrement = 0.01
        formatter.roundingMode = .halfUp
        return formatter
    }()

    private final class Counter: UIView {
        let title = UILabel()
        let value = UILabel()
        let footer = UILabel()
        let comment = UILabel()
        let status = UILabel()

        let projectDot = UIView()

        func configure(time: Bool) {
            backgroundColor = .white
            layer.cornerRadius = 24
            layer.cornerCurve = .continuous
            for label in time ? [title, value, footer, comment, status] : [title, value, footer] {
                label.textAlignment = .center
                label.textColor = DetailPalette.secondary
                label.font = UIFont(name: "HelveticaNeue-Light", size: 15) ?? .systemFont(ofSize: 15, weight: .light)
                label.adjustsFontSizeToFitWidth = true
                label.minimumScaleFactor = 0.75
                addSubview(label)
            }
            value.font = UIFont(name: "HelveticaNeue-UltraLight", size: 68)
                ?? .monospacedDigitSystemFont(ofSize: 68, weight: .ultraLight)
            value.minimumScaleFactor = 0.3
            value.textColor = DetailPalette.teal
            footer.font = .systemFont(ofSize: 16, weight: .regular)
            footer.textColor = DetailPalette.ink
            status.font = .systemFont(ofSize: 14, weight: .regular)
            if time {
                projectDot.layer.cornerRadius = 5
                addSubview(projectDot)
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let width = max(0, bounds.width - 32)
            let hasProject = projectDot.backgroundColor != nil && footer.text?.isEmpty == false
            let labels: [UILabel] = [title, value, footer, comment, status]
            let rows = labels.filter {
                $0 === value || $0.text?.isEmpty == false
            }
            let height = CGFloat(rows.count - 1) * 23 + 78
            var y = (bounds.height - height) / 2
            for label in rows {
                let rowHeight: CGFloat = label === value ? 78 : 23
                let inset: CGFloat = label === footer && hasProject ? 16 : 0
                label.frame = CGRect(x: 16 + inset, y: y, width: max(0, width - inset), height: rowHeight)
                y += rowHeight
            }
            projectDot.isHidden = !hasProject
            let textWidth = min(footer.bounds.width, footer.intrinsicContentSize.width)
            projectDot.frame = CGRect(x: footer.frame.midX - textWidth / 2 - 16, y: footer.frame.midY - 5,
                                      width: 10, height: 10)
        }
    }

    private let counters = (0..<4).map { _ in Counter() }
    private var time: Counter { counters[0] }
    private var money: Counter { counters[1] }
    private var checkButton: AXRoundButton!
    private var projectButton: AXRoundButton!
    private var pauseButton: AXRoundButton!
    private var noteButton: AXRoundButton!

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Live".localized
        DetailPalette.style(navigationItem)
        view.backgroundColor = DetailPalette.canvas
        topView.backgroundColor = DetailPalette.canvas
        buttonView.backgroundColor = DetailPalette.canvas
        scrollView.backgroundColor = .clear
        scrollView.delegate = self
        pageControl.currentPageIndicatorTintColor = DetailPalette.teal
        pageControl.pageIndicatorTintColor = DetailPalette.secondary.withAlphaComponent(0.32)
        pageControl.numberOfPages = counters.count
        for counter in counters {
            counter.configure(time: counter === time)
            scrollView.addSubview(counter)
        }
        dataBarButtonItem.setTitleTextAttributes([.foregroundColor: DetailPalette.teal], for: .normal)
        dataBarButtonItem.setTitleTextAttributes([.foregroundColor: DetailPalette.secondary], for: .disabled)
        dataBarButtonItem.isEnabled = false

        func button(_ identifier: String, _ action: Selector) -> AXRoundButton {
            let item = AXRoundButton(frame: .zero, color: DetailPalette.teal, backgroundColor: .white)
            item.accessibilityIdentifier = "live." + identifier
            item.addTarget(self, action: action, for: .touchUpInside)
            view.addSubview(item)
            return item
        }
        checkButton = button("check", #selector(checkAction))
        projectButton = button("project", #selector(checkProjectAction))
        projectButton.show(symbol: "folder.badge.plus", label: "Project".localized, color: DetailPalette.teal)
        pauseButton = button("pause", #selector(pauseAction))
        noteButton = button("note", #selector(noteAction))
        noteButton.show(symbol: "square.and.pencil", label: "Note".localized, color: DetailPalette.secondary)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = scrollView.bounds.size
        let width = size.width * CGFloat(counters.count)
        let page = pageControl.currentPage
        let resized = scrollView.contentSize.width != width
        scrollView.contentSize = CGSize(width: width, height: size.height)
        for (index, counter) in counters.enumerated() {
            counter.frame = CGRect(x: CGFloat(index) * size.width + 16, y: 16,
                                   width: max(0, size.width - 32), height: max(0, size.height - 30))
        }
        if resized { scrollView.contentOffset.x = CGFloat(page) * size.width }
        layoutButtons()
    }

    private func layoutButtons() {
        let center = view.bounds.midX
        let top = pageControl.frame.maxY
        let available = view.safeAreaLayoutGuide.layoutFrame.maxY - top
        let size = max(44, min(76, (available - 76) / 2))
        let step = size + min(54, max(32, available - 2 * size - 40))
        let y = top + max(4, min(54, (available - size - step - 26) / 2))
        let spread = min(116, view.bounds.width / 3)
        checkButton.frame = CGRect(x: center - size/2, y: y, width: size, height: size)
        projectButton.frame = checkButton.frame.offsetBy(dx: 0, dy: step)
        let side = min(size, 64)
        for (button, offset) in [(pauseButton!, -spread), (noteButton!, spread)] {
            button.frame = CGRect(x: center + (entry == nil ? 0 : offset) - side/2,
                                  y: y + (size - side)/2, width: side, height: side)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        for counter in counters.dropFirst() { counter.footer.text = settings.currencyIso }
        counters[2].title.text = "Money earned this month".localized
        counters[3].title.text = "Money earned this year".localized
        refresh()
        clock?.invalidate()
        clock = Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        NotificationCenter.default.addObserver(self, selector: #selector(outsideChange),
                                               name: Notification.Name("outsidechangeOccured"), object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    override func viewWillDisappear(_ animated: Bool) {
        resignFirstResponder()
        NotificationCenter.default.removeObserver(self, name: Notification.Name("outsidechangeOccured"), object: nil)
        clock?.invalidate()
        clock = nil
        super.viewWillDisappear(animated)
    }

    @objc private nonisolated func outsideChange() {
        Task { @MainActor [weak self] in self?.refresh() }
    }

    private func refresh(animated: Bool = false) {
        today = Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE, d. MMM yyyy"
        dataBarButtonItem.title = formatter.string(from: today)
        let latest = store.previousDayEntry(withCheckinLesser: today)
        entry = latest?.checkInTime != nil && latest?.checkOutTime == nil ? latest : nil
        let last = entry?.lastSortedPause
        pause = last?.startTime != nil && last?.endTime == nil ? last : nil
        let calendar = Calendar.defaultCalendar(isStatic: true)
        let end = (entry?.checkInTime as Date?) ?? today
        func priorEntries(_ unit: Calendar.Component) -> [DayEntry] {
            guard let start = calendar.dateInterval(of: unit, for: today)?.start else { return [] }
            return store.getListDayEntriesDateBetween(start, andDate: end) ?? []
        }
        month = priorEntries(.month)
        year = priorEntries(.year)
        time.footer.text = latest?.project?.displayName()
        time.projectDot.backgroundColor = latest?.project?.color
        time.comment.text = latest?.comment
        time.status.textColor = pauseColor
        time.value.textColor = pause == nil ? DetailPalette.teal : pauseColor
        for counter in counters { counter.setNeedsLayout() }
        time.status.text = pause == nil ? nil : "Pause".localized
        if let latest, let date = (entry == nil ? latest.checkOutTime : latest.checkInTime) as Date? {
            let zone = entry == nil ? latest.checkOutTimeZone : latest.checkInTimeZone
            let local = TimeZone.current.identifier
            let sameDay = date.isSameDay(today, receiverTimeZoneName: zone, inputTimeZoneName: local)
            let sameMonth = date.isSameMonth(today, receiverTimeZoneName: zone, inputTimeZoneName: local)
            formatter.dateFormat = sameDay ? "HH:mm:ss" : (sameMonth ? "HH:mm:ss (d. MMM)" : "HH:mm:ss (d. MMM yy)")
            formatter.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? .current
            time.title.text = (entry == nil ? "Checked out at:" : "Checked in at:").localized + " " + formatter.string(from: date)
            if entry == nil {
                time.value.text = latest.netMinutes.multiplying(by: 60).numberAsSecondsToCountdownString()
                money.title.text = "Currently earned money".localized
                money.value.text = latest.incomeDisplayValueForCounter
                updateTotals(.zero)
            } else {
                updateWorkingTime()
            }
        } else {
            time.title.text = "Not yet worked today".localized
            time.value.text = NSNumber(value: 0).numberAsSecondsToCountdownString()
            money.title.text = time.title.text
            money.value.text = amount.string(from: 0)
            updateTotals(.zero)
        }
        if let pause {
            time.title.text = "Time worked today".localized + " " + (time.value.text ?? "")
            money.title.text = time.title.text
            time.value.text = pause.totalTimeUntilNowWithSeconds
            animateToPage(0)
        }
        updateButtons(animated)
    }

    private func updateButtons(_ animated: Bool) {
        let checkedIn = entry != nil
        let paused = pause != nil
        checkButton.show(symbol: checkedIn ? "arrow.right.square" : "arrow.right.to.line",
                         label: (checkedIn ? "Check-Out" : "Check-In").localized,
                         color: checkedIn ? UIColor(red: 0.68, green: 0.22, blue: 0.15, alpha: 1) : DetailPalette.teal, filled: true)
        pauseButton.show(symbol: paused ? "play.fill" : "pause.fill",
                         label: (paused ? "Continue" : "Pause").localized,
                         color: paused ? DetailPalette.teal : pauseColor, filled: paused)
        checkButton.isHidden = false
        pauseButton.isHidden = false
        noteButton.isHidden = false
        UIView.animate(withDuration: animated ? 0.25 : 0, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
            self.layoutButtons()
            self.pauseButton.alpha = checkedIn ? 1 : 0
            self.noteButton.alpha = checkedIn ? 1 : 0
            self.checkButton.alpha = paused ? 0 : 1
        } completion: { _ in
            self.checkButton.isHidden = self.pause != nil
            self.noteButton.isHidden = self.entry == nil
            self.pauseButton.isHidden = self.entry == nil
        }
    }

    private func updateTotals(_ current: NSDecimalNumber) {
        counters[2].value.text = amount.string(from: current.adding(DayEntry.income(forArray: month)))
        counters[3].value.text = amount.string(from: current.adding(DayEntry.income(forArray: year)))
    }

    private func updateWorkingTime() {
        guard let entry, !entry.isDeleted, entry.checkOutTime == nil else { return }
        time.value.text = entry.secondsWorkedUntilNowDisplayValue
        money.title.text = "Working time".localized + " " + (time.value.text ?? "")
        money.value.text = entry.incomeUntilNowDisplayValue
        updateTotals(entry.incomeUntilNow)
    }

    @objc private func tick() {
        if !Calendar.current.isDateInToday(today) {
            refresh()
        } else if let pause, !pause.isDeleted, pause.endTime == nil {
            time.value.text = pause.totalTimeUntilNowWithSeconds
        } else {
            updateWorkingTime()
        }
    }

    @objc private func checkAction() {
        if entry == nil { checkIn(nil) }
        else if pause == nil {
            checkOut()
            refresh(animated: true)
        }
    }

    private func checkIn(_ project: Project?) {
        let now = Date()
        let newEntry = store.managedObjectContext.newDayEntryEntity(withStart: now)
        AXAttendanceRecorder.performCheckIn(for: newEntry, withTime: now, with: project)
        refresh(animated: true)
    }

    private func checkOut() {
        guard let entry else { return }
        let now = Date()
        if let nav = tabBarController?.viewControllers?.dropFirst().first as? UINavigationController,
           let detail = nav.viewControllers.first as? AXOverviewViewController {
            detail.selectedDateViewModel.currentlySelectedDate = now
        }
        AXAttendanceRecorder.performCheckOut(for: entry, withTime: now)
    }

    @objc private func pauseAction() {
        guard let entry, let context = entry.managedObjectContext else { return }
        if let pause {
            AXAttendanceRecorder.finish(pause, atTime: Date())
        } else {
            entry.addToPauses(context.newPauseEntity(withStart: Date()))
        }
        refresh(animated: true)
    }

    @objc private func noteAction() {
        guard let note = storyboard?.instantiateViewController(withIdentifier: "AXNoteViewController") as? AXNoteViewController else { return }
        note.textToDisplay = entry?.comment
        note.delegate = self
        navigationController?.pushViewController(note, animated: true)
    }

    func doneChangingComment(_ comment: String?) {
        _ = AXUtility.updateComment(entry, text: comment)
        time.comment.text = entry?.comment
        time.setNeedsLayout()
    }

    @objc private func checkProjectAction() {
        let picker = AXProjectCheckinSettingsViewController()
        picker.checkInOnProjectDelegate = self
        picker.isShowCancelAndDone = true
        picker.doneButtonTitle = "Check-In".localized
        picker.controllerTitle = "settingsDefaultProject".localized
        let navigation = UINavigationController(rootViewController: picker)
        navigation.extendedLayoutIncludesOpaqueBars = true
        present(navigation, animated: true)
    }

    func triggerCheckIn(on project: Project) {
        if let pause { AXAttendanceRecorder.finish(pause, atTime: Date()) }
        if entry != nil { checkOut() }
        checkIn(project)
    }

    override var canBecomeFirstResponder: Bool { true }

    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        guard motion == .motionShake, settings.isShakeToUndo,
              let last = store.previousDayEntry(withCheckinLesser: Date()),
              last.checkInTime != nil, last.checkOutTime != nil else { return }
        let alert = UIAlertController(title: "Undo Checkout".localized, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Undo".localized, style: .default) { [weak self] _ in
            guard let self, last === store.previousDayEntry(withCheckinLesser: Date()), !last.isDeleted else { return }
            last.checkOutTime = nil
            refresh(animated: true)
        })
        alert.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
        present(alert, animated: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let width = scrollView.bounds.width
        guard width > 0 else { return }
        pageControl.currentPage = Int((scrollView.contentOffset.x / width).rounded())
    }

    private func animateToPage(_ page: Int) {
        UIView.animate(withDuration: 0.25) {
            self.scrollView.contentOffset = CGPoint(x: self.scrollView.bounds.width * CGFloat(page), y: 0)
        }
    }

    @IBAction private func pageControlAction(_ sender: Any) { animateToPage(pageControl.currentPage) }
}
