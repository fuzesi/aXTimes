import UIKit

@objc(AXExportSettingsTableViewController)
final class AXExportSettingsTableViewController: UITableViewController, UITextFieldDelegate {
    private enum Row: CaseIterable { case email, language, separator, wage, timeZone }
    private let settings = SettingsManager()
    private let emailID = NSStringFromClass(AXTextFieldTableViewCell.self)
    private let switchID = NSStringFromClass(AXSwitchTableViewCell.self)
    private lazy var dismissTap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))

    override init(style: UITableView.Style = .grouped) {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        SettingsStyle.configure(tableView, navigationItem)
        title = "Export".localized
        for id in [emailID, switchID] {
            tableView.register(UINib(nibName: id, bundle: nil), forCellReuseIdentifier: id)
        }
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        Row.allCases.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = Row.allCases[indexPath.row]
        switch row {
        case .email:
            let cell = tableView.dequeueReusableCell(withIdentifier: emailID, for: indexPath)
            guard let input = cell as? AXTextFieldTableViewCell else { return cell }
            SettingsStyle.input(input)
            input.customTextLabel.text = "E-Mail".localized
            input.textField.text = settings.exportEmail
            input.textField.delegate = self
            input.textField.addTarget(self, action: #selector(saveEmail(_:)), for: .editingChanged)
            return input
        case .language, .separator:
            let cell = tableView.dequeueReusableCell(withIdentifier: "Value")
                ?? UITableViewCell(style: .value1, reuseIdentifier: "Value")
            SettingsStyle.standard(cell)
            cell.textLabel?.text = row == .language ? "Language".localized : "Decimal Separator".localized
            cell.detailTextLabel?.text = row == .language
                ? settings.exportLanguageLocaleDisplayValue : settings.exportDecimalSeparatorDisplayValue
            cell.accessoryType = .disclosureIndicator
            return cell
        case .wage, .timeZone:
            let cell = tableView.dequeueReusableCell(withIdentifier: switchID, for: indexPath)
            guard let option = cell as? AXSwitchTableViewCell else { return cell }
            SettingsStyle.toggle(option)
            option.customTextLabel.text = row == .wage ? "With wage".localized : "Incl. timezone".localized
            option.switchControl.isOn = row == .wage ? settings.isExportWage : settings.isExportTimeZone
            // A reused switch must update only its current setting.
            option.switchControl.removeTarget(self, action: nil, for: .valueChanged)
            let action = row == .wage ? #selector(saveWage(_:)) : #selector(saveTimeZone(_:))
            option.switchControl.addTarget(self, action: action, for: .valueChanged)
            return option
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let page: UIViewController
        switch Row.allCases[indexPath.row] {
        case .language: page = LanguageTableViewController(style: .grouped)
        case .separator: page = AXDecimalSeparatorTableViewController(style: .grouped)
        default: return
        }
        navigationController?.pushViewController(page, animated: true)
    }

    @objc private func saveWage(_ sender: UISwitch) { settings.isExportWage = sender.isOn }
    @objc private func saveTimeZone(_ sender: UISwitch) { settings.isExportTimeZone = sender.isOn }
    @objc private func saveEmail(_ field: UITextField) { settings.exportEmail = field.text ?? "" }
    @objc private func dismissKeyboard() { view.endEditing(false) }

    func textFieldShouldBeginEditing(_ textField: UITextField) -> Bool {
        if dismissTap.view == nil { view.addGestureRecognizer(dismissTap) }
        return true
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        saveEmail(textField)
        view.removeGestureRecognizer(dismissTap)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}
