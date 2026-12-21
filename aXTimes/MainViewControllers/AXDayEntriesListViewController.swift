import UIKit
import CoreData

@objc(AXDayEntriesListViewController)
final class AXDayEntriesListViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    @objc var entries: [DayEntry]?
    @objc var date = Date()
    @objc var dayType: DayType?
    @objc var working = false
    var store: AXDataStore = AXDataStore.sharedInstance()
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var timeFormat = SettingsManager().timeFormatting

    override func viewDidLoad() {
        super.viewDidLoad()
        view.addSubview(table)
        table.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        table.backgroundColor = DetailPalette.canvas
        table.sectionHeaderTopPadding = 0
        table.sectionHeaderHeight = 8
        table.sectionFooterHeight = .leastNormalMagnitude
        table.delegate = self
        table.dataSource = self
        table.register(UINib(nibName: "DayEntryTableViewCell", bundle: nil), forCellReuseIdentifier: "DayEntryTableViewCell")
        table.register(UINib(nibName: "AXSummaryRegularTableViewCell", bundle: nil), forCellReuseIdentifier: "SummaryRegularCell")
        table.tableHeaderView = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: 12))
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 44
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
        NotificationCenter.default.addObserver(self, selector: #selector(contextSaved(_:)),
                                               name: .NSManagedObjectContextDidSave, object: store.managedObjectContext)
    }

    @objc private nonisolated func settingsChanged() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let format = SettingsManager().timeFormatting
            if timeFormat != format {
                timeFormat = format
                refresh()
            }
        }
    }

    @objc private func contextSaved(_ notification: Notification) {
        let changes = notification.userInfo?[NSUpdatedObjectsKey] as? Set<NSManagedObject>
        if changes?.contains(where: { $0 is Project || $0 is DayEntry || $0 is Pause }) == true {
            refresh()
        }
    }

    @objc func refresh() { if isViewLoaded { table.reloadData() } }

    func numberOfSections(in tableView: UITableView) -> Int { entries?.isEmpty == false ? 2 : 1 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : entries?.count ?? 0
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        section == 0 ? .leastNormalMagnitude : 8
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { .leastNormalMagnitude }

    private func entry(at path: IndexPath) -> DayEntry? {
        guard path.section == 1, let entries, entries.indices.contains(path.row) else { return nil }
        return entries[path.row]
    }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        if path.section == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "SummaryRegularCell", for: path)
            guard let header = cell as? AXSummaryRegularTableViewCell else { return cell }
            header.customTextLabel.textColor = DetailPalette.ink
            header.customDetailTextLabel.text = " "
            header.customImageView.image = dayType?.image ?? (working ? DayType.workImage : DayType.offImage)
            header.customTextLabel.text = dayType?.title ?? (working ? "Work day".localized : "Day off".localized)
            return header
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "DayEntryTableViewCell", for: path)
        guard let row = cell as? DayEntryTableViewCell, let item = entry(at: path) else { return cell }
        row.accessoryType = .disclosureIndicator
        row.customTextLabel.text = item.timeRangeDisplayValue(forTargetDate: date)
        row.colorView.backgroundColor = item.project?.color
        row.customDetailTextLabel.text = item.checkOutTime == nil ? "" : item.netHoursDisplayValue
        row.setCommentText(item.comment)
        row.projectTextLabel.text = item.project?.displayName()
        return row
    }

    private func details(for entry: DayEntry) -> AXDayEntryDetailsTableViewController {
        let details = AXDayEntryDetailsTableViewController()
        details.store = store
        details.dayEntry = entry
        return details
    }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        if path.section == 0 {
            showDayTypeChooserAlert()
        } else if let item = entry(at: path) {
            navigationController?.pushViewController(details(for: item), animated: true)
        }
    }

    func tableView(_ tableView: UITableView, canEditRowAt path: IndexPath) -> Bool { entry(at: path) != nil }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt path: IndexPath) -> UISwipeActionsConfiguration? {
        guard let item = entry(at: path) else { return nil }
        let action = UIContextualAction(style: .destructive, title: "Delete".localized) { [weak self] _, _, finish in
            finish(self?.delete(item, at: path) ?? false)
        }
        let configuration = UISwipeActionsConfiguration(actions: [action])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt path: IndexPath) {
        if editingStyle == .delete, let item = entry(at: path) { _ = delete(item, at: path) }
    }

    func delete(_ item: DayEntry, at path: IndexPath) -> Bool {
        guard entry(at: path) === item, item.managedObjectContext === store.managedObjectContext,
              !item.isDeleted, let deletion = store.editingContext(),
              let target = store.fetchObjectWithManagedObjectID(withChildContext: item.objectID,
                                                                 andContext: deletion) as? DayEntry else { return false }
        deletion.delete(target)
        guard AXUtility.acceptDraft(deletion, store: store, from: self, afterSave: nil) else { return false }
        // The overview can already have replaced the list during the save notification.
        guard entry(at: path) === item else { return true }
        entries?.remove(at: path.row)
        if entries?.isEmpty == true {
            table.deleteSections(IndexSet(integer: 1), with: .automatic)
        } else {
            table.deleteRows(at: [path], with: .automatic)
        }
        return true
    }

    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt path: IndexPath,
                   point: CGPoint) -> UIContextMenuConfiguration? {
        guard let item = entry(at: path) else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: { [weak self] in
            guard let self, entries?.contains(item) == true else { return nil }
            return details(for: item)
        }) { [weak self] _ in
            let copy = UIAction(title: "Copy entry".localized) { [weak self] _ in
                guard let self, entries?.contains(item) == true else { return }
                AXDayEntryDetailsTableViewController.presentCopy(for: item, from: self)
            }
            return UIMenu(children: [copy])
        }
    }

    func tableView(_ tableView: UITableView, willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
                   animator: UIContextMenuInteractionCommitAnimating) {
        guard let details = animator.previewViewController as? AXDayEntryDetailsTableViewController else { return }
        animator.addCompletion { [weak self] in
            guard let self, let item = details.dayEntry, entries?.contains(item) == true else { return }
            show(details, sender: self)
        }
    }
}
