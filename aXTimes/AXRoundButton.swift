import UIKit

@objc(AXRoundButton)
final class AXRoundButton: UIButton {
    private let caption = UILabel()

    func show(symbol: String, label: String, color: UIColor, filled: Bool = false) {
        signalColor = color
        backgroundColor = filled ? color : .white
        clipsToBounds = false
        accessibilityLabel = label
        caption.text = label
        caption.textColor = color
        caption.font = .systemFont(ofSize: 14, weight: .regular)
        caption.textAlignment = .center
        caption.adjustsFontSizeToFitWidth = true
        caption.minimumScaleFactor = 0.7
        caption.isAccessibilityElement = false
        if caption.superview == nil { addSubview(caption) }
        let config = UIImage.SymbolConfiguration(pointSize: 25, weight: .light)
        let icon = UIImage(systemName: symbol, withConfiguration: config)?
            .withTintColor(filled ? .white : color, renderingMode: .alwaysOriginal)
        super.setImage(icon, for: .normal)
        super.setImage(icon?.withTintColor((filled ? UIColor.white : color).withAlphaComponent(0.5),
                                           renderingMode: .alwaysOriginal), for: .highlighted)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        caption.frame = CGRect(x: bounds.midX - 46, y: bounds.maxY + 6, width: 92, height: 20)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) ||
            (caption.superview != nil && caption.frame.insetBy(dx: 0, dy: -3).contains(point))
    }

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
