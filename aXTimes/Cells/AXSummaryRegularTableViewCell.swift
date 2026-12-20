import UIKit

@objc(AXSummaryRegularTableViewCell)
final class AXSummaryRegularTableViewCell: ReportMetricCell {
    @IBOutlet var customDetailTextLabel: UILabel!

    override func configureCell() {
        super.configureCell()
        customImageView.image = nil
        customDetailTextLabel.textColor = .black
        configureLabels([customDetailTextLabel])
    }
}
