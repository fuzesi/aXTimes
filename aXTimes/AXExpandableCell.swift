import UIKit

@MainActor
protocol AXExpandableCell: AnyObject {
    func isExpandable() -> Bool
    func isExpanded() -> Bool
    func setExpanded(_ expanded: Bool)
    func getExpandButton() -> UIButton!
    func setSecondaryColor(_ color: UIColor!)
    func addIndicatorView()
    func removeIndicatorView()
}

class ReportMetricCell: AXTableCell, AXExpandableCell {
    @IBOutlet var customTextLabel: UILabel!
    @IBOutlet var customImageView: UIImageView!

    private let indicator = AXExpansionIndicatorView(frame: .zero)
    private var expandable = false
    private var expanded = false

    override func configureCell() {
        super.configureCell()
        customTextLabel.textColor = .black
        configureLabels([customTextLabel])
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        setExpanded(false)
    }

    func setExpandable(_ enabled: Bool) {
        expandable = enabled
        let image = UIImage(named: "expandableImage.png")
        let frame = CGRect(origin: .zero, size: image?.size ?? .zero)
        if enabled {
            let button = UIButton(type: .custom)
            button.frame = frame
            button.setBackgroundImage(image, for: .normal)
            accessoryView = button
        } else {
            // Reserve the same trailing space for leaf rows.
            accessoryView = UIView(frame: frame)
            setExpanded(false)
        }
    }

    func isExpandable() -> Bool { expandable }
    func isExpanded() -> Bool { expanded }
    func getExpandButton() -> UIButton! { accessoryView as? UIButton }
    func setSecondaryColor(_ color: UIColor!) { indicator.indicatorColor = color }

    func setExpanded(_ expanded: Bool) {
        self.expanded = expanded
        if !expanded { removeIndicatorView() }
    }

    func addIndicatorView() {
        guard let accessoryView else { return }
        let width = accessoryView.bounds.width * 3
        indicator.place(in: self, x: accessoryView.center.x - width / 2,
                        y: accessoryView.center.y * 1.4, width: width)
    }

    func removeIndicatorView() { indicator.removeFromSuperview() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let offset = CGFloat(indentationLevel) * indentationWidth
        if offset > 0 {
            var frame = contentView.frame
            let right = frame.maxX
            frame.origin.x = offset
            frame.size.width = max(0, right - offset)
            contentView.frame = frame
        }
        if expanded { addIndicatorView() }
    }
}
