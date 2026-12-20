import UIKit

@objc(AXDatePickerTableViewCell)
final class AXDatePickerTableViewCell: UITableViewCell {
    @IBOutlet var datePicker: UIDatePicker!

    override func awakeFromNib() {
        super.awakeFromNib()
        MainActor.assumeIsolated {
            datePicker.locale = .current
            selectionStyle = .none
        }
    }
}
