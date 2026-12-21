//
//  NSManagedObjectContext+Helper.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 19/04/2017.
//  Copyright © 2017 aXimilate. All rights reserved.
//

import CoreData
import Foundation

extension NSManagedObjectContext {
    @MainActor @objc var defaultProjectCount: Int {
        let request: NSFetchRequest<Project> = Project.fetchRequest()
        let predicate = NSPredicate(format: "defaultProject == %@",
                                    argumentArray: [true])
        request.predicate = predicate
        do {
            let defaultProjectsCount = try count(for: request)
            return defaultProjectsCount
        } catch {
            AXDataStore.sharedInstance()?.reportReadFailure(error as NSError)
            return NSNotFound
        }
    }

    @MainActor @objc var basicProjectCount: Int {
        let request: NSFetchRequest<Project> = Project.fetchRequest()
        let predicate = NSPredicate(format: "basicProject == %@ AND name == %@",
                                    argumentArray: [true, GlobalConstants.basicGlobalProjectName])
        request.predicate = predicate
        do {
            let defaultProjectsCount = try count(for: request)
            return defaultProjectsCount
        } catch {
            AXDataStore.sharedInstance()?.reportReadFailure(error as NSError)
            return NSNotFound
        }
    }

    func allDayEntries() throws -> [DayEntry] {
        let request: NSFetchRequest<DayEntry> = DayEntry.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(key: "checkInTime", ascending: true)]
        return try fetch(request)
    }
}
