import UIKit

@objc(AXSummaryAllTableViewCell)
final class AXSummaryAllTableViewCell: ReportMetricCell {
    @IBOutlet var timeRangeLabel: UILabel!
    @IBOutlet var totalTimeLabel: UILabel!

    override func configureCell() {
        super.configureCell()
        timeRangeLabel.textColor = .black
        totalTimeLabel.textColor = .black
        configureLabels([timeRangeLabel, totalTimeLabel])
    }

    override var backgroundColor: UIColor? {
        didSet {
            timeRangeLabel?.backgroundColor = backgroundColor
            totalTimeLabel?.backgroundColor = backgroundColor
        }
    }
}
