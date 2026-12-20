import UIKit

@objc(AXSwitchTableViewCell)
final class AXSwitchTableViewCell: AXTableCell {
    @IBOutlet weak var customTextLabel: UILabel!
    @IBOutlet weak var switchControl: UISwitch!

    override func configureCell() {
        super.configureCell()
        switchControl.onTintColor = .green
        selectionStyle = .none
        configureLabels([customTextLabel])
    }
}
