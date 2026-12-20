import UIKit

@objc(AXProjectFilterCell)
final class AXProjectFilterCell: AXTableCell, AXExpandableCell {
    @IBOutlet weak var customTextLabel: UILabel!
    @IBOutlet weak var expandButton: UIButton!
    @IBOutlet weak var colorView: UIView!
    @IBOutlet private weak var expandButtonWidthContraint: NSLayoutConstraint!
    private let indicator = AXExpansionIndicatorView(frame: .zero)

    private var expandable = false
    private var expanded = false

    func isExpandable() -> Bool { expandable }
    func isExpanded() -> Bool { expanded }
    func getExpandButton() -> UIButton! { expandButton }

    func setExpandable(_ enabled: Bool) {
        expandable = enabled
        expandButton.setImage(enabled ? UIImage(named: "expandableImage.png") : nil, for: .normal)
        if !enabled { setExpanded(false) }
    }

    func setExpanded(_ expanded: Bool) {
        self.expanded = expanded
        if !expanded { removeIndicatorView() }
    }

    override func configureCell() {
        super.configureCell()
        let height = contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        customTextLabel.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 5).isActive = true
        configureLabels([customTextLabel])
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        let color = colorView?.backgroundColor
        super.setSelected(selected, animated: animated)
        if selected { colorView?.backgroundColor = color }
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        let color = colorView?.backgroundColor
        super.setHighlighted(highlighted, animated: animated)
        if highlighted { colorView?.backgroundColor = color }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        setExpanded(false)
        expandButton.imageView?.transform = .identity
    }

    func setSecondaryColor(_ color: UIColor!) { indicator.indicatorColor = color }
    func hideExpandButton() { expandButtonWidthContraint.constant = 0 }
    func removeIndicatorView() { indicator.removeFromSuperview() }

    func addIndicatorView() {
        indicator.place(in: self, x: expandButton.center.x * 0.4, y: expandButton.center.y * 1.4, width: 24)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if expanded { addIndicatorView() }
    }
}
