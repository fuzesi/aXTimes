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
        view.backgroundColor = DetailPalette.canvas
        textView.backgroundColor = .white
        textView.tintColor = DetailPalette.teal
        textView.layer.cornerRadius = 18
        textView.layer.cornerCurve = .continuous
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 16, right: 12)
        textView.text = initialString
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            textView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            textView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            textView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -12)
        ])

        let clearButton = UIBarButtonItem(image: UIImage(systemName: "eraser")?.withTintColor(DetailPalette.teal, renderingMode: .alwaysOriginal), style: .plain,
                                          target: self, action: #selector(clear))
        clearButton.tintColor = DetailPalette.teal
        clearButton.accessibilityLabel = "Clear".localized
        navigationItem.rightBarButtonItem = clearButton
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
}
