import UIKit

@MainActor
@objc protocol AXNumbersTextFieldTableViewCellProtocol: AnyObject {
    func donePressed()
}

@objc(AXNumbersTextFieldTableViewCell)
final class AXNumbersTextFieldTableViewCell: AXInputCell {
    weak var delegate: AXNumbersTextFieldTableViewCellProtocol?

    override func configureCell() {
        super.configureCell()
        textField.keyboardType = .decimalPad
        customTextLabel.textColor = .black
        updateEnabledState()
        let toolbar = UIToolbar(frame: CGRect(x: 0, y: 0, width: bounds.width, height: 44))
        toolbar.barStyle = .black
        toolbar.isTranslucent = true
        toolbar.tintColor = .white
        toolbar.items = [
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(donePressed))
        ]
        textField.inputAccessoryView = toolbar
    }

    @objc private func donePressed() { delegate?.donePressed() }

    override var isUserInteractionEnabled: Bool {
        didSet { updateEnabledState() }
    }

    private func updateEnabledState() {
        textField?.textColor = isUserInteractionEnabled ? .black : .lightGray
        customTextLabel?.isEnabled = isUserInteractionEnabled
    }
}
