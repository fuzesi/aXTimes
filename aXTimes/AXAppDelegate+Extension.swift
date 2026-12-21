//
//  AXAppDelegate+Extension.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 05/08/2017.
//  Copyright © 2017 aXimilate. All rights reserved.
//

import Foundation
import os

extension AXAppDelegate {
    @objc func handleRestoreBackup(_ url: URL) {
        DataSharingProcess(viewController: nil).restoreBackup(withURL: url)
    }

    @objc func handleImportOldData(_ url: URL) {
        DataSharingProcess(viewController: nil).importOldData(withURL: url)
    }
}

extension AXAppDelegate: AXInitiateCheckInOnSpecificProjectProtocol {
    public func triggerCheckIn(on project: Project) {
        self.project = project
    }
}

extension AXAppDelegate: WatchCommunicationAppDelegate {
    nonisolated func didReceiveMessage(_ message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let action = message["action"] as? String
        // WCSession supplies a non-Sendable block. Transfer it once under a
        // lock, then invoke it on the main actor without holding the lock.
        let pendingReply = OSAllocatedUnfairLock(uncheckedState: Optional(replyHandler))
        DispatchQueue.main.async {
            guard let reply = pendingReply.withLockUnchecked({ pending in
                defer { pending = nil }
                return pending
            }) else { return }
            guard self.dataReady, let store = AXDataStore.sharedInstance() else {
                reply([:])
                return
            }
            let result = self.processWatchAction(action, at: Date(), in: store)
            if result.changed {
                NotificationCenter.default.post(name: Notification.Name("outsidechangeOccured"), object: nil)
            }
            reply(result.payload)
            if result.changed { _ = store.savePendingChanges() }
        }
    }

    func processWatchAction(_ action: String?, at now: Date, in store: AXDataStore)
        -> (changed: Bool, payload: [String: Any]) {
        var entry = store.previousDayEntry(withCheckinLesser: now)
        var changed = false
        if action == "checkIn" {
            if entry == nil || (entry?.checkInTime != nil && entry?.checkOutTime != nil),
               let context = store.managedObjectContext,
               let project = store.defaultCheckInProject() ?? store.getBasicProject() {
                let item = context.newDayEntryEntity(withStart: now)
                AXAttendanceRecorder.performCheckIn(for: item, withTime: now, with: project)
                entry = item
                changed = true
            }
        } else if let item = entry, item.checkInTime != nil, item.checkOutTime == nil {
            let pause = item.lastSortedPause
            let canStart = pause == nil || (pause?.startTime != nil && pause?.endTime != nil)
            switch action {
            case "checkOut" where canStart:
                AXAttendanceRecorder.performCheckOut(for: item, withTime: now)
                changed = true
                if item.isDeleted { entry = store.previousDayEntry(withCheckinLesser: now) }
            case "pauseIn" where canStart:
                if let context = item.managedObjectContext {
                    item.addToPauses(context.newPauseEntity(withStart: now))
                    changed = true
                }
            case "pauseOut":
                if let pause, pause.startTime != nil, pause.endTime == nil {
                    AXAttendanceRecorder.finish(pause, atTime: now)
                    changed = true
                }
            default:
                break // load, unknown messages and invalid transitions only return state.
            }
        }
        return (changed, watchPayload(for: entry))
    }

    func watchPayload(for entry: DayEntry?) -> [String: Any] {
        guard let entry else { return [:] }
        var values: [String: Any] = ["currency": SettingsManager().currencyIso]
        if let start = entry.checkInTime {
            values["checkInTime"] = start
            values["checkInTimeZone"] = entry.checkInTimeZone
            if let end = entry.checkOutTime {
                values["checkOutTime"] = end
                values["checkOutTimeZone"] = entry.checkOutTimeZone
                values["checkoutTimeString"] = entry.netMinutes.multiplying(by: 60).numberAsSecondsToCountdownString()
                values["checkoutSalaryString"] = entry.incomeDisplayValueForCounter
            } else if let pause = entry.lastSortedPause, let time = pause.startTime, pause.endTime == nil {
                values["startTime"] = time
                values["checkoutSalaryString"] = entry.incomeUntilNowDisplayValue
            }
            if values["startTime"] == nil {
                values["secondsPaused"] = NSNumber(value: entry.minutesPausedNotZeroed.doubleValue * 60)
            }
        }
        if let comment = entry.comment, !(comment as NSString).trim().isEmpty { values["comment"] = comment }
        if entry.hourlyWage != nil { values["hourlyWage"] = entry.actualHourlyWage }
        return values
    }

    func writeToSharedSpace() {
        guard let identifier = Bundle.main.bundleIdentifier,
              let defaults = UserDefaults(suiteName: "group." + identifier),
              let store = AXDataStore.sharedInstance() else { return }
        let payload = watchPayload(for: store.previousDayEntry(withCheckinLesser: Date()))
        Self.write(payload, to: defaults)
        do {
            try WatchCommunication.shared.updateApplicationContext(payload)
        } catch {
            NSLog("Watch context update failed: %@", error.localizedDescription)
        }
    }

    static func write(_ payload: [String: Any], to defaults: UserDefaults) {
        for key in ["checkInTime", "checkOutTime", "startTime", "checkInTimeZone", "checkOutTimeZone",
                    "comment", "secondsPaused", "checkoutTimeString", "hourlyWage", "currency", "checkoutSalaryString"] {
            defaults.set(payload[key], forKey: key)
        }
    }
}
