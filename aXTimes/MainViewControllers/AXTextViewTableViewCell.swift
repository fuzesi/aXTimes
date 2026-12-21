import UIKit

@objc(AXTextViewTableViewCell)
final class AXTextViewTableViewCell: AXNibTableCell {
    @IBOutlet weak var textView: UITextView!

    override func configureCell() {
        selectionStyle = .none
        textView.font = .systemFont(ofSize: UIFont.systemFontSize)
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        super.setSelected(selected, animated: animated)
        if selected { textView?.becomeFirstResponder() }
    }
}
