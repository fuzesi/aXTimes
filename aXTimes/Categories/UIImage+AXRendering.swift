import UIKit

extension UIImage {
    private static func singleScaleRenderer(size: CGSize) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    // The Messages activity expects the original fixed 20 px navigation background.
    @objc(imageWithSolidColor:withWidth:andHeight:)
    static func solidColor(_ color: UIColor, width _: CGFloat, height _: CGFloat) -> UIImage {
        let size = CGSize(width: 20, height: 20)
        return singleScaleRenderer(size: size).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    @objc(imageWithBurnTint:)
    func withBurnTint(_ color: UIColor) -> UIImage {
        guard size.width > 0, size.height > 0 else { return self }
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.preferredRange = .standard
        let rect = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            if let cgImage {
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
                context.draw(cgImage, in: rect)
            } else {
                draw(in: rect)
            }
            context.setBlendMode(.sourceIn)
            color.setFill()
            context.fill(rect)
        }
    }

    @objc(imageScaledToSize:)
    func scaledForAXTimes(to target: CGSize) -> UIImage {
        guard target.width.isFinite, target.height.isFinite,
              target.width > 0, target.height > 0 else { return self }
        return Self.singleScaleRenderer(size: target).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
