import UIKit

class AXInputCell: AXTableCell {
    @IBOutlet weak var customTextLabel: UILabel!
    @IBOutlet weak var textField: UITextField!

    override func configureCell() {
        super.configureCell()
        selectionStyle = .none
        textField.clearButtonMode = .whileEditing
        textField.borderStyle = .none
        textField.textAlignment = .right
        configureLabels([customTextLabel])
        textField.font = .preferredFont(forTextStyle: .body)
        textField.adjustsFontForContentSizeCategory = true
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        super.setSelected(selected, animated: animated)
        if selected { textField?.becomeFirstResponder() }
    }
}

@objc(AXTextFieldTableViewCell)
final class AXTextFieldTableViewCell: AXInputCell {
    override func configureCell() {
        super.configureCell()
        textField.keyboardType = .emailAddress
        textField.autocorrectionType = .no
        textField.returnKeyType = .default
    }
}
