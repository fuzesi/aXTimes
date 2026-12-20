import CoreData
import Foundation

@MainActor
@objc(AXAttendanceRecorder)
final class AXAttendanceRecorder: NSObject {
    @objc(performCheckInForEntry:withTime:withProject:)
    static func performCheckIn(for entry: DayEntry, withTime date: Date, with project: Project?) {
        entry.project = project ?? AXDataStore.sharedInstance().defaultCheckInProject()
            ?? AXDataStore.sharedInstance().getBasicProject()
        entry.comment = entry.project?.actualDefaultComment
        entry.configure(withStart: date)
    }

    @objc(performCheckOutForEntry:withTime:)
    static func performCheckOut(for entry: DayEntry, withTime date: Date) {
        entry.configure(withEnd: date)
        // minutesWorked truncates both timestamps before subtracting pauses.
        guard entry.minutesWorked.doubleValue >= 1 else {
            entry.managedObjectContext?.delete(entry)
            return
        }
        applyDefaultPauseSettings(to: entry)
        entry.normalize()
    }

    @objc(finishPause:atTime:)
    static func finish(_ pause: Pause, atTime date: Date) {
        pause.configure(withEnd: date)
        if pause.minutesPaused() < 1 {
            pause.managedObjectContext?.delete(pause)
        }
    }

    @objc(applyDefaultPauseSettingsToEntry:)
    static func applyDefaultPauseSettings(to entry: DayEntry) {
        let settings = SettingsManager()
        guard settings.isDefaultPause,
              let checkIn = entry.checkInTime as Date?,
              let checkOut = entry.checkOutTime as Date?,
              let context = entry.managedObjectContext else { return }

        let calendar = Calendar(identifier: .gregorian)
        let day = calendar.dateComponents([.year, .month, .day, .timeZone], from: checkIn)
        let weekday = AXUtility.mondayBasedWeekday(UInt(calendar.component(.weekday, from: checkIn)))
        func onCheckInDay(_ time: Date) -> Date? {
            var components = calendar.dateComponents([.hour, .minute, .second], from: time)
            components.year = day.year
            components.month = day.month
            components.day = day.day
            components.timeZone = day.timeZone
            return calendar.date(from: components)
        }

        guard let start = onCheckInDay(settings.defaultPauseStart(forWeekday: weekday)),
              let end = onCheckInDay(settings.defaultPauseEnd(forWeekday: weekday)),
              start >= checkIn, start <= checkOut, end >= checkIn, end <= checkOut else { return }

        // Preserve the original asymmetric rule: a pause ending inside the
        // default interval only blocks insertion if it also starts inside it.
        for pause in entry.sortedPauses {
            guard let existingStart = pause.startTime as Date? else { continue }
            if existingStart >= start && existingStart <= end { return }
            if let existingEnd = pause.endTime as Date?,
               existingStart <= start, start <= existingEnd,
               existingStart <= end, end <= existingEnd { return }
        }

        let pause = context.newPauseEntity(withStart: start)
        pause.configure(withEnd: end)
        entry.addToPauses(pause)
    }
}
