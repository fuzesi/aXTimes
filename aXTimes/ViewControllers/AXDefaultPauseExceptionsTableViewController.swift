import UIKit
import CoreData

@objc(AXDefaultPauseExceptionsTableViewController)
final class AXDefaultPauseExceptionsTableViewController: UITableViewController {
    private let context: NSManagedObjectContext
    private var weekdays: [String] = []
    private var activeDays: Set<Int> = []

    init(context: NSManagedObjectContext) {
        self.context = context
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        context = AXDataStore.sharedInstance().managedObjectContext
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        SettingsStyle.configure(tableView, navigationItem)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Locale.preferredLanguages.first ?? Locale.current.identifier)
        let symbols = formatter.weekdaySymbols ?? Calendar.current.weekdaySymbols
        weekdays = Array(symbols.dropFirst()) + symbols.prefix(1)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Reset".localized, style: .plain,
                                                           target: self, action: #selector(reset))
        navigationItem.rightBarButtonItem?.setTitleTextAttributes([.foregroundColor: DetailPalette.teal], for: .normal)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        reloadDays()
    }

    override func viewWillAppear(_ animated: Bool) {
        reloadDays()
        super.viewWillAppear(animated)
    }

    private func reloadDays() {
        do {
            activeDays = Set(try context.fetch(DefaultPauseSetting.fetchRequest()).compactMap { $0.dayOfWeek?.intValue })
            tableView.reloadData()
        } catch {
            AXDataStore.sharedInstance()?.reportReadFailure(error as NSError)
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { weekdays.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Cell")
            ?? UITableViewCell(style: .value1, reuseIdentifier: "Cell")
        cell.backgroundColor = .white
        SettingsStyle.standard(cell)
        cell.textLabel?.text = weekdays[indexPath.row]
        cell.detailTextLabel?.text = activeDays.contains(indexPath.row) ? "On".localized : "Off".localized
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let editor = AXDefaultPauseTableViewController.editor(context: context, weekday: (indexPath.row, weekdays[indexPath.row]))
        navigationController?.pushViewController(editor, animated: true)
    }

    @objc private func reset() {
        if Self.clearExceptions(in: context) { reloadDays() }
    }

    static func clearExceptions(in context: NSManagedObjectContext) -> Bool {
        do {
            for entry in try context.fetch(DefaultPauseSetting.fetchRequest()) { context.delete(entry) }
            return true
        } catch {
            AXDataStore.sharedInstance()?.reportReadFailure(error as NSError)
            return false
        }
    }
}
