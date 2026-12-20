import CoreData
import UIKit

@objc(AXUtility)
final class AXUtility: NSObject {
    @objc(localeToExportLanguageString:)
    static func locale(toExportLanguageString selection: String) -> String {
        let system = selection == GlobalConstants.nullString
        let identifier = system ? (Locale.preferredLanguages.first ?? Locale.current.identifier) : selection
        let locale = Locale(identifier: identifier)
        let language = locale.localizedString(forIdentifier: identifier) ?? "(null)"
        return system ? NSLocalizedString("System", comment: "") + " (" + language + ")" : language
    }

    @objc(dayTypeChangedWithIndex:withDate:)
    static func dayTypeChanged(with selection: Int, with date: Date) {
        guard let store = AXDataStore.sharedInstance() else { return }
        applyDayType(selection, date: date, store: store)
    }

    static func applyDayType(_ selection: Int, date: Date, store: AXDataStore) {
        var failed: ObjCBool = false
        let existing = store.getDayType(forCalendarDay: date, readFailed: &failed)
        guard !failed.boolValue, let context = store.managedObjectContext else { return }
        let type = DayTypus(rawValue: selection)
        if type == .notAWorkingDay || type == .noSelectionIsWork {
            let setting = store.getLatestWorkingWeekSetting(for: date, readFailed: &failed)
            guard !failed.boolValue else { return }
            let week = setting?.workingWeek ?? SettingsManager().workingWeek
            let weekday = Calendar.defaultCalendar(isStatic: true).component(.weekday, from: date)
            let index = Int(mondayBasedWeekday(UInt(weekday)))
            guard week.indices.contains(index) else { return }

            // Only persist an exception when the selection differs from the schedule.
            let requestedWork = type == .noSelectionIsWork
            if week[index].boolValue == requestedWork {
                if let existing { context.delete(existing) }
                return
            }
        }

        let day = existing ?? context.newDayTypeEntity(forTargetDate: date)
        switch type {
        case .notAWorkingDay: day.setOff()
        case .noSelectionIsWork: day.setWork()
        case .sickDay: day.setSickness()
        case .vacationDay: day.setVacation()
        case .holiday: day.setHoliday()
        default: break
        }
    }

    @objc(dayTypeArrayChanged:withDateArray:)
    static func dayTypeArrayChanged(_ selection: Int, withDateArray dates: NSMutableArray?) {
        guard let dates else { return }
        for case let date as Date in dates {
            dayTypeChanged(with: selection, with: date)
        }
    }

    @MainActor @objc(showWarning:from:)
    static func showWarning(_ message: String?, from presenter: UIViewController) {
        let alert = UIAlertController(title: NSLocalizedString("Warning", comment: ""),
                                      message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        presenter.present(alert, animated: true)
    }

    @MainActor @objc(acceptDraft:from:afterSave:)
    static func acceptDraft(_ draft: NSManagedObjectContext?, from presenter: UIViewController,
                            afterSave completion: (() -> Void)?) -> Bool {
        guard let store = AXDataStore.sharedInstance() else { return false }
        return acceptDraft(draft, store: store, from: presenter, afterSave: completion)
    }

    @MainActor
    static func acceptDraft(_ draft: NSManagedObjectContext?, store: AXDataStore, from presenter: UIViewController,
                            afterSave completion: (() -> Void)?) -> Bool {
        let result = store.commitEdit(draft, afterSave: completion)
        // The global retry alert owns pending writes and their completion callbacks.
        guard result == .rejected else { return true }
        if !store.hasPendingSaveFailure {
            DispatchQueue.main.async {
                showWarning(NSLocalizedString("EditRejected", comment: ""), from: presenter)
            }
        }
        return false
    }

    @discardableResult
    @objc(handleCommentChange:andText:)
    static func updateComment(_ entry: DayEntry?, text: String?) -> Bool {
        guard let text else { return true }
        guard let entry else { return false }
        if let original = entry.comment, (original as NSString).isEqual(to: text) { return true }
        guard let context = entry.managedObjectContext else { return false }
        let previous = entry.comment.map { ($0 as NSString).trim() }
        let trimmed = (text as NSString).trim()
        // The parent did-save observer counts a new entry exactly once.
        if entry.isInserted || previous.map({ ($0 as NSString).isEqual(to: trimmed) }) == true {
            entry.comment = text
            return true
        }

        guard let store = AXDataStore.sharedInstance() else { return false }
        var failed: ObjCBool = false
        func lookup(_ value: String?) -> Comment? {
            guard let value, !value.isEmpty else { return nil }
            return store.getComment(value, in: context, readFailed: &failed)
        }
        // Complete both reads before modifying either usage counter.
        let old = lookup(previous)
        guard !failed.boolValue else { return false }
        let next = lookup(trimmed)
        guard !failed.boolValue else { return false }
        if let next {
            next.usage = NSNumber(value: (next.usage?.intValue ?? 0) + 1)
            next.lastUsedDate = NSDate()
        } else if !trimmed.isEmpty {
            _ = context.newCommentEntity(withComment: trimmed)
        }
        if let old {
            let count = old.usage?.intValue ?? 0
            if count == 1 { context.delete(old) }
            else { old.usage = NSNumber(value: count - 1) }
        }
        entry.comment = text
        return true
    }
}
