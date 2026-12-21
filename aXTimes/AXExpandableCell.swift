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

@MainActor
enum ReportStyle {
    static let nested = UIColor(red: 0.91, green: 0.96, blue: 0.96, alpha: 1)

    static func light(_ size: CGFloat) -> UIFont {
        UIFont(name: "HelveticaNeue-Light", size: size) ?? .systemFont(ofSize: size, weight: .light)
    }

    static func configure(_ table: UITableView) {
        table.tableHeaderView = UIView(frame: CGRect(x: 0, y: 0, width: table.bounds.width, height: 14))
        table.backgroundColor = DetailPalette.canvas
        table.separatorStyle = .singleLine
        table.separatorColor = DetailPalette.secondary.withAlphaComponent(0.16)
    }

    static func style(_ labels: [UILabel], size: CGFloat, color: UIColor, style: UIFont.TextStyle = .body) {
        let font = UIFontMetrics(forTextStyle: style).scaledFont(for: light(size))
        for label in labels {
            label.font = font
            label.textColor = color
            label.adjustsFontForContentSizeCategory = true
        }
    }
}

class ReportMetricCell: AXTableCell, AXExpandableCell {
    @IBOutlet var customTextLabel: UILabel!
    @IBOutlet var customImageView: UIImageView!

    private let indicator = AXExpansionIndicatorView(frame: .zero)
    private var expandable = false
    private var expanded = false

    override func configureCell() {
        super.configureCell()
        ReportStyle.style([customTextLabel], size: 17, color: DetailPalette.ink)
        customTextLabel.numberOfLines = 0
        customTextLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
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
