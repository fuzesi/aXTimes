import UIKit

@objc(AXTextViewTableViewCell)
final class AXTextViewTableViewCell: UITableViewCell {
    @IBOutlet weak var textView: UITextView!

    override func awakeFromNib() {
        super.awakeFromNib()
        MainActor.assumeIsolated {
            selectionStyle = .none
            textView.font = .systemFont(ofSize: UIFont.systemFontSize)
        }
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        super.setSelected(selected, animated: animated)
        if selected { textView?.becomeFirstResponder() }
    }
}
