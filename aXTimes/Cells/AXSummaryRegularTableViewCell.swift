import UIKit

@objc(AXSummaryRegularTableViewCell)
final class AXSummaryRegularTableViewCell: ReportMetricCell {
    @IBOutlet var customDetailTextLabel: UILabel!

    override func configureCell() {
        super.configureCell()
        customImageView.image = nil
        customDetailTextLabel.textAlignment = .right
        customDetailTextLabel.adjustsFontSizeToFitWidth = true
        customDetailTextLabel.minimumScaleFactor = 0.75
        ReportStyle.style([customDetailTextLabel], size: 18, color: DetailPalette.teal)
    }
}
