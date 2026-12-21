import UIKit

@objc(AXSummaryAllTableViewCell)
final class AXSummaryAllTableViewCell: ReportMetricCell {
    @IBOutlet var timeRangeLabel: UILabel!
    @IBOutlet var totalTimeLabel: UILabel!

    override func configureCell() {
        super.configureCell()
        ReportStyle.style([timeRangeLabel, totalTimeLabel], size: 18, color: DetailPalette.teal)
    }

    override var backgroundColor: UIColor? {
        didSet {
            timeRangeLabel?.backgroundColor = backgroundColor
            totalTimeLabel?.backgroundColor = backgroundColor
        }
    }
}
