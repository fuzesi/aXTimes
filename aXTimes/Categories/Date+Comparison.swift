//
//  Date+Comparison.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 08/11/2016.
//  Copyright © 2016 aXimilate. All rights reserved.
//

import Foundation

extension Date {

    func isEarlier(than date: Date) -> Bool {
        return compare(date) == .orderedAscending
    }

    func isEarlierOrEqual(than date: Date) -> Bool {
        return compare(date) == .orderedAscending || compare(date) == .orderedSame
    }

    func isLater(than date: Date) -> Bool {
        return compare(date) == .orderedDescending
    }

    func isLaterOrEqual(than date: Date) -> Bool {
        return compare(date) == .orderedDescending || compare(date) == .orderedSame
    }

    private func localParts(in name: String?) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        if let name, let zone = TimeZone(identifier: name) {
            calendar.timeZone = zone
        }
        return calendar.dateComponents([.year, .month, .day], from: self)
    }

    func isSameDay(_ date: Date, receiverTimeZoneName: String? = nil, inputTimeZoneName: String? = nil) -> Bool {
        localParts(in: receiverTimeZoneName) == date.localParts(in: inputTimeZoneName)
    }

    func isSameMonth(_ date: Date, receiverTimeZoneName: String? = nil, inputTimeZoneName: String? = nil) -> Bool {
        let lhs = localParts(in: receiverTimeZoneName)
        let rhs = date.localParts(in: inputTimeZoneName)
        return lhs.year == rhs.year && lhs.month == rhs.month
    }
}

extension NSDate {
    @objc(isSameDay:)
    func isSameDay(_ date: Date) -> Bool {
        (self as Date).isSameDay(date)
    }

    @objc(isSameDay:withReceiverTimeZoneName:andInputTimeZoneName:)
    func isSameDay(_ date: Date, receiver: String?, input: String?) -> Bool {
        (self as Date).isSameDay(date, receiverTimeZoneName: receiver, inputTimeZoneName: input)
    }

    @objc(isSameMonth:)
    func isSameMonth(_ date: Date) -> Bool {
        (self as Date).isSameMonth(date)
    }

    @objc(isSameMonth:withReceiverTimeZoneName:andInputTimeZoneName:)
    func isSameMonth(_ date: Date, receiver: String?, input: String?) -> Bool {
        (self as Date).isSameMonth(date, receiverTimeZoneName: receiver, inputTimeZoneName: input)
    }

    @objc func isSameMonthOnlyMonthComponent(_ date: Date) -> Bool {
        let calendar = Calendar(identifier: .gregorian)
        return calendar.component(.month, from: self as Date) == calendar.component(.month, from: date)
    }

    @objc(isWithinBeginDate:andEndDate:)
    func isWithin(begin: Date, end: Date) -> Bool {
        let date = self as Date
        return date >= begin && date <= end
    }
}
