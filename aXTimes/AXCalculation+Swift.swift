//
//  AXCalculation+Swift.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 09/11/2016.
//  Copyright © 2016 aXimilate. All rights reserved.
//

import Foundation

@objc enum SummaryUnit: UInt {
    case day = 0
    case week = 1
    case month = 2
    case year = 3
}

@objc(AXCalculation)
final class AXCalculation: NSObject {
    // The caller already filters the entries by project. Keep the Objective-C selector.
    @objc(calculationResultForFetchedEntries:forDayTypesCalculationResult:andProject:)
    func calculationResult(forFetchedEntries entries: [DayEntry]?,
                           for days: AXDayTypesCalculationResult?,
                           andProject _: Project?) -> AXSummaryCalculationResult? {
        let result = AXSummaryCalculationResult(dayTypesCalculationResult: days)
        defer { result.createDisplayInformation() }
        guard let entries, !entries.isEmpty else { return result }

        let net = DayEntry.netTime(forArray: entries)
        let dailyHours = SettingsManager().hoursPerDay.decimalNumber
        let elapsedDays = days?.limitedRangeTargetDays?.decimalNumber ?? .zero
        result.netWorkingTimeHours = net
        result.pauseTimeHours = DayEntry.pauseTime(forArray: entries)
        result.averageTimePerDay = Self.averageHoursPerDay(days: elapsedDays, hours: net)
        result.income = DayEntry.income(forArray: entries)

        // Targets cover the full period. Overtime only covers elapsed working days.
        if dailyHours.isGreaterZero {
            let fullDays = days?.wholeRangeTargetDays?.decimalNumber ?? .zero
            result.targetTimeInHours = fullDays.multiplying(by: dailyHours)
            result.netWorkingTimeDays = net.hoursToDays(withHoursPerDay: dailyHours)
            if result.netWorkingTimeDays != nil {
                let overtime = Self.overtimeHours(withTargetWorkingDays: elapsedDays,
                                                  withHoursPerDay: dailyHours,
                                                  withNetTimeHours: net)
                result.overtimeHours = overtime
                result.overtimeDays = overtime?.hoursToDays(withHoursPerDay: dailyHours)
            }
        }
        return result
    }

    @objc static func overtimeHours(withTargetWorkingDays targetDays: NSDecimalNumber,
                              withHoursPerDay hoursPerDay: NSDecimalNumber,
                              withNetTimeHours netHours: NSDecimalNumber) -> NSDecimalNumber? {
        guard NSDecimalNumber.zero.compare(hoursPerDay) == .orderedAscending else {
            return nil
        }

        let targetNetHours = hoursPerDay.multiplying(by: targetDays)
        let overtime = netHours.subtracting(targetNetHours)

        return overtime
    }

    @objc static func averageHoursPerDay(days: NSDecimalNumber, hours: NSDecimalNumber) -> NSDecimalNumber? {
        guard NSDecimalNumber.zero.compare(days) == .orderedAscending else {
            return nil
        }

        return hours.dividing(by: days)
    }
}

extension AXCalculation {
    @objc(getTargetWorkingDaysForTimeUnit:andDate:andLastDayEntry:)
    @MainActor func getTargetWorkingDays(forTime unit: SummaryUnit, andDate date: Date,
                              andLast entry: DayEntry?) -> AXDayTypesCalculationResult? {
        guard let store = AXDataStore.sharedInstance() else { return nil }
        return targetDays(unit, date: date, last: entry, store: store, today: Date())
    }

    @MainActor func targetDays(_ unit: SummaryUnit, date: Date, last entry: DayEntry?,
                    store: AXDataStore, today: Date) -> AXDayTypesCalculationResult? {
        let calendar = Calendar.defaultCalendar(isStatic: true)
        let week = SettingsManager().workingWeek

        func period(_ unit: SummaryUnit, _ date: Date, _ last: DayEntry?) -> WorkDays {
            guard unit == .week || unit == .month,
                  let start = calendar.dateInterval(of: unit == .week ? .weekOfYear : .month, for: date)?.start
            else { return WorkDays() }
            let count = unit == .week ? 7 : (calendar.range(of: .day, in: .month, for: date)?.count ?? 0)
            let types = store.getListDayTypes(forTime: unit, andDate: date, withType: .notSpecified) ?? []
            let history = store.getListWorkingWeekSettings(for: start) ?? []
            return WorkDays.count(from: start, days: count, today: today, last: last,
                                  week: week, history: history, types: types)
        }

        guard unit == .year else { return period(unit, date, entry).result }
        var year = WorkDays()
        var parts = calendar.dateComponents([.year], from: date)
        parts.day = 1
        for month in 1...12 {
            parts.month = month
            guard let start = calendar.date(from: parts) else { return nil }
            let last = store.getListDayEntry(forMonth: start)?.last
            year.include(period(.month, start, last), hasEntries: last != nil)
        }
        return year.result
    }

    // Keep the original Double arithmetic for callers of the instance selector.
    @objc(overtimeHoursWithTargetWorkingDays:withHoursPerDay:withNetTimeHours:)
    func overtimeHours(targetDays: NSNumber?, dailyHours: NSNumber?, netHours: NSNumber?) -> NSNumber {
        let target = (dailyHours?.doubleValue ?? 0) * (targetDays?.doubleValue ?? 0)
        let hours = (netHours?.doubleValue ?? 0) - target
        return NSNumber(value: hours == 0 ? 0 : hours)
    }
}

struct WorkDays {
    var full = 0
    var elapsed = 0
    var sick = 0
    var vacation = 0
    var holidays = 0
    var off = 0

    var result: AXDayTypesCalculationResult {
        let value = AXDayTypesCalculationResult()
        value.wholeRangeTargetDays = NSNumber(value: full)
        value.limitedRangeTargetDays = NSNumber(value: elapsed)
        value.sicknessDays = NSNumber(value: sick)
        value.vacationDays = NSNumber(value: vacation)
        value.pulicHolidaysDays = NSNumber(value: holidays)
        value.dayOffDays = NSNumber(value: off)
        return value
    }

    mutating func include(_ month: WorkDays, hasEntries: Bool) {
        full += month.full
        // Months without entries contribute to the annual target, but not overtime.
        if hasEntries { elapsed += month.elapsed }
        sick += month.sick
        vacation += month.vacation
        holidays += month.holidays
        off += month.off
    }

    static func count(from start: Date, days: Int, today: Date, last: DayEntry?,
                      week: [NSNumber], history: [WorkingWeekSetting], types: [DayType]) -> WorkDays {
        let calendar = Calendar.defaultCalendar(isStatic: true)
        var cutoff = calendar.startOfDay(for: today)
        if let checkout = last?.checkOutTime as Date?,
           checkout.isSameDay(today, receiverTimeZoneName: last?.checkOutTimeZone,
                              inputTimeZoneName: NSTimeZone.system.identifier) {
            cutoff = cutoff.add(days: 1) ?? cutoff
        }

        var totals = WorkDays()
        var date = start
        for _ in 0..<days {
            defer { date = date.add(days: 1) ?? date }
            // Stored keys follow the user's calendar, weekdays follow the work calendar.
            let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
            guard let year = parts.year, let month = parts.month, let day = parts.day else { continue }
            if let type = types.first(where: {
                $0.year?.intValue == year && $0.month?.intValue == month && $0.day?.intValue == day
            }) {
                if type.isOff { totals.off += 1 }
                if type.holiday?.boolValue == true { totals.holidays += 1 }
                guard type.work?.boolValue == true else { continue }
                if type.vacation?.boolValue == true {
                    totals.vacation += 1
                    continue
                }
                if type.sickness?.boolValue == true {
                    totals.sick += 1
                    continue
                }
            } else {
                // The store returns settings sorted by validUntil, inclusive of the last day.
                let setting = history.first {
                    guard let y = $0.year?.intValue, let m = $0.month?.intValue,
                          let d = $0.day?.intValue, d >= 1, m >= 1 else { return false }
                    return (y, m, d) >= (year, month, day)
                }
                let schedule = setting?.workingWeek ?? week
                let weekday = calendar.component(.weekday, from: date)
                let index = Int(AXUtility.mondayBasedWeekday(UInt(weekday)))
                guard schedule.indices.contains(index), schedule[index].boolValue else {
                    totals.off += 1
                    continue
                }
            }
            totals.full += 1
            if date < cutoff { totals.elapsed += 1 }
        }
        return totals
    }
}
