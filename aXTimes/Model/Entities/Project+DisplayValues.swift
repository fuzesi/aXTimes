//
//  Project+DisplayValues.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 03/11/2016.
//  Copyright © 2016 aXimilate. All rights reserved.
//

import UIKit
import Foundation

extension Project {
    @objc var timeRangeDisplayValue: String {
        guard let start = fromDate as Date? else { return "" }
        let formatter = DateFormatter.dayMonthYear(isStatic: false)
        // Older project records can have dates without a time zone.
        formatter.timeZone = fromDateTimeZone.flatMap(TimeZone.init(identifier:)) ?? .current
        let range = formatter.string(from: start) + " - "
        guard let end = toDate as Date? else { return range }
        formatter.timeZone = toDateTimeZone.flatMap(TimeZone.init(identifier:)) ?? .current
        return range + formatter.string(from: end)
    }

    @objc var color: UIColor {
        guard let parent = parent else {
            return UIColor.paletteColor(hex: colourAsHex ?? "#000000")
        }
        return UIColor.paletteColor(hex: parent.colourAsHex ?? "#000000")

    }

    @objc func displayName(withGlobalProjectName globalProjectName: String,
                     andNoProjectName noProjectName: String) -> String {
        if name == globalProjectName &&
            basicProject?.boolValue ?? false {
            return noProjectName
        } else if let actualParent = parent {
            return "\(actualParent.name ?? "")/\(name ?? "")"
        }
        return name ?? ""
    }

    @objc func displayNameForTreeView(withGlobalProjectName globalProjectName: String,
                                andNoProjectName noProjectName: String) -> String {
        if name == globalProjectName &&
            basicProject?.boolValue ?? false {
            return noProjectName
        } else if parent != nil {
            return "\(name ?? "")"
        }
        return name ?? ""
    }

    @objc var netTimeHoursDisplayValue: String {
        return netTimeHours.displayTime
    }

    @objc func netTimeDaysDisplayValue(withHoursPerDay hoursPerDay: NSNumber,
                                 withDaysString days: String) -> String {
        return netTimeDays(withHoursPerDay: hoursPerDay)?.stringValueNumberFormatted().append(withWhiteSpace: days) ?? "-"
    }

    @objc func budgetDaysDescription(defaultLabelName: String,
                               subProjectsLabelName: String) -> String {
        if useSubProjectsBudget?.boolValue ?? false {
            return "\(defaultLabelName) (\(subProjectsLabelName))"
        } else {
            return defaultLabelName
        }
    }

    @objc func budgetDaysDisplayValue(withHoursString hours: String) -> String {
        return actualBudget.stringValueNumberFormatted().append(withWhiteSpace: hours)
    }

    @objc func remainingBudgetHoursTotalDisplayValue(withHoursPerDay hoursPerDay: NSNumber) -> String {
        return remainingBudgetHoursTotal(withHoursPerDay: hoursPerDay)?.displayTime ?? "-"
    }

    @objc func remainingBudgetDaysTotalDisplayValue(withHoursPerDay hoursPerDay: NSNumber,
                                              withDaysString days: String) -> String {
        return remainingBudgetDaysTotal(withHoursPerDay: hoursPerDay)?.stringValueNumberFormatted().append(withWhiteSpace: days) ?? "-"
    }

    @objc func incomeDisplayValue(withCurrencyIso currencyIso: String) -> String {
        return income.stringValueNumberFormatted().append(withWhiteSpace: currencyIso)
    }
}
