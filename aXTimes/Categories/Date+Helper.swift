//
//  Date+Helper.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 13/04/2017.
//  Copyright © 2017 aXimilate. All rights reserved.
//

import Foundation

extension Date {
    static let defaultCalendarComponents: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second, .timeZone, .weekday]

    func truncateSeconds() -> Date {
        let calendar = Calendar.defaultCalendar(isStatic: true)
        let unitFlags: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .timeZone]
        let fromDateComponents = calendar.dateComponents(unitFlags, from: self)
        return calendar.date(from: fromDateComponents) ?? self
    }

    func truncateHours() -> Date {
        let calendar = Calendar.defaultCalendar(isStatic: true)
        let unitFlags: Set<Calendar.Component> = [.year, .month, .day, .timeZone]
        let fromDateComponents = calendar.dateComponents(unitFlags, from: self)
        return calendar.date(from: fromDateComponents) ?? self
    }

    func updateDayMonthYearComponent(withDate date: Date) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        var componentsSelfDate = calendar.dateComponents(Date.defaultCalendarComponents, from: self)
        let componentsDayDate = calendar.dateComponents(Date.defaultCalendarComponents, from: date)
        componentsSelfDate.day = componentsDayDate.day
        componentsSelfDate.month = componentsDayDate.month
        componentsSelfDate.year = componentsDayDate.year
        return calendar.date(from: componentsSelfDate) ?? self
    }

    func displayValue(forSelfTimeZone timeZone: String, andTargetDate date: Date) -> String {
        let dateFormatter: DateFormatter
        if isSameDay(date,
                     receiverTimeZoneName: timeZone,
                     inputTimeZoneName:  TimeZone.current.identifier) {
            dateFormatter = DateFormatter.HHmm(isStatic: false)
        } else if isSameMonth(date,
                              receiverTimeZoneName: timeZone,
                              inputTimeZoneName: TimeZone.current.identifier) {
            dateFormatter = DateFormatter.HHmmdMMM(isStatic: false)
        } else {
            dateFormatter = DateFormatter.HHmmdMMMyy(isStatic: false)
        }
        dateFormatter.timeZone = TimeZone(identifier: timeZone)
        return dateFormatter.string(from: self)
    }
}

extension NSDate {
    private static func formatter(_ pattern: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = pattern
        return formatter
    }

    private static let dayFormatter = formatter("dd")
    private static let monthFormatter = formatter("MM")
    private static let yearFormatter = formatter("yyyy")
    private static let keyFormatter = formatter("yyyyMMdd")

    @objc(formatAs_dd) func formattedDay() -> String { Self.dayFormatter.string(from: self as Date) }
    @objc(formatAs_MM) func formattedMonth() -> String { Self.monthFormatter.string(from: self as Date) }
    @objc(formatAs_yyyy) func formattedYear() -> String { Self.yearFormatter.string(from: self as Date) }
    @objc func dayKey() -> String { Self.keyFormatter.string(from: self as Date) }

    @objc(formatAs_weekOfYear_yearForWeekOfYear)
    func formattedWeek() -> String {
        let calendar = Calendar.defaultCalendar(isStatic: true)
        let date = self as Date
        return "\(calendar.component(.weekOfYear, from: date))/\(calendar.component(.yearForWeekOfYear, from: date))"
    }

    @objc func truncateSeconds() -> Date { (self as Date).truncateSeconds() }
    @objc func truncateHours() -> Date { (self as Date).truncateHours() }

    @objc(updateDayMonthYearComponentWithDate:)
    func replacingDate(_ date: Date) -> Date {
        (self as Date).updateDayMonthYearComponent(withDate: date)
    }
}
