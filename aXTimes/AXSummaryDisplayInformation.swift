import UIKit

@objc(AXSummaryDisplayInformation)
@objcMembers final class AXSummaryDisplayInformation: NSObject {
    var dayOff = GlobalConstants.nullString
    var publicHolidays = GlobalConstants.nullString
    var vacation = GlobalConstants.nullString
    var sickness = GlobalConstants.nullString
    var plannedWorkingTimeHours = GlobalConstants.nullString
    var plannedWorkingTimeDays: String? = GlobalConstants.nullString
    var netWorkingTimeHours = GlobalConstants.nullString
    var netWorkingTimeDays = GlobalConstants.nullString
    var pauseTimeHours = GlobalConstants.nullString
    var overtimeHours = GlobalConstants.nullString
    var overtimeDays = GlobalConstants.nullString
    var overtimeUseColor = false
    var overTimeColor = UIColor.black
    var averageTimePerDay = GlobalConstants.nullString
    var income = GlobalConstants.nullString
    var remainingBudget = GlobalConstants.nullString

    func updateDays(_ days: AXDayTypesCalculationResult?) {
        dayOff = String(days?.dayOffDays?.intValue ?? 0)
        publicHolidays = String(days?.pulicHolidaysDays?.intValue ?? 0)
        vacation = String(days?.vacationDays?.intValue ?? 0)
        sickness = String(days?.sicknessDays?.intValue ?? 0)
        plannedWorkingTimeDays = days?.wholeRangeTargetDays?.stringValue
    }

    func update(from result: AXSummaryCalculationResult) {
        if let hours = result.targetTimeInHours { plannedWorkingTimeHours = hours.displayTime }
        if let hours = result.netWorkingTimeHours { netWorkingTimeHours = hours.displayTime }
        if let days = result.netWorkingTimeDays {
            netWorkingTimeDays = days.stringValueNumberFormatted().append(withWhiteSpace: LocalizationConstants.days)
        }
        if let pause = result.pauseTimeHours {
            pauseTimeHours = pause.stringValueNumberFormatted().append(withWhiteSpace: LocalizationConstants.hourShort)
        }
        if let hours = result.overtimeHours {
            overtimeHours = hours.displayTime
            if hours.doubleValue != 0 {
                overtimeUseColor = true
                overTimeColor = hours.doubleValue < 0
                    ? UIColor(red: 205/255, green: 38/255, blue: 38/255, alpha: 1)
                    : UIColor(red: 108/255, green: 162/255, blue: 21/255, alpha: 1)
            }
        }
        if let days = result.overtimeDays {
            overtimeDays = days.stringValueNumberFormatted().append(withWhiteSpace: LocalizationConstants.days)
        }
        if let average = result.averageTimePerDay { averageTimePerDay = average.displayTime }
        if let amount = result.income {
            income = amount.stringValueNumberFormatted() + " " + SettingsManager().currencyIso
        }
        if let budget = result.remainingBudget {
            remainingBudget = budget.stringValueNumberFormatted() + " " + LocalizationConstants.hourShort
        }
    }
}
