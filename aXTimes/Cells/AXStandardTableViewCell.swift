import UIKit

class AXTableCell: UITableViewCell {
    final override func awakeFromNib() {
        super.awakeFromNib()
        MainActor.assumeIsolated { configureCell() }
    }

    func configureCell() {
        preservesSuperviewLayoutMargins = true
        contentView.preservesSuperviewLayoutMargins = true
    }

    func configureLabels(_ labels: [UILabel], style: UIFont.TextStyle = .body) {
        for label in labels {
            label.font = .preferredFont(forTextStyle: style)
            label.adjustsFontForContentSizeCategory = true
        }
    }
}

@objc(AXStandardTableViewCell)
final class AXStandardTableViewCell: AXTableCell {
    @IBOutlet var customTextLabel: UILabel!
    @IBOutlet var customDetailTextLabel: UILabel!

    override func configureCell() {
        super.configureCell()
        customTextLabel.textColor = .black
        customDetailTextLabel.textColor = .black
        customTextLabel.numberOfLines = 0
        customDetailTextLabel.numberOfLines = 5
        selectionStyle = .none
        configureLabels([customTextLabel, customDetailTextLabel])
    }
}
