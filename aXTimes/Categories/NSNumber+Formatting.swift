//
//  NSNumber+Formatting.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 08/11/2016.
//  Copyright © 2016 aXimilate. All rights reserved.
//

import Foundation

extension NSNumber {
    @objc func numberAsSecondsToCountdownString() -> String {
        // Preserve the live timer's two-decimal rounding before extracting whole units.
        func wholeUnits(_ value: Double) -> Int32 {
            (String(format: "%.2f", value) as NSString).intValue
        }
        let total = doubleValue
        let wholeMinutes = wholeUnits(total / 60)
        let hours = wholeUnits(Double(wholeMinutes) / 60)
        let minutes = Int64(wholeMinutes) - Int64(hours) * 60
        let seconds = wholeUnits(total - Double(hours) * 3600 - Double(minutes) * 60)
        return String(format: "%02d:%02lld:%02d", hours, minutes, seconds)
    }

    @objc func numberToTimeString() -> String {
        let value = decimalNumber
        func rounding(_ mode: NSDecimalNumber.RoundingMode) -> NSDecimalNumberHandler {
            NSDecimalNumberHandler(roundingMode: mode, scale: 0, raiseOnExactness: false,
                                   raiseOnOverflow: false, raiseOnUnderflow: false, raiseOnDivideByZero: false)
        }
        // Truncate hours toward zero, then round the absolute remainder independently.
        let hours = value.dividing(by: .one, withBehavior: rounding(value.compare(NSDecimalNumber.zero) == .orderedAscending ? .up : .down))
        let remainder = value.subtracting(hours)
        let magnitude = remainder.compare(NSDecimalNumber.zero) == .orderedAscending ? NSDecimalNumber.zero.subtracting(remainder) : remainder
        let minutes = magnitude.multiplying(by: .sixty, withBehavior: rounding(.plain))
        return "\(hours.stringValue)h \(minutes.stringValue)m"
    }


    @objc var displayTime: String {
        if SettingsManager().timeFormatting == .default {
            return stringValueNumberFormatted().append(withWhiteSpace: LocalizationConstants.hourShort)
        } else {
            return numberToTimeString()
        }
    }
}
