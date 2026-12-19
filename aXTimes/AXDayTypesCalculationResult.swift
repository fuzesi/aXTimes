import Foundation

@objc(AXDayTypesCalculationResult)
@objcMembers final class AXDayTypesCalculationResult: NSObject {
    var wholeRangeTargetDays: NSNumber? = 0
    var limitedRangeTargetDays: NSNumber? = 0
    var vacationDays: NSNumber? = 0
    var sicknessDays: NSNumber? = 0
    // Keep the original spelling for Objective-C callers and KVC.
    var pulicHolidaysDays: NSNumber? = 0
    var dayOffDays: NSNumber? = 0
    var isRelevantForYearOvertime: NSNumber? = 0

    override var description: String {
        func value(_ number: NSNumber?) -> String { number?.description ?? "(null)" }
        return [
            "Whole Range Target Days \(value(wholeRangeTargetDays))",
            "Limited Range Target Days \(value(limitedRangeTargetDays))",
            "Sickness Days \(value(sicknessDays))",
            "Vacation Days \(value(vacationDays))",
            "Public Holidays Days \(value(pulicHolidaysDays))",
            "Day Off Days \(value(dayOffDays))",
            "Is Relevant For Year Overtime \(value(isRelevantForYearOvertime))"
        ].joined(separator: " \n")
    }
}
