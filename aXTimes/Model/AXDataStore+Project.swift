//
//  AXDataStore+Project.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 08/11/2016.
//  Copyright © 2016 aXimilate. All rights reserved.
//

import Foundation

extension AXDataStore {
    @objc func defaultProject() -> Project? {
        try? checkedDefaultProject()
    }

    func checkedDefaultProject() throws -> Project? {
        guard let projects = getAllProjects()?.fetchedObjects as? [Project] else {
            // The controller already reported the read failure.
            throw CocoaError(.persistentStoreOperation)
        }
        for project in projects {
            if project.isDefaultProject { return project }
            if let child = project.unsortedSubProjects.first(where: { $0.isDefaultProject }) { return child }
        }
        return nil
    }

    @objc func lastProjectCheckedInOn() -> Project? {
        return previousDayEntry(withCheckinLesser: Date())?.project
    }

    @objc func lastProjectCheckedInOn(withCheckinLesser date: Date) -> Project? {
        //checkout has to be set otherwise we might get the entry back which we are currently looking at
        return previousDayEntry(withCheckinLesser: date,
                                checkOutHasToBeSet: true)?.project
    }

    @objc func defaultCheckInProject() -> Project? {
        return defaultCheckInProject(withCheckInDate: Date())
    }

    @objc func defaultCheckInProject(withCheckInDate date: Date) -> Project? {
        var candidate: Project?
        if SettingsManager().isCheckinSettingNoProject {
            candidate = getBasicProject()
        } else if SettingsManager().isCheckinSettingLastProject {
            if let lastProject = lastProjectCheckedInOn(withCheckinLesser: date) {
                candidate = lastProject
            } else {
                // eg this is the case if the user has no dayentries
                // where the last project can be rertieved from
                candidate = getBasicProject()
            }
        } else {
            let selected: Project?
            do { selected = try checkedDefaultProject() } catch { return nil }
            if let defaultProject = selected {
                candidate = defaultProject
            } else {
                // there should be at least always one default project or
                // 'SettingsManager().isCheckinSettingLastProject' should be true
                // so at this point we have a problem and 
                // should make the basicProject the default project
                SettingsManager().makeBasicProjectDefault()
                candidate = getBasicProject()
            }
        }

        guard let settingsProject = candidate else { return nil }
        let tempDate = date.add(days: 1)
        let upper = tempDate?.truncateHours()
        let lower = tempDate?.add(days: -1)

        // test whether the selected project to check-in on
        // is fine regarding the date bounds
        // if not set the basicProject and perform the default project check
        // which throws out not running projects
        // this might also be the case if the last Project setting is selected
        // and the last project is not running
        // in this case the basicProject will be selected for the user
        // but the settings will not be changed
        // in the other cases the setting will be changed back to basicProject
        if let fromDate = settingsProject.fromDate as Date?, let actualLower = lower,
            let toDate = settingsProject.toDate as Date?, let actualUpper = upper {
            if !(fromDate.isEarlierOrEqual(than: actualLower) &&
                toDate.isLaterOrEqual(than:actualUpper)) {
                SettingsManager().defaultProjectCheck()
                return getBasicProject()
            }
        }

        return settingsProject
    }
}
