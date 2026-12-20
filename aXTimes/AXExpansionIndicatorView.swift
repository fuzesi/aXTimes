import UIKit

@objc(AXExpansionIndicatorView)
final class AXExpansionIndicatorView: UIView {
    var indicatorColor: UIColor? { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    func place(in cell: UITableViewCell, x: CGFloat, y: CGFloat, width: CGFloat) {
        frame = CGRect(x: x, y: y, width: width, height: max(0, cell.bounds.height - y))
        if superview !== cell.contentView { cell.contentView.addSubview(self) }
    }

    override func draw(_ rect: CGRect) {
        guard let indicatorColor else { return }
        let triangle = UIBezierPath()
        triangle.move(to: CGPoint(x: bounds.minX, y: bounds.maxY))
        triangle.addLine(to: CGPoint(x: bounds.midX, y: bounds.minY))
        triangle.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY))
        triangle.close()
        indicatorColor.setFill()
        triangle.fill()
    }
}
