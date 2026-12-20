import UIKit

@objc(AXPauseTableViewCell)
final class AXPauseTableViewCell: AXTableCell {
    @IBOutlet var customTextLabel: UILabel!
    @IBOutlet var timeRangeLabel: UILabel!
    @IBOutlet var totalTimeLabel: UILabel!

    override func configureCell() {
        super.configureCell()
        customTextLabel.textColor = .black
        timeRangeLabel.textColor = .black
        totalTimeLabel.textColor = .black
        timeRangeLabel.textAlignment = .right
        accessoryType = .disclosureIndicator
        configureLabels([customTextLabel, timeRangeLabel, totalTimeLabel])
    }
}
