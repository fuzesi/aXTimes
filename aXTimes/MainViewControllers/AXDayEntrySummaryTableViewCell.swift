import UIKit

@objc(AXDayEntrySummaryTableViewCell)
final class AXDayEntrySummaryTableViewCell: AXTableCell {
    @IBOutlet var grossTimeLabel: UILabel!
    @IBOutlet var netTimeLabel: UILabel!
    @IBOutlet var salaryLabel: UILabel!
    @IBOutlet var titleGrossTimeLabel: UILabel!
    @IBOutlet var titleNetTimeLabel: UILabel!
    @IBOutlet var titleSalaryLabel: UILabel!

    override func configureCell() {
        super.configureCell()
        selectionStyle = .none
        titleGrossTimeLabel.text = "Live_entry_value".localized
        titleNetTimeLabel.text = "Report_entry_value".localized
        titleSalaryLabel.text = "Salary".localized
        configureLabels([titleGrossTimeLabel, titleNetTimeLabel, titleSalaryLabel], style: .subheadline)
        configureLabels([grossTimeLabel, netTimeLabel, salaryLabel])
    }
}
