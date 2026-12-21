import UIKit

@MainActor @objc protocol AXDefaultCommentViewControllerDelegate: NSObjectProtocol {
    func setStringFromTextView(_ text: String?)
}

@objc(AXDefaultCommentViewController)
final class AXDefaultCommentViewController: UIViewController {
    @objc weak var delegate: AXDefaultCommentViewControllerDelegate?
    @objc var initialString: String?
    @objc var controllerTitle: String?

    private let textView = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = controllerTitle
        SettingsStyle.navigation(navigationItem)
        textView.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: ReportStyle.light(17))
        textView.adjustsFontForContentSizeCategory = true
        textView.textColor = DetailPalette.ink
        textView.text = initialString
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.topAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        let clearButton = UIBarButtonItem(image: UIImage(named: "eraser")?.withTintColor(DetailPalette.teal, renderingMode: .alwaysOriginal), style: .plain,
                                          target: self, action: #selector(clear))
        clearButton.tintColor = ColorPalette.signature
        navigationItem.rightBarButtonItem = clearButton
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
                                               name: UIResponder.keyboardDidShowNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
                                               name: UIResponder.keyboardWillHideNotification, object: nil)
        textView.becomeFirstResponder()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        textView.resignFirstResponder()
        delegate?.setStringFromTextView(textView.text)
    }

    @objc private func clear() {
        textView.text = ""
        delegate?.setStringFromTextView("")
    }

    @objc private func keyboardChanged(_ notification: Notification) {
        if notification.name == UIResponder.keyboardWillHideNotification {
            textView.contentInset = .zero
        } else if let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
            textView.contentInset.bottom = frame.height
        }
    }
}
