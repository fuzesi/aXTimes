import UIKit

@objc(AXHourlyWageViewController)
final class AXHourlyWageViewController: UITableViewController, UITextFieldDelegate,
                                       @preconcurrency AXNumbersTextFieldTableViewCellProtocol {
    @objc var currentDayEntry: DayEntry?
    private let cellID = NSStringFromClass(AXNumbersTextFieldTableViewCell.self)
    private weak var activeField: UITextField?
    private lazy var dismissTap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))

    override init(style: UITableView.Style = .grouped) {
        super.init(style: .grouped)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Hourly wage".localized
        tableView.register(UINib(nibName: cellID, bundle: nil), forCellReuseIdentifier: cellID)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 1 }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: cellID, for: indexPath)
        guard let numberCell = cell as? AXNumbersTextFieldTableViewCell else { return cell }
        numberCell.delegate = self
        numberCell.customTextLabel.text = title
        guard let field = numberCell.textField else { return cell }
        field.delegate = self
        field.text = currentDayEntry?.hourlyWageAsDecimalString
        field.addTarget(self, action: #selector(saveInput(_:)), for: .editingChanged)
        field.becomeFirstResponder()
        return cell
    }

    @objc private func saveInput(_ field: UITextField) {
        let formatter = NumberFormatter.reportFormatter(cached: true)
        let text = field.text ?? ""
        let input = (text as NSString).trim().isEmpty ? "0" : text
        // Round using the same localized two-decimal display as the original editor.
        guard let parsed = formatter.number(from: input),
              let formatted = formatter.string(from: parsed),
              let rounded = formatter.number(from: formatted) else { return }
        currentDayEntry?.hourlyWage = rounded.decimalNumber
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        activeField = textField
        if dismissTap.view == nil { view.addGestureRecognizer(dismissTap) }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        saveInput(textField)
        activeField = nil
        view.removeGestureRecognizer(dismissTap)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    @objc private func dismissKeyboard() {
        activeField?.resignFirstResponder()
    }

    func donePressed() {
        dismissKeyboard()
    }
}
