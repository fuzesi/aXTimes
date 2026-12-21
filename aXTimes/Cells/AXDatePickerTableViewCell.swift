import UIKit

@objc(AXDatePickerTableViewCell)
final class AXDatePickerTableViewCell: AXNibTableCell {
    @IBOutlet var datePicker: UIDatePicker!

    override func configureCell() {
        datePicker.locale = .current
        selectionStyle = .none
    }
}
