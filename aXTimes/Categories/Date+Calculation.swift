//
//  Date+Calculation.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 08/11/2016.
//  Copyright © 2016 aXimilate. All rights reserved.
//

import Foundation

extension Date {
    func add(days: Int) -> Date? {
        Calendar.defaultCalendar(isStatic: true).date(byAdding: .day, value: days, to: self)
    }
}

extension NSDate {
    private var workCalendar: Calendar { Calendar.defaultCalendar(isStatic: true) }

    @objc(addMinutes:) func addingMinutes(_ count: Int) -> Date? {
        workCalendar.date(byAdding: .minute, value: count, to: self as Date)
    }

    @objc(addDays:) func addingDays(_ count: Int) -> Date? {
        (self as Date).add(days: count)
    }

    @objc(addMonths:) func addingMonths(_ count: Int) -> Date? {
        workCalendar.date(byAdding: .month, value: count, to: self as Date)
    }

    @objc(addYears:) func addingYears(_ count: Int) -> Date? {
        workCalendar.date(byAdding: .year, value: count, to: self as Date)
    }

    @objc func daysBetween(_ other: Date) -> Int {
        workCalendar.daysBetweenStarts(from: self as Date, to: other)
    }

    @objc func weekBeginning() -> Date? {
        workCalendar.dateInterval(of: .weekOfYear, for: self as Date)?.start
    }

    @objc func monthBeginning() -> Date? {
        workCalendar.dateInterval(of: .month, for: self as Date)?.start
    }

    @objc func daysInMonth() -> UInt {
        UInt(workCalendar.range(of: .day, in: .month, for: self as Date)?.count ?? 0)
    }

    @objc func daysInYear() -> UInt {
        UInt(workCalendar.range(of: .day, in: .year, for: self as Date)?.count ?? 0)
    }
}
