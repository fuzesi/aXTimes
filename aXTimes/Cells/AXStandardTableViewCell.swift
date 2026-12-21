import UIKit

// NSObject's nib callback is nonisolated. UIKit connects outlets and
// configures cells synchronously on the main thread before returning them.
class AXNibTableCell: UITableViewCell {
    final override func awakeFromNib() {
        super.awakeFromNib()
        MainActor.assumeIsolated { configureCell() }
    }

    func configureCell() {}
}

class AXTableCell: AXNibTableCell {
    override func configureCell() {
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
