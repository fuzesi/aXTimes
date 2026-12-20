import UIKit
import CoreData

@objc(AXCpyViewController)
final class AXCpyViewController: UIViewController {
    @IBOutlet weak var datePicker: UIDatePicker!
    var currentDayEntry: DayEntry?
    var store: AXDataStore = AXDataStore.sharedInstance()
    private var copying = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Copy entry".localized
        view.backgroundColor = UIColor(red: 240/255, green: 240/255, blue: 240/255, alpha: 1)
        datePicker.datePickerMode = .date
        datePicker.maximumDate = Date()
        if let tomorrow = currentDayEntry?.checkInTime?.addingDays(1) {
            datePicker.date = tomorrow
        }
    }

    enum CopyFailure: String, Error {
        case incomplete = "You cannot copy an incomplete entry."
        case overlap = "You cannot copy to the target date because there is already at least one entry occupying the targeted date."
        case future = "You cannot copy to the target date because the entry would be in the future."
        case unavailable = "EditRejected"
    }

    // Validate against every project, including entries hidden by the calendar filter.
    func prepareCopy(on date: Date, now: Date = Date()) throws -> (NSManagedObjectContext, DayEntry) {
        guard let source = currentDayEntry, let start = source.checkInTime as Date?,
              let end = source.checkOutTime as Date?, end > start,
              source.sortedPauses.allSatisfy({ $0.isComplete }) else { throw CopyFailure.incomplete }
        let target = start.updateDayMonthYearComponent(withDate: date)
        let finish = target.addingTimeInterval(end.timeIntervalSince(start))
        guard target < now, finish < now else { throw CopyFailure.future }
        guard let parent = store.managedObjectContext, source.managedObjectContext === parent, !source.isDeleted,
              let context = store.editingContext() else { throw CopyFailure.unavailable }
        let request = NSFetchRequest<DayEntry>(entityName: "DayEntry")
        request.fetchLimit = 1
        request.predicate = NSPredicate(format: "checkInTime < %@ AND (checkOutTime == nil OR checkOutTime >= %@)",
                                        finish as NSDate, target as NSDate)
        guard try parent.fetch(request).isEmpty else { throw CopyFailure.overlap }
        guard let local = store.fetchObjectWithManagedObjectID(withChildContext: source.objectID, andContext: context) as? DayEntry,
              let copy = local.deepCopy(toTargetDate: date) else { throw CopyFailure.incomplete }
        return (context, copy)
    }

    @IBAction private func doneAction(_ sender: Any) {
        guard !copying, let presenter = presentingViewController else { return }
        do {
            let (draft, copy) = try prepareCopy(on: datePicker.date)
            guard let start = copy.checkInTime as Date? else {
                throw CopyFailure.unavailable
            }
            copying = true
            // A failed parent save can be retried later. Navigate only once it succeeds.
            let showCopy: () -> Void = { [weak presenter, weak store] in
                guard let store, let saved = store.nextDayEntry(withCheckinEqualGreater: start),
                      saved.checkInTime as Date? == start else { return }
                let root = presenter as? AXRootViewController
                let tabs = root?.contentViewController as? UITabBarController
                let navigation = tabs?.viewControllers?.dropFirst().first as? UINavigationController
                if navigation?.topViewController is AXDayEntryDetailsTableViewController {
                    navigation?.popViewController(animated: false)
                }
                NotificationCenter.default.post(name: Notification.Name("jumpToDate"), object: saved.checkInTime)
                if let navigation {
                    let details = AXDayEntryDetailsTableViewController()
                    details.store = store
                    details.dayEntry = saved
                    navigation.pushViewController(details, animated: true)
                }
            }
            var saved = false
            var dismissed = false
            let accepted = AXUtility.acceptDraft(draft, store: store, from: self, afterSave: {
                saved = true
                if dismissed { showCopy() }
            })
            guard accepted else { copying = false; return }
            presenter.dismiss(animated: true) {
                dismissed = true
                if saved { showCopy() }
            }
        } catch {
            let message = ((error as? CopyFailure) ?? .unavailable).rawValue.localized
            presenter.dismiss(animated: true) { AXUtility.showWarning(message, from: presenter) }
        }
    }

    @IBAction private func cancelAction(_ sender: Any) {
        dismiss(animated: true)
    }
}
