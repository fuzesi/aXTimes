import UIKit

@objc(AXRoundButton)
final class AXRoundButton: UIButton {
    private let muted = UIColor(white: 0, alpha: 0.1)
    var signalColor: UIColor { didSet { updateBorder() } }

    init(frame: CGRect, color: UIColor, backgroundColor: UIColor) {
        signalColor = color
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerRadius = frame.width / 2
        layer.borderWidth = 1
        self.backgroundColor = backgroundColor
        updateBorder()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(frame:color:backgroundColor:)") }

    override var frame: CGRect {
        didSet { layer.cornerRadius = frame.width / 2 }
    }
    override var isHighlighted: Bool { didSet { updateBorder() } }
    override var isEnabled: Bool { didSet { updateBorder() } }

    private func updateBorder() {
        layer.borderColor = (isEnabled && !isHighlighted ? signalColor : muted).cgColor
    }

    override func setImage(_ image: UIImage?, for state: UIControl.State) {
        guard state == .normal else {
            super.setImage(image, for: state)
            return
        }
        super.setImage(image?.withBurnTint(signalColor), for: .normal)
        let faded = image?.withBurnTint(muted)
        super.setImage(faded, for: .highlighted)
        super.setImage(faded, for: .disabled)
    }
}
