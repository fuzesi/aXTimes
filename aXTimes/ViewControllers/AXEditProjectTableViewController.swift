import UIKit
import CoreData

@objc(AXEditProjectTableViewController)
final class AXEditProjectTableViewController: UITableViewController, UITextFieldDelegate,
    AXDefaultCommentViewControllerDelegate, AXNumbersTextFieldTableViewCellProtocol,
    AXTimeUnitSettingsTableViewControllerDelegate, AXRoundingSettingsTableViewControllerDelegate {
    private enum Row: Int {
        case name, code, wage, budget, color, description, customer, comment
        case start, end, picker, basis, unit, rounding, delete
    }
    private var sections: [[Row]] = [
        [.name, .code, .color, .description, .customer, .comment],
        [.start, .end],
        [.wage, .basis, .budget, .unit, .rounding]
    ]
    private var editingNote: Row?
    private var editingDate: Row?
    private let settings = SettingsManager()
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM.yyyy"
        return formatter
    }()
    private let inputID = NSStringFromClass(AXTextFieldTableViewCell.self)
    private let numberID = NSStringFromClass(AXNumbersTextFieldTableViewCell.self)
    private let store: AXDataStore
    private var draft: NSManagedObjectContext?
    private lazy var dismissTap = UITapGestureRecognizer(target: self, action: #selector(donePressed))
    var project: Project?
    var controllerTitle: String?
    var newProject = false

    init(store: AXDataStore = AXDataStore.sharedInstance()) {
        self.store = store
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        store = AXDataStore.sharedInstance()
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = controllerTitle
        for id in [inputID, numberID, "ColorRightSideTableViewCell", "AXStandardTableViewCell",
                   "AXDatePickerTableViewCell", "DeletionCell", "SegmentedControlCell"] {
            tableView.register(UINib(nibName: id, bundle: nil), forCellReuseIdentifier: id)
        }
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
        navigationItem.rightBarButtonItem?.tintColor = DetailPalette.teal
        navigationItem.rightBarButtonItem?.isEnabled = false
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44

        guard let context = store.editingContext() else { cancel(); return }
        draft = context
        if newProject {
            let position = store.projectPosition()
            guard position != NSNotFound, let basic = store.getBasicProject() else { cancel(); return }
            let item = Project(context: context)
            item.active = true
            item.useSubProjectsBudget = false
            item.budget = .zero
            item.code = ""
            item.name = ""
            item.projectDescription = ""
            item.colourAsHex = settings.colorForProject().hex
            item.defaultComment = basic.defaultComment
            item.defaultProject = false
            item.basicProject = false
            item.fromDate = Date().truncateHours() as NSDate
            item.toDate = item.fromDate?.addingMonths(2) as NSDate?
            item.hourlyWage = basic.hourlyWage
            item.position = NSNumber(value: position)
            item.roundingBehaviour = basic.roundingBehaviour
            item.timeUnit = basic.timeUnit
            item.filterActive = true
            item.partialFilterActive = true
            project = item
        } else {
            guard let id = project?.objectID,
                  let item = store.fetchObjectWithManagedObjectID(withChildContext: id, andContext: context) as? Project else {
                project = nil
                cancel()
                return
            }
            project = item
            sections.append([.delete])
        }
        SettingsStyle.configure(tableView, navigationItem)
    }

    override func viewWillAppear(_ animated: Bool) {
        updateDoneButton()
        tableView.reloadData()
        super.viewWillAppear(animated)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].count
    }

    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        switch sections[indexPath.section][indexPath.row] {
        case .picker: return 162
        case .name, .code, .wage, .budget:
            return max(55, ceil(UIFont.preferredFont(forTextStyle: .body).lineHeight) + 16)
        default: return UITableView.automaticDimension
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sections[indexPath.section][indexPath.row]
        switch row {
        case .name, .code:
            let cell = tableView.dequeueReusableCell(withIdentifier: inputID, for: indexPath)
            guard let input = cell as? AXTextFieldTableViewCell else { return cell }
            SettingsStyle.input(input)
            input.customTextLabel.text = row == .name ? "Name".localized : "Code".localized
            input.textField.text = row == .name ? project?.name : project?.code
            input.textField.placeholder = row == .name ? "Required".localized : ""
            configure(input.textField, for: row)
            return input
        case .wage, .budget:
            let cell = tableView.dequeueReusableCell(withIdentifier: numberID, for: indexPath)
            guard let number = cell as? AXNumbersTextFieldTableViewCell else { return cell }
            let calculated = row == .budget && project?.useSubProjectsBudget?.boolValue == true
            if row == .wage {
                number.customTextLabel.text = "\("Hourly wage".localized) (\(settings.currencyIso))"
                number.textField.text = project?.hourlyWage?.stringValueNumberFormatted()
            } else {
                number.customTextLabel.text = "Budget in days".localized + (calculated ? " (\("Subprojects".localized))" : "")
                let value = calculated ? project?.sumOfSubProjectBudgets : project?.budget
                number.textField.text = value?.stringValueNumberFormatted()
            }
            number.isUserInteractionEnabled = !calculated
            number.textField.placeholder = ""
            SettingsStyle.input(number)
            number.customTextLabel.numberOfLines = 2
            number.textField.setContentCompressionResistancePriority(.defaultHigh + 1, for: .horizontal)
            if calculated {
                // Keep the label legible while the entire calculated row stays read-only.
                number.customTextLabel.isEnabled = true
                number.customTextLabel.textColor = DetailPalette.secondary
                number.textField.textColor = DetailPalette.secondary
            }
            number.delegate = self
            configure(number.textField, for: row)
            return number
        case .basis:
            let cell = tableView.dequeueReusableCell(withIdentifier: "SegmentedControlCell", for: indexPath)
            guard let basis = cell as? SegmentedControlCell else { return cell }
            basis.selectionStyle = .none
            SettingsStyle.label(basis.customTextLabel)
            basis.customTextLabel.numberOfLines = 0
            basis.segmentedControl.selectedSegmentTintColor = DetailPalette.teal
            basis.segmentedControl.setTitleTextAttributes([.foregroundColor: DetailPalette.ink], for: .normal)
            basis.segmentedControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
            basis.customTextLabel.text = "Budget based on".localized
            basis.segmentedControl.setTitle("Project".localized, forSegmentAt: 0)
            basis.segmentedControl.setTitle("Subprojects".localized, forSegmentAt: 1)
            basis.segmentedControl.selectedSegmentIndex = project?.useSubProjectsBudget?.boolValue == true ? 1 : 0
            basis.segmentedControl.addTarget(self, action: #selector(changeBasis(_:)), for: .valueChanged)
            return basis
        case .color:
            let cell = tableView.dequeueReusableCell(withIdentifier: "ColorRightSideTableViewCell", for: indexPath)
            guard let color = cell as? ColorRightSideTableViewCell else { return cell }
            SettingsStyle.label(color.customTextLabel)
            color.customTextLabel.text = "Colour".localized
            color.colorView.backgroundColor = project?.color
            color.accessoryType = .disclosureIndicator
            return color
        case .description, .comment:
            let cell = tableView.dequeueReusableCell(withIdentifier: "AXStandardTableViewCell", for: indexPath)
            guard let note = cell as? AXStandardTableViewCell else { return cell }
            EntryEditorStyle.labels(note.customTextLabel, note.customDetailTextLabel, active: false)
            note.selectionStyle = .default
            note.accessoryType = .disclosureIndicator
            note.customTextLabel.text = row == .description ? "Description".localized : "Default Comment".localized
            note.customDetailTextLabel.text = row == .description ? project?.projectDescription : project?.defaultComment
            return note
        case .end:
            let cell = tableView.dequeueReusableCell(withIdentifier: "DeletionCell", for: indexPath)
            guard let end = cell as? DeletionCell else { return cell }
            end.selectionStyle = .default
            end.customTextLabel.text = "End".localized
            end.customDetailTextLabel.text = project?.toDate.map { dateFormatter.string(from: $0 as Date) } ?? ""
            EntryEditorStyle.labels(end.customTextLabel, end.customDetailTextLabel, active: editingDate == .end)
            end.deletionButton.setImage(UIImage(systemName: "trash"), for: .normal)
            end.deletionButton.accessibilityLabel = "End".localized + ", " + "Clear".localized
            end.deletionButton.isHidden = project?.toDate == nil
            end.deletionButton.addTarget(self, action: #selector(clearEnd), for: .touchUpInside)
            return end
        case .picker:
            return dateCell(at: indexPath)
        case .customer, .start, .unit, .rounding, .delete:
            let id = String(describing: row)
            let cell = tableView.dequeueReusableCell(withIdentifier: id)
                ?? UITableViewCell(style: .value1, reuseIdentifier: id)
            cell.backgroundColor = .white
            SettingsStyle.standard(cell)
            cell.accessoryType = row == .start || row == .delete ? .none : .disclosureIndicator
            switch row {
            case .customer:
                cell.textLabel?.text = "Client".localized
                cell.detailTextLabel?.text = project?.customer?.displayName ?? "No Client".localized
            case .start:
                cell.textLabel?.text = "Start".localized
                cell.detailTextLabel?.text = project?.fromDate.map { dateFormatter.string(from: $0 as Date) }
                if editingDate == .start { cell.textLabel?.textColor = DetailPalette.teal }
            case .unit:
                cell.textLabel?.text = LocalizationConstants.timeUnit
                cell.detailTextLabel?.text = "\(project?.timeUnit?.stringValue ?? "") \(LocalizationConstants.minuteShort)"
            case .rounding:
                cell.textLabel?.text = LocalizationConstants.rounding
                cell.detailTextLabel?.text = GlobalConstants.roundingBehaviourNames[Int(rounding.rawValue)]
            case .delete:
                cell.textLabel?.text = "Delete Project".localized
                cell.textLabel?.textColor = .systemRed
                cell.detailTextLabel?.text = " "
            default: break
            }
            return cell
        }
    }

    private func configure(_ field: UITextField, for row: Row) {
        field.tag = row.rawValue
        field.delegate = self
        field.addTarget(self, action: #selector(updateField(_:)), for: .editingChanged)
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch sections[indexPath.section][indexPath.row] {
        case .color:
            guard let project else { return }
            let colors = ColorPickerViewController()
            colors.viewModel = ColorPickerViewModel(colors: settings.colorPool, currentColorProvider: project)
            navigationController?.pushViewController(colors, animated: true)
        case .customer:
            let clients = AXClientSelectionTableViewController()
            clients.project = project
            navigationController?.pushViewController(clients, animated: true)
        case .comment, .description:
            editingNote = sections[indexPath.section][indexPath.row]
            let notes = AXDefaultCommentViewController()
            notes.delegate = self
            notes.controllerTitle = editingNote == .description ? "Description".localized : "Default Comment".localized
            notes.initialString = editingNote == .description ? project?.projectDescription : project?.defaultComment
            navigationController?.pushViewController(notes, animated: true)
        case .start, .end:
            let row = sections[indexPath.section][indexPath.row]
            showDate(row == editingDate ? nil : row)
        case .unit:
            let units = AXTimeUnitSettingsTableViewController()
            units.delegate = self
            units.initialValue = project?.timeUnit?.uintValue ?? 0
            navigationController?.pushViewController(units, animated: true)
        case .rounding:
            let rules = AXRoundingSettingsTableViewController()
            rules.delegate = self
            rules.initialValue = rounding
            navigationController?.pushViewController(rules, animated: true)
        case .delete:
            let alert = deletionPrompt()
            alert.popoverPresentationController?.sourceView = tableView
            alert.popoverPresentationController?.sourceRect = tableView.rectForRow(at: indexPath)
            present(alert, animated: true)
        default: break
        }
    }

    private var rounding: RoundingBehaviour { project?.actualRoundingBehaviour ?? .default }

    func setSelectedTimeUnit(_ timeUnitInMinutes: UInt) {
        project?.timeUnit = NSNumber(value: timeUnitInMinutes)
    }

    func setSelectedRoundingBehaviour(_ roundingBehaviour: RoundingBehaviour) {
        project?.roundingBehaviour = NSNumber(value: roundingBehaviour.rawValue)
    }

    func setStringFromTextView(_ text: String?) {
        if editingNote == .description { project?.projectDescription = text }
        if editingNote == .comment { project?.defaultComment = text }
    }

    @objc private func changeBasis(_ control: UISegmentedControl) {
        donePressed()
        project?.useSubProjectsBudget = NSNumber(value: control.selectedSegmentIndex == BudgetCalculationBasis.subprojects.rawValue)
        tableView.reloadRows(at: [IndexPath(row: 2, section: 2)], with: .none)
    }

    private func showDate(_ row: Row?) {
        editingDate = row
        if row == .end, project?.toDate == nil {
            project?.toDate = project?.fromDate?.addingDays(30) as NSDate?
        }
        switch row {
        case .start: sections[1] = [.start, .picker, .end]
        case .end: sections[1] = [.start, .end, .picker]
        default: sections[1] = [.start, .end]
        }
        tableView.reloadSections(IndexSet(integer: 1), with: .fade)
    }

    @objc private func clearEnd() {
        project?.toDate = nil
        showDate(nil)
    }

    private func dateCell(at path: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "AXDatePickerTableViewCell", for: path)
        guard let picker = (cell as? AXDatePickerTableViewCell)?.datePicker else { return cell }
        picker.datePickerMode = .date
        EntryEditorStyle.picker(picker)
        picker.minimumDate = nil
        picker.maximumDate = nil
        if editingDate == .start {
            picker.maximumDate = project?.toDate?.addingDays(-1)
            picker.date = project?.fromDate as Date? ?? Date()
        } else {
            picker.minimumDate = project?.fromDate?.addingDays(1)
            picker.date = project?.toDate as Date? ?? Date()
        }
        picker.addTarget(self, action: #selector(changeDate(_:)), for: .valueChanged)
        return cell
    }

    @objc private func changeDate(_ picker: UIDatePicker) {
        guard let editingDate, let index = sections[1].firstIndex(of: editingDate) else { return }
        let date = picker.date.truncateHours() as NSDate
        if editingDate == .start { project?.fromDate = date } else { project?.toDate = date }
        tableView.reloadRows(at: [IndexPath(row: index, section: 1)], with: .none)
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        if dismissTap.view == nil { view.addGestureRecognizer(dismissTap) }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        view.removeGestureRecognizer(dismissTap)
        updateField(textField)
        if let cell = tableView.visibleCells.first(where: { textField.isDescendant(of: $0) }),
           let path = tableView.indexPath(for: cell) {
            tableView.reloadRows(at: [path], with: .automatic)
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func donePressed() { view.endEditing(false) }

    @objc private func updateField(_ sender: UITextField) {
        let text = sender.text ?? ""
        let trimmed = (text as NSString).trim()
        switch Row(rawValue: sender.tag) {
        case .name: project?.name = trimmed
        case .code: project?.code = trimmed
        case .wage, .budget:
            let formatter = NumberFormatter.reportFormatter(cached: true)
            guard let value = formatter.number(from: trimmed.isEmpty ? "0" : text)?.decimalNumber else { return }
            if sender.tag == Row.wage.rawValue {
                project?.hourlyWage = value
            } else if project?.useSubProjectsBudget?.boolValue != true {
                project?.budget = value
            }
        default: return
        }
        updateDoneButton()
    }

    private func updateDoneButton() {
        navigationItem.rightBarButtonItem?.isEnabled = project?.name?.isEmpty == false
    }

    @objc private func cancel() {
        donePressed()
        dismiss(animated: true)
    }

    @objc private func done() {
        donePressed()
        guard let draft, let project, project.name?.isEmpty == false else { return }
        var setDefault = false
        if newProject {
            let count = store.getCountForAllManagedObjects(for: Project.self)
            guard count != NSNotFound else { return }
            if count == 1 {
                guard let basic = store.getBasicProject(with: draft) else { return }
                basic.defaultProject = false
                project.defaultProject = true
                setDefault = true
            }
        }
        if let start = project.fromDate { project.configure(withStart: start as Date) }
        if let end = project.toDate { project.configure(withEnd: end as Date) }
        guard AXUtility.acceptDraft(draft, store: store, from: self, afterSave: { [settings, setDefault] in
            if setDefault {
                settings.isCheckinSettingNoProject = false
                settings.isCheckinSettingLastProject = false
            }
            settings.advanceProjectColorRotation()
        }) else { return }
        dismiss(animated: true)
    }

    private func hasEntries(_ item: Project) -> Bool {
        if (item.dayEntries?.count ?? 0) > 0 { return true }
        for case let child as Project in item.subProjects?.allObjects ?? [] {
            if (child.dayEntries?.count ?? 0) > 0 { return true }
        }
        return false
    }

    func deletionPrompt() -> UIAlertController {
        if let project, hasEntries(project) {
            let alert = UIAlertController(title: "Warning".localized, message: "projectDeletionForbidden".localized,
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK".localized, style: .default))
            return alert
        }
        let alert = UIAlertController(title: "Question".localized,
                                      message: "Do you wish to delete this project?".localized,
                                      preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "Delete Project".localized, style: .destructive) { [weak self] _ in
            self?.deleteProject()
        })
        alert.addAction(UIAlertAction(title: "Cancel".localized, style: .cancel))
        return alert
    }

    func deleteProject() {
        // Recheck the stored relationship in a separate context before deleting.
        guard !newProject, let id = project?.objectID, let deletion = store.editingContext(),
              let target = store.fetchObjectWithManagedObjectID(withChildContext: id, andContext: deletion) as? Project,
              target.parent == nil, !target.isBasic, !hasEntries(target) else { return }
        let resetDefault = target.defaultProject?.boolValue == true
        if resetDefault {
            guard let basic = store.getBasicProject(with: deletion), basic !== target else { return }
            basic.defaultProject = true
        }
        deletion.delete(target)
        guard AXUtility.acceptDraft(deletion, store: store, from: self, afterSave: {
            if resetDefault {
                let settings = SettingsManager()
                settings.isCheckinSettingNoProject = true
                settings.isCheckinSettingLastProject = false
            }
        }) else { return }
        if let root = presentingViewController as? AXRootViewController,
           let tabs = root.contentViewController as? UITabBarController,
           let controllers = tabs.viewControllers, controllers.indices.contains(3),
           let navigation = controllers[3] as? UINavigationController {
            navigation.popViewController(animated: false)
        }
        dismiss(animated: true)
    }
}
