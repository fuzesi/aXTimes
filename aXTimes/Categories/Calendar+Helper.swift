//
//  Calendar+Helper.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 08/11/2016.
//  Copyright © 2016 aXimilate. All rights reserved.
//

import Foundation

extension Calendar {
    private static let staticCalendar = makeWorkCalendar()

    private static func makeWorkCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        calendar.minimumDaysInFirstWeek = 4
        calendar.firstWeekday = 2
        return calendar
    }

    static func defaultCalendar(isStatic: Bool) -> Calendar {
        isStatic ? staticCalendar : makeWorkCalendar()
    }

    // Some reports count local noons, even when a day is shorter or longer than 24 hours.
    func daysBetweenNoons(from start: Date, to end: Date) -> Int {
        func noon(_ date: Date) -> Date {
            var parts = dateComponents([.era, .year, .month, .day], from: date)
            parts.hour = 12
            return self.date(from: parts) ?? date
        }
        return dateComponents([.day], from: noon(start), to: noon(end)).day ?? 0
    }

    func daysBetweenStarts(from start: Date, to end: Date) -> Int {
        dateComponents([.day], from: startOfDay(for: start), to: startOfDay(for: end)).day ?? 0
    }
}

extension NSCalendar {
    @objc(defaultCalendar_Static:)
    class func workCalendar(_ cached: Bool) -> NSCalendar {
        Calendar.defaultCalendar(isStatic: cached) as NSCalendar
    }

    @objc(daysFromDate:toDate:)
    func daysBetweenNoons(from start: Date, to end: Date) -> Int {
        (self as Calendar).daysBetweenNoons(from: start, to: end)
    }
}

extension AXUtility {
    @objc(standardizeWeekDayFromDateComponents:)
    class func mondayBasedWeekday(_ weekday: UInt) -> UInt {
        (weekday % 7 + 5) % 7
    }
}
