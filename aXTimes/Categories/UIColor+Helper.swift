//
//  UIColor+Helper.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 25.01.18.
//  Copyright © 2018 aXimilate. All rights reserved.
//

import UIKit

extension UIColor {
    // The Objective-C palette accepts RGB shorthand and stores alpha last.
    @objc(colorFromHex:)
    static func paletteColor(hex: String) -> UIColor {
        var digits = hex.replacingOccurrences(of: "#", with: "")
        if digits.utf16.count == 3 {
            digits = digits.map { String(repeating: $0, count: 2) }.joined()
        }
        if digits.utf16.count == 6 { digits += "ff" }
        guard let scanned = Scanner(string: digits).scanUInt64(representation: .hexadecimal) else {
            return .black
        }
        let value = UInt32(clamping: scanned)
        func component(_ shift: Int) -> CGFloat {
            CGFloat(Float((value >> shift) & 0xff) / 255)
        }
        return UIColor(red: component(24), green: component(16), blue: component(8), alpha: component(0))
    }

    @objc var hex: String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let value = UInt32((red * 255).rounded()) << 16 |
                    UInt32((green * 255).rounded()) << 8 |
                    UInt32((blue * 255).rounded())
        return String(format: "#%06x", value)
    }
}

extension String {
    var color: UIColor {
        let text = trimmingCharacters(in: .whitespacesAndNewlines)
        let scanner = Scanner(string: text)
        if text.hasPrefix("#") { scanner.currentIndex = text.index(after: text.startIndex) }
        guard let scanned = scanner.scanUInt64(representation: .hexadecimal) else { return .black }
        let value = min(scanned, UInt64(UInt32.max))
        let hasAlpha = text.count > 7
        let red = (value >> (hasAlpha ? 24 : 16)) & 0xff
        let green = (value >> (hasAlpha ? 16 : 8)) & 0xff
        let blue = (value >> (hasAlpha ? 8 : 0)) & 0xff
        let alpha = hasAlpha ? value & 0xff : 255
        return UIColor(red: CGFloat(red) / 255, green: CGFloat(green) / 255,
                       blue: CGFloat(blue) / 255, alpha: CGFloat(alpha) / 255)
    }
}
