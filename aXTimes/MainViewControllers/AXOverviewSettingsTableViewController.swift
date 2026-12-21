import UIKit

@MainActor
enum SettingsStyle {
    static func configure(_ table: UITableView, _ item: UINavigationItem) {
        ReportStyle.configure(table)
        navigation(item)
    }

    static func navigation(_ item: UINavigationItem) {
        DetailPalette.style(item)
        item.backButtonDisplayMode = .minimal
        let arrow = UIImage(systemName: "chevron.backward")
        let visible = arrow?.withTintColor(DetailPalette.teal, renderingMode: .alwaysOriginal)
        for bar in [item.standardAppearance, item.compactAppearance, item.scrollEdgeAppearance, item.compactScrollEdgeAppearance] {
            bar?.setBackIndicatorImage(visible, transitionMaskImage: arrow)
        }
    }

    static func label(_ label: UILabel?, value: Bool = false) {
        guard let label else { return }
        ReportStyle.style([label], size: 17, color: value ? DetailPalette.teal : DetailPalette.ink)
    }

    static func standard(_ cell: UITableViewCell) {
        label(cell.textLabel)
        label(cell.detailTextLabel, value: true)
        cell.tintColor = DetailPalette.teal
    }

    static func input(_ cell: AXInputCell) {
        label(cell.customTextLabel)
        cell.textField.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: ReportStyle.light(17))
        cell.textField.textColor = DetailPalette.teal
    }

    static func toggle(_ cell: AXSwitchTableViewCell) {
        label(cell.customTextLabel)
        cell.switchControl.onTintColor = DetailPalette.teal
    }

    static func addButton(_ label: String, target: Any, action: Selector) -> UIBarButtonItem {
        let image = UIImage(systemName: "plus")?.withTintColor(DetailPalette.teal, renderingMode: .alwaysOriginal)
        let button = UIBarButtonItem(image: image, style: .plain, target: target, action: action)
        button.accessibilityLabel = label
        return button
    }
}

@objc(AXOverviewSettingsTableViewController)
final class AXOverviewSettingsTableViewController: UITableViewController {
    private enum Item: String {
        case general = "General", reports = "Report_settings_section_title", export = "Export"
        case clients = "Clients", projects = "Projects", data = "Data management"
        case premium = "premiumFeatures", support = "Contact support", share = "TellAFriendCell", review = "Rate %@"

        var icon: (name: String, color: UIColor) {
            switch self {
            case .general: ("gearshape", DetailPalette.teal)
            case .reports: ("chart.bar", .systemIndigo)
            case .export: ("square.and.arrow.up", .systemBlue)
            case .clients: ("person.2", .systemPurple)
            case .projects: ("folder", .systemOrange)
            case .data: ("externaldrive", DetailPalette.teal)
            case .premium: ("star", .systemOrange)
            case .support: ("envelope", .systemBlue)
            case .share: ("person.badge.plus", DetailPalette.teal)
            case .review: ("heart", .systemPink)
            }
        }

        var opensPage: Bool {
            switch self {
            case .support, .share, .review: false
            default: true
            }
        }
    }

    private let sections: [[Item]] = [
        [.general, .reports, .export], [.clients, .projects], [.data], [.premium], [.support, .share, .review]
    ]
    private static let appID = "1341474620"
    private var appName: String {
        Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "aXTimes Pro"
    }

    override init(style: UITableView.Style = .grouped) {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        SettingsStyle.configure(tableView, navigationItem)
        title = "Settings".localized
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        tableView.sectionFooterHeight = UITableView.automaticDimension
        tableView.estimatedSectionFooterHeight = 40
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let key = SettingConstants.showWelcomePopup
        guard UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(false, forKey: key)
        let message = "Welcome to aXTimes Pro! Please take a minute to configure aXTimes Pro to your liking."
        let alert = UIAlertController(title: "Welcome".localized, message: message.localized, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK".localized, style: .default))
        present(alert, animated: true)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Cell")
            ?? UITableViewCell(style: .default, reuseIdentifier: "Cell")
        let item = sections[indexPath.section][indexPath.row]
        let label = item.rawValue.localized
        cell.textLabel?.text = item == .review ? String(format: label, appName) : label
        SettingsStyle.standard(cell)
        cell.textLabel?.numberOfLines = 0
        let icon = item.icon
        let configuration = UIImage.SymbolConfiguration(pointSize: 20, weight: .light)
        cell.imageView?.image = UIImage(systemName: icon.name, withConfiguration: configuration)
        cell.imageView?.tintColor = icon.color
        cell.accessoryType = item.opensPage ? .disclosureIndicator : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let page: UIViewController
        switch sections[indexPath.section][indexPath.row] {
        case .general: page = AXGeneralSettingsTableViewController()
        case .reports: page = ReportSettingsTableViewController(style: .grouped)
        case .export: page = AXExportSettingsTableViewController()
        case .clients: page = AXClientSettingsTableViewController()
        case .projects: page = AXProjectSettingsTableViewController()
        case .data: page = DataManagementTableViewController(style: .insetGrouped)
        case .premium: page = ProductsViewController()
        case .support:
            if let url = URL(string: "http://support.axtimes.com/") { UIApplication.shared.open(url) }
            return
        case .share:
            let link = "itms-apps://itunes.apple.com/app/id\(Self.appID)"
            let text = String(format: "TellAFriendText%@%@".localized, appName, link)
            let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = tableView
            sheet.popoverPresentationController?.sourceRect = tableView.rectForRow(at: indexPath)
            present(sheet, animated: true)
            return
        case .review:
            if let url = Self.appReviewURL() { UIApplication.shared.open(url) }
            return
        }
        navigationController?.pushViewController(page, animated: true)
    }

    @objc static func appReviewURL() -> URL? {
        URL(string: "https://apps.apple.com/app/id\(appID)?action=write-review")
    }

    override func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        guard section == sections.count - 1 else { return nil }
        let container = UIView()
        let label = UILabel()
        container.addSubview(label)
        ReportStyle.style([label], size: 12, color: DetailPalette.secondary, style: .caption1)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        label.text = "\(version)_\(build)\nCopyright © 2018 aXimilate. All rights reserved."
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])
        return container
    }
}
