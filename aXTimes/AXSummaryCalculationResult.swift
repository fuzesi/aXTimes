import Foundation

@objc(AXSummaryCalculationResult)
@objcMembers final class AXSummaryCalculationResult: NSObject {
    let displayInfo = AXSummaryDisplayInformation()
    var targetTimeInHours: NSNumber?
    var netWorkingTimeHours: NSNumber?
    var netWorkingTimeDays: NSNumber?
    var pauseTimeHours: NSNumber?
    var overtimeHours: NSNumber?
    var overtimeDays: NSNumber?
    var averageTimePerDay: NSNumber?
    var income: NSNumber?
    var remainingBudget: NSNumber?

    @objc(initWithDayTypesCalculationResult:)
    init(dayTypesCalculationResult days: AXDayTypesCalculationResult?) {
        super.init()
        displayInfo.updateDays(days)
    }

    @objc(initWithCalculationResults:withDayTypesCalculationResult:)
    convenience init(calculationResults rows: [AXSummaryCalculationResult]?,
                     with days: AXDayTypesCalculationResult?) {
        self.init(dayTypesCalculationResult: days)

        // Preserve the difference between no data and a total of zero.
        func sum(_ field: KeyPath<AXSummaryCalculationResult, NSNumber?>) -> NSNumber? {
            var total: NSNumber?
            for row in rows ?? [] {
                if let value = row[keyPath: field] {
                    total = (total ?? 0).addingDecimal(value)
                }
            }
            return total
        }

        netWorkingTimeHours = sum(\.netWorkingTimeHours)
        netWorkingTimeDays = sum(\.netWorkingTimeDays)
        pauseTimeHours = sum(\.pauseTimeHours)
        averageTimePerDay = sum(\.averageTimePerDay)
        income = sum(\.income)
        remainingBudget = sum(\.remainingBudget)

        // Apply the period target only once, even for nested project groups.
        if let netWorkingTimeHours {
            let daily = SettingsManager().hoursPerDay.decimalNumber
            let overtime = AXCalculation.overtimeHours(
                withTargetWorkingDays: days?.limitedRangeTargetDays?.decimalNumber ?? .zero,
                withHoursPerDay: daily, withNetTimeHours: netWorkingTimeHours.decimalNumber)
            overtimeHours = overtime
            overtimeDays = overtime?.hoursToDays(withHoursPerDay: daily)
        }
        createDisplayInformation()
    }

    func createDisplayInformation() {
        displayInfo.update(from: self)
    }
}
