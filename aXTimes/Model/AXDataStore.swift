import CoreData
import Foundation
import os

enum DayTypus: Int {
    case notSpecified = -2, noSelectionIsWork, notAWorkingDay, holiday, vacationDay, sickDay
}

enum AXEditResult: Int {
    case rejected, pending, saved
}

@MainActor
@objc(AXDataStore)
class AXDataStore: NSObject {
    private static let modelName = "DataModel"
    private static let openedKey = "AXHasOpenedLocalSQLiteStore"
    private static let shared = AXDataStore()
    static func sharedInstance() -> AXDataStore! { shared }

    private let container: NSPersistentContainer?
    var managedObjectContext: NSManagedObjectContext! { container?.viewContext }
    var restoringData = false
    var preservingImportedMetadata = false
    private(set) var hasPendingSaveFailure = false
    private var saving = false
    private var pendingEditCompletion: (() -> Void)?

    private override convenience init() {
        let defaults = UserDefaults.standard
        let existing = defaults.bool(forKey: Self.openedKey) || defaults.bool(forKey: "settings_launchedOnce")
        let loaded: NSPersistentContainer?
        do {
            guard let modelURL = Bundle.main.url(forResource: Self.modelName, withExtension: "momd"),
                  let model = NSManagedObjectModel(contentsOf: modelURL),
                  let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).last
            else { throw CocoaError(.fileReadUnknown) }
            loaded = try Self.openStore(at: directory.appendingPathComponent("aXTimes.sqlite"),
                                        model: model, allowCreation: !existing)
            defaults.set(true, forKey: Self.openedKey)
        } catch {
            Self.log("open", error)
            loaded = nil
        }
        self.init(container: loaded)
    }

    init(container: NSPersistentContainer?) {
        self.container = container
        super.init()
        guard let context = managedObjectContext else { return }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(contextChanged(_:)), name: .NSManagedObjectContextObjectsDidChange, object: context)
        center.addObserver(self, selector: #selector(contextWillSave(_:)), name: .NSManagedObjectContextWillSave, object: context)
        center.addObserver(self, selector: #selector(contextDidSave(_:)), name: .NSManagedObjectContextDidSave, object: context)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // Only a first launch may create a store. Never replace a failed or incomplete store.
    static func openStore(at url: URL, model: NSManagedObjectModel, allowCreation: Bool) throws -> NSPersistentContainer {
        guard url.isFileURL else { throw CocoaError(.fileReadUnknown) }
        let files = FileManager.default
        let attributes: [FileAttributeKey: Any]?
        do {
            attributes = try files.attributesOfItem(atPath: url.path)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile && allowCreation {
            attributes = nil
        }
        if let attributes {
            guard attributes[.type] as? FileAttributeType == .typeRegular else {
                throw CocoaError(.fileReadCorruptFile)
            }
            // A file that disappears or becomes unreadable after the lookup is not a new install.
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let header = Data("SQLite format 3\0".utf8)
            guard try handle.read(upToCount: header.count) == header else { throw CocoaError(.fileReadCorruptFile) }
        } else {
            for suffix in ["-wal", "-shm", "-journal"] {
                do {
                    _ = try files.attributesOfItem(atPath: url.path + suffix)
                } catch let missing as CocoaError where missing.code == .fileReadNoSuchFile {
                    continue
                }
                throw CocoaError(.fileReadCorruptFile)
            }
        }

        let description = NSPersistentStoreDescription(url: url)
        description.type = NSSQLiteStoreType
        description.shouldMigrateStoreAutomatically = true
        description.shouldInferMappingModelAutomatically = true
        description.shouldAddStoreAsynchronously = false
        let container = NSPersistentContainer(name: modelName, managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        let failure = OSAllocatedUnfairLock<Error?>(initialState: nil)
        container.loadPersistentStores { _, error in failure.withLock { $0 = error } }
        if let error = failure.withLock({ $0 }) { throw error }
        guard container.persistentStoreCoordinator.persistentStores.count == 1 else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSPersistentStoreOpenError)
        }
        return container
    }

    private static func log(_ operation: String, _ error: Error) {
        let failure = error as NSError
        NSLog("Core Data %@ failed (%@, %ld)", operation, failure.domain, failure.code)
    }

    func reportReadFailure(_ error: NSError) {
        Self.log("read", error)
        NotificationCenter.default.post(name: Notification.Name("AXStoreReadFailed"), object: self)
    }

    private func read<T>(_ operation: () throws -> T) -> T? {
        do { return try operation() }
        catch {
            reportReadFailure(error as NSError)
            return nil
        }
    }

    func editingContext() -> NSManagedObjectContext! {
        guard let parent = managedObjectContext else { return nil }
        let draft = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        draft.parent = parent
        return draft
    }

    func fetchObjectWithManagedObjectID(withChildContext id: NSManagedObjectID,
                                        andContext context: NSManagedObjectContext) -> NSManagedObject? {
        guard let parent = managedObjectContext else { return nil }
        if context.parent == nil { context.parent = parent }
        return read { try context.existingObject(with: id) }
    }

    func commitEdit(_ draft: NSManagedObjectContext?, afterSave: (() -> Void)?) -> AXEditResult {
        guard Thread.isMainThread, let draft, let parent = managedObjectContext,
              draft.concurrencyType == .mainQueueConcurrencyType, draft.parent === parent,
              !saving, !restoringData, !preservingImportedMetadata else { return .rejected }
        if parent.hasChanges && !savePendingChanges() { return .rejected }
        guard !parent.hasChanges else { return .rejected }
        do {
            saving = true
            defer { saving = false }
            try draft.save()
        } catch {
            Self.log("edit", error)
            return .rejected
        }
        pendingEditCompletion = afterSave
        return savePendingChanges() ? .saved : .pending
    }

    @discardableResult
    func savePendingChanges() -> Bool {
        guard let context = managedObjectContext, !saving, !restoringData, !preservingImportedMetadata else { return false }
        do {
            saving = true
            defer { saving = false }
            if context.hasChanges { try context.save() }
        } catch {
            hasPendingSaveFailure = true
            Self.log("save", error)
            NotificationCenter.default.post(name: Notification.Name("AXStoreSaveFailed"), object: self)
            return false
        }
        hasPendingSaveFailure = false
        let completion = pendingEditCompletion
        pendingEditCompletion = nil
        completion?()
        return true
    }

    @objc private func contextChanged(_ note: Notification) {
        savePendingChanges()
    }

    @objc private func contextWillSave(_ note: Notification) {
        guard !preservingImportedMetadata, let context = managedObjectContext else { return }
        let now = NSDate()
        for object in context.insertedObjects {
            let attributes = object.entity.attributesByName
            for key in ["creationDate", "lastModifiedDate"] where attributes[key] != nil {
                object.setPrimitiveValue(now, forKey: key)
            }
            if attributes["identifier"] != nil, object.primitiveValue(forKey: "identifier") == nil {
                object.setPrimitiveValue(UUID().uuidString, forKey: "identifier")
            }
        }
        for object in context.updatedObjects where object.entity.attributesByName["lastModifiedDate"] != nil {
            object.setPrimitiveValue(now, forKey: "lastModifiedDate")
        }
    }

    @objc private func contextDidSave(_ note: Notification) {
        guard let context = managedObjectContext else { return }
        for key in [NSDeletedObjectsKey, NSInsertedObjectsKey] {
            guard let objects = note.userInfo?[key] as? Set<NSManagedObject> else { continue }
            for case let entry as DayEntry in objects {
                guard let text = entry.comment, !(text as NSString).trim().isEmpty else { continue }
                var failed = false
                let comment = getComment(text, in: context, readFailed: &failed)
                guard !failed else { continue }
                let usage = comment?.usage?.intValue ?? 0
                if key == NSDeletedObjectsKey {
                    guard let comment else { continue }
                    if usage == 1 { context.delete(comment) }
                    else { comment.usage = NSNumber(value: usage - 1) }
                } else if let comment {
                    comment.usage = NSNumber(value: usage + 1)
                    comment.lastUsedDate = NSDate()
                } else {
                    _ = context.newCommentEntity(withComment: text)
                }
            }
        }
    }

    func getLatestWorkingWeekSetting(for date: Date, readFailed failed: inout Bool) -> WorkingWeekSetting? {
        let rows = schedule(from: date, limit: 1)
        failed = rows == nil
        return rows?.first
    }
}

extension AXDataStore {
    // A failed read must stay distinguishable from a successful empty fetch.
    private func fetch<T: NSFetchRequestResult>(_ request: NSFetchRequest<T>,
                                                 in context: NSManagedObjectContext? = nil) -> [T]? {
        guard let context = context ?? managedObjectContext else { return nil }
        return read { try context.fetch(request) }
    }

    private func count<T: NSFetchRequestResult>(_ request: NSFetchRequest<T>) -> UInt {
        guard let context = managedObjectContext else { return UInt(NSNotFound) }
        return UInt(read { try context.count(for: request) } ?? NSNotFound)
    }

    func getAllManagedObjects<T: NSManagedObject>(for type: T.Type) -> [T]? {
        fetch(NSFetchRequest<T>(entityName: NSStringFromClass(type)))
    }

    func getCountForAllManagedObjects(for type: NSManagedObject.Type) -> UInt {
        count(NSFetchRequest<NSManagedObject>(entityName: NSStringFromClass(type)))
    }

    func getComment(_ text: String, in context: NSManagedObjectContext, readFailed failed: inout Bool) -> Comment? {
        let request = Comment.fetchRequest()
        request.fetchLimit = 1
        request.predicate = NSPredicate(format: "commentText == %@", (text as NSString).trim())
        let rows = fetch(request, in: context)
        failed = rows == nil
        return rows?.first
    }

    private func comments(frequent: Bool, limit: UInt = 0, offset: UInt = 0) -> NSFetchRequest<Comment> {
        let request = Comment.fetchRequest()
        let date = NSSortDescriptor(key: "lastUsedDate", ascending: false)
        let usage = NSSortDescriptor(key: "usage", ascending: false)
        request.sortDescriptors = frequent ? [usage, date] : [date, usage]
        request.fetchLimit = Int(clamping: limit)
        request.fetchOffset = Int(clamping: offset)
        if frequent, let start = Calendar.current.date(byAdding: .month, value: -6, to: Date()) {
            request.predicate = NSPredicate(format: "lastUsedDate > %@", start as NSDate)
        }
        return request
    }

    func getCountCommentsAll() -> UInt { count(comments(frequent: false)) }
    func getCountCommentsFrequent() -> UInt { count(comments(frequent: true)) }

    func getCommentsAll(withLimit limit: UInt, withOffset offset: UInt) -> [Comment]? {
        fetch(comments(frequent: false, limit: limit, offset: offset))
    }

    func getCommentsFrequent(withLimit limit: UInt, withOffset offset: UInt) -> [Comment]? {
        fetch(comments(frequent: true, limit: limit, offset: offset))
    }

    private func entries(from start: Date, through end: Date, completed: Bool) -> [DayEntry]? {
        let request = DayEntry.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(key: "checkInTime", ascending: true)]
        let bounds = NSPredicate(format: "checkInTime >= %@ AND checkInTime <= %@", start as NSDate, end as NSDate)
        request.predicate = completed
            ? NSCompoundPredicate(andPredicateWithSubpredicates: [bounds, NSPredicate(format: "checkOutTime != nil")])
            : bounds
        return fetch(request)
    }

    func getListDayEntriesDateBetween(_ start: Date, andDate end: Date) -> [DayEntry]? {
        entries(from: start, through: end, completed: false)
    }

    func getDayEntries(for date: Date) -> [DayEntry]? {
        guard let day = Calendar.defaultCalendar(isStatic: true).dateInterval(of: .day, for: date) else { return nil }
        return entries(from: day.start, through: day.end.addingTimeInterval(-0.001), completed: false)
    }

    func getListDayEntry(forMonthInDetailView date: Date) -> [DayEntry]? {
        guard let month = Calendar.defaultCalendar(isStatic: true).dateInterval(of: .month, for: date) else { return nil }
        return entries(from: month.start, through: month.end.addingTimeInterval(-0.001), completed: false)
    }

    func getListDayEntry(forMonth date: Date) -> [DayEntry]? { summary(.month, date) }
    func getListDayEntry(forYear date: Date) -> [DayEntry]? { summary(.year, date) }

    private func summary(_ unit: Calendar.Component, _ date: Date) -> [DayEntry]? {
        guard let range = Calendar.defaultCalendar(isStatic: true).dateInterval(of: unit, for: date) else { return nil }
        return standardSummaryFetchWithCheck(in: range.start, andCheckOut: range.end)
    }

    func standardSummaryFetchWithCheck(in start: Date, andCheckOut end: Date) -> [DayEntry]? {
        // Preserve the inclusive report bounds and the recorded time zone at either edge.
        guard let lower = start.add(days: -1), let upper = end.add(days: 1) else { return nil }
        let zone = NSTimeZone.system.identifier
        return entries(from: lower, through: upper, completed: true)?.filter { entry in
            guard let date = entry.checkInTime as Date? else { return false }
            if date >= start && date <= end { return true }
            guard entry.checkInTimeZone != zone else { return false }
            return date.isSameDay(date < start ? start : end, receiverTimeZoneName: entry.checkInTimeZone,
                                  inputTimeZoneName: zone)
        }
    }

    private func schedule(from date: Date, limit: Int) -> [WorkingWeekSetting]? {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        let request = WorkingWeekSetting.fetchRequest()
        request.predicate = NSPredicate(format: "(year == %d AND month == %d AND day >= %d) OR " +
            "(year == %d AND month > %d AND day >= 1) OR (year > %d AND month >= 1 AND day >= 1)",
            year, month, day, year, month, year)
        request.sortDescriptors = [NSSortDescriptor(key: "validUntil", ascending: true)]
        request.fetchLimit = limit
        return fetch(request)
    }

    func getListWorkingWeekSettings(for date: Date) -> [WorkingWeekSetting]? { schedule(from: date, limit: 0) }

    func getDayType(forCalendarDay date: Date) -> DayType? {
        var failed = false
        return getDayType(forCalendarDay: date, readFailed: &failed)
    }

    func getDayType(forCalendarDay date: Date, readFailed failed: inout Bool) -> DayType? {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateFormat = "yyyy_MM_dd"
        let request = DayType.fetchRequest()
        request.predicate = NSPredicate(format: "calendarDay == %@", formatter.string(from: date))
        request.fetchLimit = 1
        let rows = fetch(request)
        failed = rows == nil
        return rows?.first
    }

    func getListDayTypes(forTime unit: SummaryUnit, andDate date: Date, withType type: DayTypus) -> [DayType]? {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let period: NSPredicate
        switch unit {
        case .week:
            guard let week = Calendar.defaultCalendar(isStatic: true).dateInterval(of: .weekOfYear, for: date) else { return nil }
            let start = calendar.component(.day, from: week.start)
            let last = week.end.addingTimeInterval(-60)
            let end = calendar.component(.day, from: last)
            let endMonth = calendar.component(.month, from: last)
            if month == endMonth {
                period = NSPredicate(format: "year == %d AND month == %d AND day >= %d AND day <= %d", year, month, start, end)
            } else {
                period = NSPredicate(format: "(year == %d AND month == %d AND day >= %d AND day <= 31) OR " +
                    "(year == %d AND month == %d AND day >= 1 AND day <= %d)",
                    year, month, start, calendar.component(.year, from: last), endMonth, end)
            }
        case .month:
            period = NSPredicate(format: "year == %d AND month == %d", year, month)
        case .year:
            period = NSPredicate(format: "year == %d", year)
        default:
            return []
        }
        var filters = [period]
        switch type {
        case .holiday: filters.append(NSPredicate(format: "holiday == YES"))
        case .vacationDay: filters.append(NSPredicate(format: "vacation == YES"))
        case .sickDay: filters.append(NSPredicate(format: "sickness == YES"))
        case .notAWorkingDay:
            filters.append(NSPredicate(format: "holiday == NO AND sickness == NO AND vacation == NO AND work == NO"))
        default: break
        }
        let request = DayType.fetchRequest()
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: filters)
        request.sortDescriptors = [NSSortDescriptor(key: "year", ascending: true)]
        return fetch(request)
    }
}

extension AXDataStore {
    typealias Results = NSFetchedResultsController<NSFetchRequestResult>

    func getBasicProject(with context: NSManagedObjectContext? = nil) -> Project? {
        guard let request = container?.managedObjectModel.fetchRequestTemplate(forName: "BasicProject_Request") else { return nil }
        return fetch(request, in: context)?.first as? Project
    }

    private func controller(_ entity: NSManagedObject.Type, by key: String, section: String? = nil,
                            matching predicate: NSPredicate? = nil, in context: NSManagedObjectContext? = nil) -> Results? {
        guard let context = context ?? managedObjectContext else { return nil }
        let request = NSFetchRequest<NSFetchRequestResult>(entityName: NSStringFromClass(entity))
        request.sortDescriptors = [NSSortDescriptor(key: key, ascending: true)]
        request.predicate = predicate
        let results = Results(fetchRequest: request, managedObjectContext: context, sectionNameKeyPath: section, cacheName: nil)
        return read {
            try results.performFetch()
            return results
        }
    }

    func getAllActiveCustomers(with context: NSManagedObjectContext? = nil) -> Results? {
        controller(Customer.self, by: "displayName", matching: NSPredicate(format: "active == YES"), in: context)
    }

    func getAllDayEntryEntities() -> Results? {
        controller(DayEntry.self, by: "checkInTime", section: "dayKey")
    }

    func getAllDayEntryEntitiesHonouringFilter() -> Results? {
        controller(DayEntry.self, by: "checkInTime", section: "dayKey", matching: NSPredicate(format: "project.filterActive == YES"))
    }

    func getAllDayTypeEntities() -> Results? {
        controller(DayType.self, by: "calendarDate", section: "dayKey")
    }

    func getAllWorkingWeekSettingEntities() -> Results? {
        controller(WorkingWeekSetting.self, by: "validUntil", section: "dayKey")
    }

    func getAllActiveProjects(with context: NSManagedObjectContext? = nil) -> Results? {
        let predicate = NSPredicate(format: "active == YES AND name != %@ AND basicProject == NO AND parent == nil",
                                    GlobalConstants.basicGlobalProjectName)
        return controller(Project.self, by: "name", matching: predicate, in: context)
    }

    func getAllProjects() -> Results? {
        controller(Project.self, by: "name", matching: NSPredicate(format: "parent == nil"))
    }

    func runningProjects(_ context: NSManagedObjectContext?, withinStart start: Date?, andEnd end: Date?) -> Results? {
        let now = Date()
        let predicate = NSPredicate(format: "parent == nil AND fromDate <= %@ AND (toDate == nil OR toDate >= %@)",
                                    (start ?? now) as NSDate, (end ?? now) as NSDate)
        return controller(Project.self, by: "name", matching: predicate, in: context)
    }

    func getAllProjectsWithoutBasic() -> Results? {
        let predicate = NSPredicate(format: "parent == nil AND name != %@ AND basicProject == NO",
                                    GlobalConstants.basicGlobalProjectName)
        return controller(Project.self, by: "name", matching: predicate)
    }

    func getAllProjectsWithFilterActivated() -> Results? {
        controller(Project.self, by: "name", matching: NSPredicate(format: "parent == nil AND filterActive == YES"))
    }

    func getAllProjectsWithFilterAndPartialFilterActivated() -> Results? {
        let predicate = NSPredicate(format: "parent == nil AND (filterActive == YES OR partialFilterActive == YES)")
        return controller(Project.self, by: "name", matching: predicate)
    }

    func projectPosition() -> Int {
        let request = Project.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(key: "position", ascending: false)]
        request.predicate = NSPredicate(format: "active == YES")
        request.fetchLimit = 1
        guard let rows = fetch(request) else { return NSNotFound }
        guard let project = rows.first else { return 0 }
        return (project.position?.intValue ?? 0) + 1
    }
}
