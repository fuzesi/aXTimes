import XCTest
import MessageUI
import CoreData
import UniformTypeIdentifiers
import WatchConnectivity
@testable import aXTimes

private final class EmptyColorPickerModel: NSObject, ColorPickerViewModelProtocol {
    let numberOfSections = 1
    let numberOfRowsInSection = 0
    func isSelected(indexPath: IndexPath) -> Bool { false }
    func color(indexPath: IndexPath) -> UIColor? { nil }
    func selectedIndexPath(indexPath: IndexPath) {}
}

private final class ProjectSelectionSpy: NSObject, AXProjectCheckinSettingsViewControllerProtocol {
    var selected: Project
    var changes: [Project] = []
    init(_ project: Project) { selected = project }
    func relevantProject() -> Project? { selected }
    func projectSelectionChanged(_ project: Project) { selected = project; changes.append(project) }
    func projectStart() -> Date { Date(timeIntervalSince1970: 0) }
    func projectEnd() -> Date { Date(timeIntervalSince1970: 4_000_000_000) }
}

private final class ProjectCheckInSpy: NSObject, AXInitiateCheckInOnSpecificProjectProtocol {
    var checkedInProject: Project?
    func triggerCheckIn(on project: Project) { checkedInProject = project }
}

@MainActor
final class UnitTest: XCTestCase {
    func testBackupCompatibilityIsOneWayBetweenKnownApps() {
        let pro = ("aXTimes Pro", "com.aximilate.axtimespro")
        let beta = ("aXTimes Pro Test", "com.aximilate.axtimespro.beta")
        func accepts(_ source: (String, String), into target: (String, String)) -> Bool {
            DataSharingController.acceptsBackup(sourceName: source.0, sourceID: source.1,
                                                destinationName: target.0, destinationID: target.1)
        }
        XCTAssertTrue(accepts(pro, into: pro))
        XCTAssertTrue(accepts(beta, into: beta))
        XCTAssertTrue(accepts(pro, into: beta))
        XCTAssertFalse(accepts(beta, into: pro))
        XCTAssertFalse(accepts((beta.0, pro.1), into: beta))
        XCTAssertFalse(accepts((pro.0, "other.app"), into: beta))
        XCTAssertFalse(accepts(pro, into: (beta.0, "other.app")))
    }

    func testBackupSourceValidationInInstalledVariant() throws {
        let pro = "com.aximilate.axtimespro"
        let beta = pro + ".beta"
        let destination = try XCTUnwrap(Bundle.main.bundleIdentifier)
        XCTAssertTrue([pro, beta].contains(destination))
        let service = DataSharingController(settingsManager: SettingsManager())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        // Deliberately omit the payload. This exercises the real file reader
        // and identity checks without allowing any write to the data store.
        for (name, id) in [("aXTimes Pro", pro), ("aXTimes Pro Test", beta), ("aXTimes Pro", "unknown")] {
            let metadata = ["kAXSourceApplicationNameKey": name, "kAXSourceApplicationIdentifierKey": id]
            try JSONSerialization.data(withJSONObject: metadata).write(to: url)
            let accepted = id == destination || (destination == beta && id == pro)
            XCTAssertThrowsError(try service.restoreFromBackup(withBackupFileURL: url)) { error in
                XCTAssertEqual(error as? BackupRestoreError, accepted ? .missingPayload : .invalidState)
            }
        }
    }

    func testBackupDocumentAndPrivacyResources() throws {
        let types = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]])
        XCTAssertEqual(types.first?["LSItemContentTypes"] as? [String], [UTType.json.identifier])
        let url = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        let manifest = try XCTUnwrap(plist as? [String: Any])
        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        let entries = try XCTUnwrap(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let defaults = entries.first { $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults" }
        let reasons = try XCTUnwrap(defaults?["NSPrivacyAccessedAPITypeReasons"] as? [String])
        XCTAssertEqual(Set(reasons), ["CA92.1", "1C8F.1"])
    }

    func testRoundingAndSummaryRawValuesRemainCompatible() {
        XCTAssertEqual((0...2).map { RoundingBehaviour(rawValue: UInt($0)) }, [.default, .roundDown, .roundUp])
        XCTAssertNil(RoundingBehaviour(rawValue: 3))
        XCTAssertEqual((0...3).map { SummaryUnit(rawValue: UInt($0)) }, [.day, .week, .month, .year])
    }

    @MainActor
    private func showTestController(_ controller: UIViewController) throws -> () -> Void {
        // Use the visible host instead of racing UIWindow's asynchronous appearance callbacks.
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let host = try XCTUnwrap(scene.keyWindow?.rootViewController)
        host.addChild(controller)
        controller.beginAppearanceTransition(true, animated: false)
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        host.view.addSubview(controller.view)
        controller.didMove(toParent: host)
        controller.endAppearanceTransition()
        return {
            guard controller.parent === host else { return }
            controller.willMove(toParent: nil)
            controller.beginAppearanceTransition(false, animated: false)
            controller.view.removeFromSuperview()
            controller.endAppearanceTransition()
            controller.removeFromParent()
        }
    }

    @MainActor
    func testProjectSelectionPreservesHierarchyAndSelection() throws {
        let context = try makeContext()
        let basic = Project(context: context)
        basic.name = GlobalConstants.basicGlobalProjectName
        basic.basicProject = true
        let parent = Project(context: context)
        parent.name = "Parent"
        parent.colourAsHex = "#123456"
        let childA = Project(context: context)
        childA.name = "Alpha"
        childA.parent = parent
        let childB = Project(context: context)
        childB.name = "Beta"
        childB.parent = parent
        let leaf = Project(context: context)
        leaf.name = "Standalone"
        leaf.colourAsHex = "#abc123"
        let request = NSFetchRequest<Project>(entityName: "Project")
        request.predicate = NSPredicate(format: "parent == nil AND name != %@", GlobalConstants.basicGlobalProjectName)
        request.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        let results = NSFetchedResultsController(fetchRequest: request, managedObjectContext: context,
                                                 sectionNameKeyPath: nil, cacheName: nil)
        try results.performFetch()
        let spy = ProjectSelectionSpy(childB)
        let controller = AXProjectCheckinSettingsViewController()
        controller.projectSelectionDelegate = spy
        controller.childContext = context
        controller.setValue(results, forKey: "fetchedResultsController")
        let dismissController = try showTestController(controller)
        defer { dismissController() }
        controller.view.layoutIfNeeded()
        let table = try XCTUnwrap(controller.value(forKey: "tableView") as? UITableView)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 0), 1)
        XCTAssertEqual(table.numberOfRows(inSection: 1), 4)
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 1, section: 1))?.textLabel?.text, "Alpha")
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 2, section: 1))?.textLabel?.text, "Beta")
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 2, section: 1))?.accessoryType, .checkmark)
        let parentCell = try XCTUnwrap(table.cellForRow(at: IndexPath(row: 0, section: 1)))
        let colorView = try XCTUnwrap(parentCell.value(forKey: "colorView") as? UIView)
        XCTAssertEqual(colorView.backgroundColor, parent.color)
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 1, section: 1))
        XCTAssertTrue(spy.selected === childA)
        XCTAssertEqual(spy.changes.count, 1)
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 1, section: 1))?.accessoryType, .checkmark)
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 0, section: 1))
        XCTAssertEqual(table.numberOfRows(inSection: 1), 2)
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 0, section: 1))
        XCTAssertEqual(table.numberOfRows(inSection: 1), 4)
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 1, section: 1))?.accessoryType, .checkmark)
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 3, section: 1))
        XCTAssertTrue(spy.selected === leaf)
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 3, section: 1))?.accessoryType, .checkmark)
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertTrue(spy.selected === basic)
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 0, section: 0))?.accessoryType, .checkmark)
        dismissController()

        let checkIn = ProjectCheckInSpy()
        let checkInController = AXProjectCheckinSettingsViewController()
        checkInController.checkInOnProjectDelegate = checkIn
        checkInController.childContext = context
        checkInController.setValue(results, forKey: "fetchedResultsController")
        let dismissCheckInController = try showTestController(checkInController)
        defer { dismissCheckInController() }
        checkInController.view.layoutIfNeeded()
        let checkInTable = try XCTUnwrap(checkInController.value(forKey: "tableView") as? UITableView)
        checkInTable.reloadData()
        checkInTable.layoutIfNeeded()
        let leafRow = checkInTable.numberOfRows(inSection: 1) - 1
        checkInTable.delegate?.tableView?(checkInTable, didSelectRowAt: IndexPath(row: leafRow, section: 1))
        XCTAssertNil(checkIn.checkedInProject)
        _ = checkInController.perform(NSSelectorFromString("done"))
        XCTAssertTrue(checkIn.checkedInProject === leaf)
        dismissCheckInController()

        let importController = AXProjectCheckinSettingsViewController()
        importController.isOldDataImport = true
        importController.childContext = context
        importController.setValue(results, forKey: "fetchedResultsController")
        let dismissImportController = try showTestController(importController)
        defer { dismissImportController() }
        importController.view.layoutIfNeeded()
        let importTable = try XCTUnwrap(importController.value(forKey: "tableView") as? UITableView)
        importTable.reloadData()
        importTable.layoutIfNeeded()
        let importLeafRow = importTable.numberOfRows(inSection: 1) - 1
        importTable.delegate?.tableView?(importTable, didSelectRowAt: IndexPath(row: importLeafRow, section: 1))
        let importedSelection = importController.perform(NSSelectorFromString("getSelectedProject"))?.takeUnretainedValue() as? Project
        XCTAssertTrue(importedSelection === leaf)
        dismissImportController()

        let settings = SettingsManager()
        let wasNoProject = settings.isCheckinSettingNoProject
        let wasLastProject = settings.isCheckinSettingLastProject
        defer {
            settings.isCheckinSettingNoProject = false
            settings.isCheckinSettingLastProject = false
            settings.isCheckinSettingNoProject = wasNoProject
            settings.isCheckinSettingLastProject = wasLastProject
        }
        let settingsController = AXProjectCheckinSettingsViewController()
        settingsController.childContext = context
        settingsController.setValue(results, forKey: "fetchedResultsController")
        let dismissSettingsController = try showTestController(settingsController)
        defer { dismissSettingsController() }
        settingsController.view.layoutIfNeeded()
        let settingsTable = try XCTUnwrap(settingsController.value(forKey: "tableView") as? UITableView)
        settingsTable.reloadData()
        settingsTable.layoutIfNeeded()
        XCTAssertEqual(settingsTable.numberOfRows(inSection: 0), 2)
        settingsTable.delegate?.tableView?(settingsTable, didSelectRowAt: IndexPath(row: 1, section: 0))
        XCTAssertTrue(settings.isCheckinSettingLastProject)
        XCTAssertFalse(settings.isCheckinSettingNoProject)
        settingsTable.delegate?.tableView?(settingsTable, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertTrue(settings.isCheckinSettingNoProject)
        XCTAssertFalse(settings.isCheckinSettingLastProject)
        XCTAssertTrue(basic.defaultProject?.boolValue == true)
        let settingsLeafRow = settingsTable.numberOfRows(inSection: 1) - 1
        settingsTable.delegate?.tableView?(settingsTable, didSelectRowAt: IndexPath(row: settingsLeafRow, section: 1))
        XCTAssertFalse(settings.isCheckinSettingNoProject)
        XCTAssertFalse(settings.isCheckinSettingLastProject)
        XCTAssertTrue(leaf.defaultProject?.boolValue == true)
        XCTAssertFalse(basic.defaultProject?.boolValue == true)
    }

    func testSideMenuOpensAndClosesWithoutChangingContent() throws {
        let previouslyEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(previouslyEnabled) }
        let menu = AXRootViewController()
        let contentController = UIViewController()
        let filterController = UIViewController()
        menu.contentViewController = contentController
        menu.leftMenuViewController = filterController
        menu.loadViewIfNeeded()
        menu.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        menu.view.layoutIfNeeded()
        let content = try XCTUnwrap(menu.value(forKey: "contentViewContainer") as? UIView)
        XCTAssertEqual(content.frame.minX, 0, accuracy: 0.1)
        XCTAssertTrue(contentController.parent === menu)
        XCTAssertTrue(filterController.parent === menu)
        menu.presentLeftMenuViewController()
        XCTAssertEqual(content.frame.minX, 310, accuracy: 0.1)
        XCTAssertEqual(filterController.view.frame.width, 310, accuracy: 0.1)
        menu.hideMenuViewController()
        XCTAssertEqual(content.frame.minX, 0, accuracy: 0.1)
        XCTAssertEqual(menu.preferredStatusBarStyle, contentController.preferredStatusBarStyle)
        XCTAssertEqual(menu.prefersStatusBarHidden, contentController.prefersStatusBarHidden)
    }

    func testOpenSideMenuAdaptsToViewSize() throws {
        let previouslyEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(previouslyEnabled) }
        let menu = AXRootViewController()
        menu.contentViewController = UIViewController()
        menu.leftMenuViewController = UIViewController()
        menu.loadViewIfNeeded()
        menu.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        menu.view.layoutIfNeeded()
        menu.presentLeftMenuViewController()
        let animationFinished = expectation(description: "menu animation completes")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { animationFinished.fulfill() }
        wait(for: [animationFinished], timeout: 1)
        menu.view.frame.size = CGSize(width: 430, height: 932)
        menu.view.setNeedsLayout()
        menu.view.layoutIfNeeded()
        let content = try XCTUnwrap(menu.value(forKey: "contentViewContainer") as? UIView)
        XCTAssertEqual(content.frame.minX, 330, accuracy: 0.1)
        XCTAssertEqual(menu.leftMenuViewController.view.frame.width, 330, accuracy: 0.1)
    }

    @MainActor
    func testReportHierarchyPreservesDisplayedValues() throws {
        let context = try makeContext()
        let parent = Project(context: context)
        parent.name = "Parent"
        parent.filterActive = true
        parent.colourAsHex = "#123456"
        let child = Project(context: context)
        child.name = "Child"
        child.filterActive = true
        child.parent = parent
        let hidden = Project(context: context)
        hidden.name = "Filtered out"
        hidden.filterActive = false
        hidden.parent = parent
        let request = NSFetchRequest<NSFetchRequestResult>(entityName: "Project")
        request.predicate = NSPredicate(format: "parent == nil")
        request.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        let results = NSFetchedResultsController(fetchRequest: request, managedObjectContext: context,
                                                 sectionNameKeyPath: nil, cacheName: nil)
        try results.performFetch()
        let target = AXDayTypesCalculationResult()
        target.wholeRangeTargetDays = 1
        target.limitedRangeTargetDays = 1
        let parentResult = try XCTUnwrap(AXCalculation().calculationResult(forFetchedEntries: [], for: target, andProject: parent))
        let childResult = try XCTUnwrap(AXCalculation().calculationResult(forFetchedEntries: [], for: target, andProject: child))
        parentResult.displayInfo.netWorkingTimeHours = "12 h"
        parentResult.displayInfo.netWorkingTimeDays = "1.5 d"
        parentResult.displayInfo.overtimeHours = "-2 h"
        parentResult.displayInfo.overtimeDays = "-0.25 d"
        parentResult.displayInfo.overtimeUseColor = true
        parentResult.displayInfo.overTimeColor = .red
        parentResult.displayInfo.plannedWorkingTimeDays = "10"
        parentResult.displayInfo.vacation = "2"
        childResult.displayInfo.netWorkingTimeHours = "4 h"
        childResult.displayInfo.netWorkingTimeDays = "0.5 d"
        parentResult.displayInfo.averageTimePerDay = "3 h"
        childResult.displayInfo.averageTimePerDay = "1 h"
        parentResult.displayInfo.income = "120 EUR"
        childResult.displayInfo.income = "40 EUR"
        let controller = UIStoryboard(name: "MainStoryboard", bundle: nil).instantiateViewController(withIdentifier: "AXSummaryCalendarViewController")
        controller.setValue(SelectedDateViewModel(date: Date()), forKey: "selectedDateViewModel")
        let dismissController = try showTestController(controller)
        defer { dismissController() }
        controller.view.layoutIfNeeded()
        controller.setValue(results, forKey: "fetchedResultsController")
        controller.setValue(parentResult, forKey: "calculationResult")
        controller.setValue([parent.objectID: parentResult, child.objectID: childResult], forKey: "projectResults")
        _ = controller.perform(NSSelectorFromString("rebuildVisibleReportRows"))
        let table = try XCTUnwrap(controller.value(forKey: "tableView") as? UITableView)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 1), 4)
        let average = try XCTUnwrap(table.cellForRow(at: IndexPath(row: 2, section: 1)) as? AXSummaryRegularTableViewCell)
        XCTAssertEqual(average.customDetailTextLabel.textAlignment, .right)
        XCTAssertEqual(average.customDetailTextLabel.textColor, DetailPalette.teal)
        XCTAssertEqual(average.customDetailTextLabel.font.fontName, "HelveticaNeue-Light")
        func label(_ cell: UITableViewCell?, _ key: String) -> String? {
            (cell?.value(forKey: key) as? UILabel)?.text
        }
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 0, section: 1)), "timeRangeLabel"), "12 h")
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 1, section: 1)), "timeRangeLabel"), "-2 h")
        let overtime = try XCTUnwrap(table.cellForRow(at: IndexPath(row: 1, section: 1))?.value(forKey: "timeRangeLabel") as? UILabel)
        XCTAssertEqual(overtime.textColor, .red)
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 0, section: 0)), "workDayLabel"), "10")
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 0, section: 0)), "vacationLabel"), "2")
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 0, section: 1))
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 1), 5)
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 1, section: 1)), "timeRangeLabel"), "12 h")
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 1, section: 1))
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 1), 6)
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 2, section: 1)), "timeRangeLabel"), "4 h")
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 2, section: 1)), "totalTimeLabel"), "0.5 d")
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 0, section: 1))
        XCTAssertEqual(table.numberOfRows(inSection: 1), 4)
        table.scrollToRow(at: IndexPath(row: 2, section: 1), at: .top, animated: false)
        table.layoutIfNeeded()
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 2, section: 1))
        table.layoutIfNeeded()
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 3, section: 1)), "customDetailTextLabel"), "3 h")
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 3, section: 1))
        table.layoutIfNeeded()
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 4, section: 1)), "customDetailTextLabel"), "1 h")
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 2, section: 1))
        XCTAssertEqual(table.numberOfRows(inSection: 1), 4)
        table.scrollToRow(at: IndexPath(row: 3, section: 1), at: .bottom, animated: false)
        table.layoutIfNeeded()
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 3, section: 1)), "customDetailTextLabel"), "120 EUR")
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 3, section: 1))
        table.scrollToRow(at: IndexPath(row: 4, section: 1), at: .bottom, animated: false)
        table.layoutIfNeeded()
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 4, section: 1)), "customDetailTextLabel"), "120 EUR")
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 4, section: 1))
        table.scrollToRow(at: IndexPath(row: 5, section: 1), at: .bottom, animated: false)
        table.layoutIfNeeded()
        XCTAssertEqual(label(table.cellForRow(at: IndexPath(row: 5, section: 1)), "customDetailTextLabel"), "40 EUR")
    }

    @MainActor
    func testProjectSummaryExpandsOnlyFilteredChildren() throws {
        let context = try makeContext()
        let parent = Project(context: context)
        parent.name = "Parent"
        parent.colourAsHex = "#123456"
        parent.filterActive = true
        let visible = Project(context: context)
        visible.name = "Alpha"
        visible.colourAsHex = "#654321"
        visible.filterActive = true
        visible.parent = parent
        let hidden = Project(context: context)
        hidden.name = "Beta"
        hidden.filterActive = false
        hidden.parent = parent
        let request = NSFetchRequest<NSFetchRequestResult>(entityName: "Project")
        request.predicate = NSPredicate(format: "parent == nil")
        request.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        let results = NSFetchedResultsController(fetchRequest: request, managedObjectContext: context,
                                                 sectionNameKeyPath: nil, cacheName: nil)
        try results.performFetch()
        let controller = AXProjectsSummaryViewController()
        controller.fetchedResultsController = results
        let dismissController = try showTestController(controller)
        defer { dismissController() }
        controller.view.layoutIfNeeded()
        let table = try XCTUnwrap(controller.value(forKey: "tableView") as? UITableView)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 0), 1)
        let parentCell = try XCTUnwrap(table.cellForRow(at: IndexPath(row: 0, section: 0)) as? ProjectSummaryTableViewCell)
        XCTAssertEqual(parentCell.projectColor.backgroundColor, parent.color)
        XCTAssertEqual(parentCell.workingTimeValueLabel.text, parent.netTimeHoursDisplayValue)
        XCTAssertEqual(parentCell.remainingBudgetValueLabel.text, parent.remainingBudgetHoursTotalDisplayValue())
        XCTAssertEqual(parentCell.incomeValueLabel.text, parent.incomeDisplayValue())
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 0), 2)
        let childCell = try XCTUnwrap(table.cellForRow(at: IndexPath(row: 1, section: 0)) as? ProjectSummarySubTableViewCell)
        XCTAssertEqual(childCell.projectName.text, visible.displayNameForTreeView())
        XCTAssertEqual(childCell.projectColor.backgroundColor, visible.color)
        XCTAssertEqual(childCell.workingTimeValueLabel.text, visible.netTimeHoursDisplayValue)
        XCTAssertEqual(childCell.incomeValueLabel.text, visible.incomeDisplayValue())
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(table.numberOfRows(inSection: 0), 1)
        hidden.filterActive = true
        controller.reload()
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(table.numberOfRows(inSection: 0), 3)
        let emptyRequest = NSFetchRequest<NSFetchRequestResult>(entityName: "Project")
        emptyRequest.predicate = NSPredicate(format: "name == %@", "missing")
        emptyRequest.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        let emptyResults = NSFetchedResultsController(fetchRequest: emptyRequest, managedObjectContext: context,
                                                      sectionNameKeyPath: nil, cacheName: nil)
        try emptyResults.performFetch()
        controller.fetchedResultsController = emptyResults
        XCTAssertEqual(table.numberOfRows(inSection: 0), 0)
    }

    @MainActor
    func testProjectFilterHierarchyAndSelection() throws {
        let context = try makeContext()
        let parent = Project(context: context)
        parent.name = "Parent"
        parent.filterActive = true
        parent.colourAsHex = "#123456"
        let childA = Project(context: context)
        childA.name = "Alpha"
        childA.filterActive = true
        childA.parent = parent
        let childB = Project(context: context)
        childB.name = "Beta"
        childB.filterActive = true
        childB.parent = parent
        let request = NSFetchRequest<Project>(entityName: "Project")
        request.predicate = NSPredicate(format: "parent == nil")
        request.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        let results = NSFetchedResultsController(fetchRequest: request, managedObjectContext: context,
                                                 sectionNameKeyPath: nil, cacheName: nil)
        try results.performFetch()
        let controller = AXLeftMenuViewController()
        controller.setValue(results, forKey: "fetchedResultsController")
        let dismissController = try showTestController(controller)
        defer { dismissController() }
        controller.view.layoutIfNeeded()
        let table = try XCTUnwrap(controller.value(forKey: "tableView") as? UITableView)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 1), 1)
        let parentCell = try XCTUnwrap(table.cellForRow(at: IndexPath(row: 0, section: 1)))
        XCTAssertEqual(parentCell.bounds.height, 44, accuracy: 1)
        let label = try XCTUnwrap(parentCell.value(forKey: "customTextLabel") as? UILabel)
        let originalFont = label.font
        label.font = UIFont.systemFont(ofSize: 44)
        let size = parentCell.contentView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        XCTAssertGreaterThanOrEqual(size.height, label.font.lineHeight + 9)
        label.font = originalFont
        let colorView = try XCTUnwrap(parentCell.value(forKey: "colorView") as? UIView)
        XCTAssertEqual(colorView.backgroundColor, parent.color)
        let expand = try XCTUnwrap(parentCell.value(forKey: "expandButton") as? UIButton)
        expand.sendActions(for: .touchUpInside)
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 1), 3)
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 1, section: 1))?.textLabel?.text, "Alpha")
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 2, section: 1))?.textLabel?.text, "Beta")
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 1, section: 1))
        XCTAssertFalse(childA.isFilterActive)
        XCTAssertTrue(childB.isFilterActive)
        XCTAssertTrue(parent.isFilterActiveForAtLeastOneSubProject)
        XCTAssertFalse(parent.isFilterActive)
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 0, section: 1))?.accessoryType, .checkmark)
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 0, section: 1))
        XCTAssertFalse(childA.isFilterActive)
        XCTAssertFalse(childB.isFilterActive)
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertTrue(parent.isFilterActive)
        XCTAssertTrue(childA.isFilterActive)
        XCTAssertTrue(childB.isFilterActive)
        table.delegate?.tableView?(table, didSelectRowAt: IndexPath(row: 3, section: 0))
        XCTAssertFalse(parent.isFilterActive)
        XCTAssertFalse(childA.isFilterActive)
        XCTAssertFalse(childB.isFilterActive)
        let refreshedParentCell = try XCTUnwrap(table.cellForRow(at: IndexPath(row: 0, section: 1)))
        let collapse = try XCTUnwrap(refreshedParentCell.value(forKey: "expandButton") as? UIButton)
        collapse.sendActions(for: .touchUpInside)
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 1), 1)
    }

    @MainActor
    func testWatchContextDelegateCanUnregisterDuringDelivery() throws {
        final class Receiver: WatchCommunicationWatchDelegate {
            let communication: WatchCommunication
            var values: [Int] = []
            init(_ communication: WatchCommunication) { self.communication = communication }
            func latestContext(_ context: [String: Any]) {
                if let value = context["value"] as? Int { values.append(value) }
                communication.watchDelegate = nil
            }
        }

        try XCTSkipUnless(WCSession.isSupported())
        let communication = WatchCommunication.shared
        let previous = communication.watchDelegate
        defer { communication.watchDelegate = previous }
        weak var released: Receiver?
        do {
            let receiver = Receiver(communication)
            released = receiver
            communication.watchDelegate = receiver
            communication.session(.default, didReceiveApplicationContext: ["value": 1])
            communication.session(.default, didReceiveApplicationContext: ["value": 2])
            XCTAssertEqual(receiver.values, [1])
            communication.watchDelegate = receiver
        }
        XCTAssertNil(released)
    }

    @MainActor
    func testRestoreErrorKeepsExistingUnlock() async throws {
        let suite = "restore-error-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let product = IAPProducts.projects
        defaults.set(true, forKey: product)
        var calls = 0
        let helper = IAPHelper(productIds: [product], defaults: defaults, observeUpdates: false) {
            calls += 1
            if calls == 1 { throw URLError(.notConnectedToInternet) }
            throw CancellationError()
        }
        do {
            _ = try await helper.restorePurchases()
            XCTFail("Expected a network failure")
        } catch let error as URLError { XCTAssertEqual(error.code, .notConnectedToInternet) }
        do {
            _ = try await helper.restorePurchases()
            XCTFail("Expected a cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(calls, 2)
        XCTAssertTrue(helper.isProductPurchased(product))
        XCTAssertTrue(defaults.bool(forKey: product))
    }

    private func makeContext() throws -> NSManagedObjectContext {
        // Core Data resolves entity classes process-wide. Share only the model,
        // never the host application's coordinator, store or registered objects.
        let host = try XCTUnwrap(AXDataStore.sharedInstance()?.managedObjectContext)
        let model = try XCTUnwrap(host.persistentStoreCoordinator?.managedObjectModel)
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    func testContextsKeepSavedDataInIndependentMemoryStores() throws {
        let source = try makeContext()
        let other = try makeContext()
        let first = try XCTUnwrap(source.persistentStoreCoordinator)
        let second = try XCTUnwrap(other.persistentStoreCoordinator)
        XCTAssertTrue(first.managedObjectModel === second.managedObjectModel)
        XCTAssertFalse(first === second)
        for coordinator in [first, second] {
            XCTAssertEqual(coordinator.persistentStores.map(\.type), [NSInMemoryStoreType])
        }

        _ = try BackupCodec(context: source).decode(project(), entity: "Project")
        try source.save()
        source.reset()
        let request = NSFetchRequest<Project>(entityName: "Project")
        XCTAssertEqual(try source.fetch(request).map(\.name), ["Testprojekt"])
        XCTAssertEqual(try other.count(for: request), 0)
    }

    private func project() -> [String: Any] {
        ["id": "project-1", "name": "Testprojekt", "code": "T", "projectDescription": "",
         "colourAsHex": "#123456", "basicProject": false, "active": true,
         "defaultProject": false, "filterActive": true, "partialFilterActive": false,
         "roundingBehaviour": 0, "timeUnit": 1]
    }

    private func pause() -> [String: Any] {
        ["id": "pause-1", "startTime": "2025-03-30T01:30:00+01:00",
         "startTimeZone": "Europe/Berlin", "endTime": "2025-03-30T03:30:00+02:00",
         "endTimeZone": "Europe/Berlin"]
    }

    private func entry() -> [String: Any] {
        ["id": "entry-1", "checkInTime": "2025-03-30T00:30:00+01:00",
         "checkInTimeZone": "Europe/Berlin", "checkOutTime": "2025-03-30T04:30:00+02:00",
         "checkOutTimeZone": "Europe/Berlin", "comment": "Test", "hourlyWage": 125.75,
         "project": project(), "pauses": [pause()]]
    }

    private func temporaryStoreURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("aXTimes.sqlite")
    }

    private func openTemporaryStore(at url: URL, model: NSManagedObjectModel) throws -> NSPersistentContainer {
        let container = try AXDataStore.openStore(at: url, model: model, allowCreation: true)
        // XCTest runs teardown blocks in reverse order. Close SQLite before removing its directory.
        let coordinator = container.persistentStoreCoordinator
        addTeardownBlock {
            for store in coordinator.persistentStores {
                try coordinator.remove(store)
            }
        }
        return container
    }

    @MainActor
    private func editingStore() throws -> AXDataStore {
        let model = try XCTUnwrap(AXDataStore.sharedInstance()?.managedObjectContext.persistentStoreCoordinator?.managedObjectModel)
        let container = try openTemporaryStore(at: temporaryStoreURL(), model: model)
        return try XCTUnwrap(AXDataStore(container: container))
    }

    @MainActor
    func testCancelledEditAndDeleteLeaveStoredProjectUntouched() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let draft = try XCTUnwrap(store.editingContext())
        XCTAssertEqual(draft.concurrencyType, .mainQueueConcurrencyType)
        XCTAssertTrue(draft.parent === context)
        _ = try BackupCodec(context: draft).decode(project(), entity: "Project")
        XCTAssertEqual(store.commitEdit(draft, afterSave: nil), .saved)
        XCTAssertFalse(context.hasChanges)
        context.reset()
        let request = NSFetchRequest<Project>(entityName: "Project")
        let original = try XCTUnwrap(context.fetch(request).first)
        let edit = try XCTUnwrap(store.editingContext())
        let copy = try edit.existingObject(with: original.objectID)
        copy.setValue("Discard this", forKey: "name")
        edit.delete(copy)
        edit.processPendingChanges()
        edit.rollback()
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(try context.fetch(request).map(\.name), ["Testprojekt"])
        let deletion = try XCTUnwrap(store.editingContext())
        deletion.delete(try deletion.existingObject(with: original.objectID))
        XCTAssertEqual(store.commitEdit(deletion, afterSave: nil), .saved)
        context.reset()
        XCTAssertEqual(try context.count(for: request), 0)
    }

    @MainActor
    func testCommentChangesStayInDraftUntilCommitted() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let day = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        XCTAssertTrue(store.savePendingChanges())
        XCTAssertTrue(store.savePendingChanges())
        let id = day.objectID
        let request = NSFetchRequest<Comment>(entityName: "Comment")
        XCTAssertEqual(try context.fetch(request).map(\.commentText), ["Test"])
        for cancel in [true, false] {
            let draft = try XCTUnwrap(store.editingContext())
            let copy = try XCTUnwrap(draft.existingObject(with: id) as? DayEntry)
            XCTAssertTrue(AXUtility.updateComment(copy, text: "Changed"))
            draft.processPendingChanges()
            XCTAssertFalse(context.hasChanges)
            XCTAssertEqual(day.comment, "Test")
            XCTAssertEqual(try context.fetch(request).map(\.commentText), ["Test"])
            if cancel {
                draft.rollback()
            } else {
                XCTAssertEqual(store.commitEdit(draft, afterSave: nil), .saved)
            }
        }
        context.reset()
        XCTAssertEqual(try context.fetch(request).map(\.commentText), ["Changed"])
        XCTAssertEqual(try context.existingObject(with: id).value(forKey: "comment") as? String, "Changed")
    }

    @MainActor
    func testInvalidDraftRemainsEditableAndForeignContextIsRejected() throws {
        let store = try editingStore()
        let draft = try XCTUnwrap(store.editingContext())
        let row = Project(context: draft)
        row.name = "Draft"
        var completions = 0
        XCTAssertEqual(store.commitEdit(draft) { completions += 1 }, .rejected)
        XCTAssertTrue(draft.hasChanges)
        XCTAssertFalse(store.managedObjectContext.hasChanges)
        row.code = "A"
        row.projectDescription = ""
        let other = try editingStore()
        XCTAssertEqual(other.commitEdit(draft) { completions += 1 }, .rejected)
        XCTAssertEqual(completions, 0)
        XCTAssertEqual(store.commitEdit(draft) { completions += 1 }, .saved)
        XCTAssertEqual(completions, 1)
    }

    @MainActor
    func testParentFailureDefersSideEffectsUntilSingleSuccessfulRetry() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let draft = try XCTUnwrap(store.editingContext())
        _ = try BackupCodec(context: draft).decode(project(), entity: "Project")
        var completions = 0
        let observer = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextWillSave, object: context, queue: nil
        ) { notification in
            (notification.object as? NSManagedObjectContext)?.insertedObjects.first?.setValue(nil, forKey: "code")
        }
        let result = store.commitEdit(draft) { completions += 1 }
        NotificationCenter.default.removeObserver(observer)
        XCTAssertEqual(result, .pending)
        XCTAssertTrue(store.hasPendingSaveFailure)
        XCTAssertEqual(completions, 0)
        let another = try XCTUnwrap(store.editingContext())
        XCTAssertEqual(store.commitEdit(another) { completions += 10 }, .rejected)
        let pending = try XCTUnwrap(context.insertedObjects.first)
        pending.setValue("Fixed", forKey: "code")
        XCTAssertTrue(store.savePendingChanges())
        XCTAssertTrue(store.savePendingChanges())
        XCTAssertEqual(completions, 1)
        context.reset()
        XCTAssertEqual(try context.fetch(NSFetchRequest<Project>(entityName: "Project")).map(\.code), ["Fixed"])
    }

    @MainActor
    func testAutosaveFailureKeepsEditsAndRetriesWithoutDuplicates() throws {
        let url = try temporaryStoreURL()
        let model = try XCTUnwrap(AXDataStore.sharedInstance()?.managedObjectContext.persistentStoreCoordinator?.managedObjectModel)
        let container = try openTemporaryStore(at: url, model: model)
        let store = try XCTUnwrap(AXDataStore(container: container))
        let context = container.viewContext
        let existing = Project(context: context)
        existing.name = "Original"
        existing.code = "A"
        existing.projectDescription = ""
        context.processPendingChanges()
        XCTAssertFalse(context.hasChanges)
        let identity = existing.objectID

        existing.name = "Edited"
        let incomplete = Project(context: context)
        incomplete.name = "New"
        context.processPendingChanges()
        XCTAssertTrue(store.hasPendingSaveFailure)
        XCTAssertTrue(context.hasChanges)
        XCTAssertFalse(store.savePendingChanges())
        let reader = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        reader.persistentStoreCoordinator = container.persistentStoreCoordinator
        let request = NSFetchRequest<Project>(entityName: "Project")
        XCTAssertEqual(try reader.fetch(request).map(\.name), ["Original"])
        XCTAssertEqual(existing.name, "Edited")

        incomplete.code = "B"
        incomplete.projectDescription = ""
        XCTAssertTrue(store.savePendingChanges())
        XCTAssertFalse(store.hasPendingSaveFailure)
        XCTAssertFalse(context.hasChanges)
        reader.reset()
        let rows = try reader.fetch(request)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first { $0.objectID == identity }?.name, "Edited")
        XCTAssertEqual(rows.filter { $0.name == "New" }.count, 1)
    }

    @MainActor
    func testReadFailureReportsMissingObjectWithoutCreatingReplacement() throws {
        let model = try XCTUnwrap(AXDataStore.sharedInstance()?.managedObjectContext.persistentStoreCoordinator?.managedObjectModel)
        let container = try openTemporaryStore(at: temporaryStoreURL(), model: model)
        let store = try XCTUnwrap(AXDataStore(container: container))
        let context = container.viewContext
        let project = Project(context: context)
        project.name = "Temporary"
        project.code = "T"
        project.projectDescription = ""
        XCTAssertTrue(store.savePendingChanges())
        let id = project.objectID
        context.delete(project)
        XCTAssertTrue(store.savePendingChanges())
        context.reset()
        let child = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        let failure = expectation(forNotification: Notification.Name("AXStoreReadFailed"), object: store)
        XCTAssertNil(store.fetchObjectWithManagedObjectID(withChildContext: id, andContext: child))
        wait(for: [failure], timeout: 1)
        XCTAssertFalse(context.hasChanges)
        XCTAssertFalse(child.hasChanges)
        XCTAssertEqual(try context.count(for: NSFetchRequest<Project>(entityName: "Project")), 0)
    }

    func testStoreRejectsInvalidSQLiteAndEachOrphanWithoutChangingBytes() throws {
        let model = try XCTUnwrap(AXDataStore.sharedInstance()?.managedObjectContext.persistentStoreCoordinator?.managedObjectModel)
        for suffix in ["", "-wal", "-shm", "-journal"] {
            let url = try temporaryStoreURL()
            let file = URL(fileURLWithPath: url.path + suffix)
            let original = Data("invalid store, do not overwrite".utf8)
            try original.write(to: file)
            for allowCreation in [false, true] {
                XCTAssertThrowsError(try AXDataStore.openStore(at: url, model: model, allowCreation: allowCreation))
                XCTAssertEqual(try Data(contentsOf: file), original)
                if !suffix.isEmpty { XCTAssertFalse(FileManager.default.fileExists(atPath: url.path)) }
            }
        }
    }

    func testStoreRejectsForeignDraftAndKeepsImportedMetadata() throws {
        let store = try editingStore()
        let other = try editingStore()
        let draft = try XCTUnwrap(other.editingContext())
        _ = try BackupCodec(context: draft).decode(project(), entity: "Project")
        XCTAssertEqual(store.commitEdit(draft, afterSave: nil), .rejected)
        XCTAssertTrue(draft.hasChanges)
        XCTAssertEqual(store.getCountForAllManagedObjects(for: Project.self), 0)

        let context = try XCTUnwrap(store.managedObjectContext)
        let creation = Date(timeIntervalSince1970: 1_600_000_000) as NSDate
        let modification = Date(timeIntervalSince1970: 1_700_000_000) as NSDate
        store.restoringData = true
        store.preservingImportedMetadata = true
        defer {
            store.preservingImportedMetadata = false
            store.restoringData = false
        }
        let item = try XCTUnwrap(BackupCodec(context: context).decode(project(), entity: "Project") as? Project)
        item.creationDate = creation
        item.lastModifiedDate = modification
        context.processPendingChanges()
        XCTAssertTrue(context.hasChanges)
        XCTAssertFalse(store.savePendingChanges())
        try context.save()
        context.reset()
        let saved = try XCTUnwrap(context.fetch(Project.fetchRequest()).first)
        XCTAssertEqual(saved.identifier, "project-1")
        XCTAssertEqual(saved.creationDate, creation)
        XCTAssertEqual(saved.lastModifiedDate, modification)
        XCTAssertFalse(context.hasChanges)
    }

    func testStoreDayTypesScheduleAndCommentsAcrossYearBoundary() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let calendar = Calendar.defaultCalendar(isStatic: true)
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 29, hour: 12)))
        let january = try XCTUnwrap(start.add(days: 3))
        context.newDayTypeEntity(forTargetDate: start).setVacation()
        context.newDayTypeEntity(forTargetDate: january).setHoliday()
        _ = context.newWorkingWeekSettingEntity(withValidUntilDate: january)
        let first = context.newCommentEntity(withComment: "Recent")
        let older = context.newCommentEntity(withComment: "Older")
        older.lastUsedDate = Date(timeIntervalSince1970: 1_000_000_000) as NSDate
        older.usage = 10
        XCTAssertTrue(store.savePendingChanges())
        XCTAssertEqual(store.getListDayTypes(forTime: .week, andDate: start, withType: .notSpecified)?.count, 2)
        XCTAssertEqual(store.getListDayTypes(forTime: .month, andDate: start, withType: .vacationDay)?.count, 1)
        XCTAssertEqual(store.getListDayTypes(forTime: .year, andDate: january, withType: .holiday)?.count, 1)
        var failed = false
        XCTAssertEqual(store.getLatestWorkingWeekSetting(for: start, readFailed: &failed)?.validUntil, january as NSDate)
        XCTAssertFalse(failed)
        XCTAssertEqual(store.getCommentsAll(withLimit: 1, withOffset: 1), [older])
        XCTAssertEqual(store.getCommentsFrequent(withLimit: 10, withOffset: 0), [first])
        XCTAssertEqual(store.getCountCommentsFrequent(), 1)
    }

    func testCoreDataResolvesAllEntityNamesToSwiftClasses() throws {
        let context = try makeContext()
        let model = try XCTUnwrap(context.persistentStoreCoordinator?.managedObjectModel)
        let classes: [String: NSManagedObject.Type] = [
            "Comment": Comment.self, "Customer": Customer.self, "DayEntry": DayEntry.self,
            "DayType": DayType.self, "DefaultPauseSetting": DefaultPauseSetting.self,
            "Pause": Pause.self, "Project": Project.self, "WorkingWeekSetting": WorkingWeekSetting.self
        ]
        XCTAssertEqual(Set(model.entitiesByName.keys), Set(classes.keys))
        for (name, expected) in classes {
            let entity = try XCTUnwrap(model.entitiesByName[name])
            XCTAssertEqual(entity.managedObjectClassName, name)
            XCTAssertTrue(NSClassFromString(name) === expected, name)
            let object = NSEntityDescription.insertNewObject(forEntityName: name, into: context)
            XCTAssertTrue(object.isKind(of: expected), name)
        }
    }

    func testSQLiteReloadKeepsCustomerProjectEntryAndPauseLinks() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let customer = Customer(context: context)
        customer.displayName = "Testkunde"
        let day = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let project = try XCTUnwrap(day.project)
        project.customer = customer
        let pause = try XCTUnwrap(day.sortedPauses.first)
        XCTAssertTrue(store.savePendingChanges())
        let ids = [customer.objectID, project.objectID, day.objectID, pause.objectID]
        XCTAssertFalse(ids.contains { $0.isTemporaryID })
        context.reset()

        let saved = try XCTUnwrap(context.existingObject(with: ids[2]) as? DayEntry)
        let savedProject = try XCTUnwrap(saved.project)
        let savedCustomer = try XCTUnwrap(savedProject.customer)
        let savedPause = try XCTUnwrap(saved.sortedPauses.first)
        XCTAssertEqual([savedCustomer.objectID, savedProject.objectID, saved.objectID, savedPause.objectID], ids)
        XCTAssertTrue(savedCustomer.projects?.contains(savedProject) == true)
        XCTAssertTrue(savedPause.dayentry === saved)
        XCTAssertFalse(context.hasChanges)
    }

    func testContainerReopensLegacySQLiteWithoutChangingBackup() throws {
        let url = try temporaryStoreURL()
        let model = try XCTUnwrap(AXDataStore.sharedInstance()?.managedObjectContext.persistentStoreCoordinator?.managedObjectModel)
        // Write with the coordinator used by build 166, then open with the new container.
        let legacy = NSPersistentStoreCoordinator(managedObjectModel: model)
        let store = try legacy.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: url)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = legacy
        let codec = BackupCodec(context: context)
        let saved = try codec.decode(entry(), entity: "DayEntry")
        try context.save()
        let identity = saved.objectID.uriRepresentation()
        let expected = try JSONSerialization.data(withJSONObject: codec.encodeEntities(), options: .sortedKeys)
        context.reset()
        try legacy.remove(store)

        for _ in 0..<2 {
            let container = try AXDataStore.openStore(at: url, model: model, allowCreation: false)
            let coordinator = container.persistentStoreCoordinator
            XCTAssertEqual(coordinator.persistentStores.count, 1)
            let reopened = try XCTUnwrap(coordinator.persistentStores.first)
            XCTAssertEqual(reopened.url?.resolvingSymlinksInPath(), url.resolvingSymlinksInPath())
            let view = container.viewContext
            let rows = try view.fetch(NSFetchRequest<DayEntry>(entityName: "DayEntry"))
            XCTAssertEqual(rows.map { $0.objectID.uriRepresentation() }, [identity])
            let payload = try BackupCodec(context: view).encodeEntities()
            let actual = try JSONSerialization.data(withJSONObject: payload, options: .sortedKeys)
            XCTAssertEqual(actual, expected)
            XCTAssertEqual((payload["pauses"] as? [[String: Any]])?.first?["id"] as? String, "pause-1")
            XCTAssertEqual((payload["projects"] as? [[String: Any]])?.first?["id"] as? String, "project-1")
            XCTAssertFalse(view.hasChanges)
            view.reset()
            try coordinator.remove(reopened)
        }
    }

    func testRepeatedSQLiteRestorePreservesProjectsPausesAndTimes() throws {
        let source = try makeContext()
        let codec = BackupCodec(context: source)
        var basic = project()
        basic["id"] = "basic"
        basic["name"] = GlobalConstants.basicGlobalProjectName
        basic["basicProject"] = true
        _ = try codec.decode(basic, entity: "Project")
        _ = try codec.decode(entry(), entity: "DayEntry")
        try source.save()
        let backup = try codec.encodeEntities()
        let model = try XCTUnwrap(source.persistentStoreCoordinator?.managedObjectModel)
        let url = try temporaryStoreURL()
        let service = DataSharingController(settingsManager: SettingsManager())
        for firstOpen in [true, false] {
            let container = try AXDataStore.openStore(at: url, model: model, allowCreation: firstOpen)
            let context = container.viewContext
            try service.restoreEntities(backup, into: context)
            context.reset()
            let restored = try BackupCodec(context: context).encodeEntities()
            for (key, _) in BackupCodec.entityKeys {
                func json(_ data: [String: Any]) throws -> Data {
                    let objects = try XCTUnwrap(data[key] as? [[String: Any]])
                    let sorted = objects.sorted { ($0["id"] as? String ?? "") < ($1["id"] as? String ?? "") }
                    return try JSONSerialization.data(withJSONObject: sorted, options: .sortedKeys)
                }
                XCTAssertEqual(try json(backup), try json(restored), key)
            }
            XCTAssertEqual(context.basicProjectCount, 1)
            context.reset()
            let coordinator = container.persistentStoreCoordinator
            try coordinator.remove(XCTUnwrap(coordinator.persistentStores.first))
        }
    }

    func testMissingStoreAndOrphanedJournalDoNotCreateReplacement() throws {
        let url = try temporaryStoreURL()
        let model = try XCTUnwrap(AXDataStore.sharedInstance()?.managedObjectContext.persistentStoreCoordinator?.managedObjectModel)
        XCTAssertThrowsError(try AXDataStore.openStore(at: url, model: model, allowCreation: false))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        let journal = URL(fileURLWithPath: url.path + "-wal")
        let bytes = Data("preserve".utf8)
        try bytes.write(to: journal)
        XCTAssertThrowsError(try AXDataStore.openStore(at: url, model: model, allowCreation: true))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try Data(contentsOf: journal), bytes)
    }

    func testNewStoreCanOpenButEmptyFileIsNotReinitialized() throws {
        let url = try temporaryStoreURL()
        let model = try XCTUnwrap(AXDataStore.sharedInstance()?.managedObjectContext.persistentStoreCoordinator?.managedObjectModel)
        let container = try openTemporaryStore(at: url, model: model)
        XCTAssertEqual(container.persistentStoreCoordinator.persistentStores.count, 1)
        let empty = try temporaryStoreURL()
        try Data().write(to: empty)
        XCTAssertThrowsError(try AXDataStore.openStore(at: empty, model: model, allowCreation: true))
        XCTAssertTrue(try Data(contentsOf: empty).isEmpty)
    }

    func testBackupRejectsDisconnectedStore() throws {
        let context = try makeContext()
        let coordinator = try XCTUnwrap(context.persistentStoreCoordinator)
        try coordinator.remove(XCTUnwrap(coordinator.persistentStores.first))
        XCTAssertThrowsError(try BackupCodec(context: context).encodeEntities())
    }

    func testRestoreRejectsPendingEditsWithoutRollingThemBack() throws {
        let parent = try makeContext()
        let project = try BackupCodec(context: parent).decode(project(), entity: "Project")
        try parent.save()
        let child = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        child.parent = parent
        child.delete(try child.existingObject(with: project.objectID))
        project.setValue("Unsaved edit", forKey: "name")
        XCTAssertThrowsError(try DataSharingController.commitRestore(child))
        XCTAssertTrue(parent.hasChanges)
        XCTAssertFalse(project.isDeleted)
        XCTAssertEqual(project.value(forKey: "name") as? String, "Unsaved edit")
    }

    func testFailedParentSaveCannotPersistRejectedReplacement() throws {
        let parent = try makeContext()
        let original = try BackupCodec(context: parent).decode(project(), entity: "Project")
        try parent.save()
        let id = original.objectID
        let child = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        child.parent = parent
        child.delete(try child.existingObject(with: id))
        let replacement = try BackupCodec(context: child).decode(project(), entity: "Project")
        replacement.setValue("Replacement", forKey: "name")
        // Inject a validation failure only when the parent attempts its final save.
        let observer = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextWillSave, object: parent, queue: nil
        ) { notification in
            let context = notification.object as? NSManagedObjectContext
            context?.insertedObjects.first?.setValue(nil, forKey: "code")
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        XCTAssertThrowsError(try DataSharingController.commitRestore(child)) { error in
            XCTAssertEqual((error as NSError).code, NSValidationMissingMandatoryPropertyError)
        }
        XCTAssertFalse(parent.hasChanges)
        XCTAssertFalse(AXDataStore.sharedInstance().preservingImportedMetadata)
        try parent.save()
        parent.reset()
        let projects = try parent.fetch(NSFetchRequest<Project>(entityName: "Project"))
        XCTAssertEqual(projects.map { $0.objectID }, [id])
        XCTAssertEqual(projects.first?.name, "Testprojekt")
    }

    func testBackupCodecPreservesRelationshipsAndValues() throws {
        let context = try makeContext()
        let codec = BackupCodec(context: context)
        let day = try codec.decode(entry(), entity: "DayEntry")
        let project = try codec.decode(project(), entity: "Project")
        let pause = try codec.decode(pause(), entity: "Pause")
        XCTAssertEqual((day.value(forKey: "project") as? NSManagedObject)?.objectID, project.objectID)
        XCTAssertEqual((pause.value(forKey: "dayentry") as? NSManagedObject)?.objectID, day.objectID)
        XCTAssertEqual(try context.count(for: NSFetchRequest<NSFetchRequestResult>(entityName: "Project")), 1)
        try context.save()
        let encoded = try codec.encode(day)
        XCTAssertEqual(encoded["comment"] as? String, "Test")
        XCTAssertEqual((encoded["hourlyWage"] as? NSNumber)?.doubleValue, 125.75)
        XCTAssertEqual((encoded["project"] as? [String: Any])?["id"] as? String, "project-1")
        XCTAssertEqual(((encoded["pauses"] as? [[String: Any]])?.first)?["id"] as? String, "pause-1")
        let formatter = ISO8601DateFormatter()
        let start = try XCTUnwrap(formatter.date(from: entry()["checkInTime"] as! String))
        let end = try XCTUnwrap(formatter.date(from: entry()["checkOutTime"] as! String))
        XCTAssertEqual(end.timeIntervalSince(start), 3 * 60 * 60)
        XCTAssertEqual(day.value(forKey: "checkInTime") as? Date, start)
        XCTAssertEqual(day.value(forKey: "checkOutTime") as? Date, end)
        let encodedStart = try XCTUnwrap(encoded["checkInTime"] as? String)
        XCTAssertEqual(formatter.date(from: encodedStart), start)
    }

    func testBackupCodecRejectsInvalidDate() throws {
        let codec = BackupCodec(context: try makeContext())
        var invalid = entry()
        invalid["checkInTime"] = "not-a-date"
        XCTAssertThrowsError(try codec.decode(invalid, entity: "DayEntry"))
    }

    func testBackupCodecRoundTripIntoIndependentStore() throws {
        let sourceContext = try makeContext()
        let sourceCodec = BackupCodec(context: sourceContext)
        let original = try sourceCodec.decode(entry(), entity: "DayEntry")
        try sourceContext.save()
        let encoded = try sourceCodec.encode(original)

        let destinationContext = try makeContext()
        _ = try BackupCodec(context: destinationContext).decode(encoded, entity: "DayEntry")
        try destinationContext.save()
        destinationContext.reset()
        let entries = try destinationContext.fetch(NSFetchRequest<DayEntry>(entityName: "DayEntry"))
        XCTAssertEqual(entries.count, 1)
        let restored = try XCTUnwrap(entries.first)
        XCTAssertEqual(restored.value(forKey: "identifier") as? String, "entry-1")
        XCTAssertEqual(restored.value(forKey: "comment") as? String, "Test")
        XCTAssertEqual(restored.value(forKey: "checkInTime") as? Date, original.value(forKey: "checkInTime") as? Date)
        XCTAssertEqual(restored.value(forKey: "checkOutTime") as? Date, original.value(forKey: "checkOutTime") as? Date)
        let restoredProject = try XCTUnwrap(restored.value(forKey: "project") as? NSManagedObject)
        XCTAssertEqual(restoredProject.value(forKey: "identifier") as? String, "project-1")
        let restoredPauses = try XCTUnwrap(restored.value(forKey: "pauses") as? Set<NSManagedObject>)
        XCTAssertEqual(restoredPauses.count, 1)
        XCTAssertEqual(restoredPauses.first?.value(forKey: "identifier") as? String, "pause-1")
    }

    func testBackupCodecRejectsInvalidRelationship() throws {
        let codec = BackupCodec(context: try makeContext())
        var invalid = entry()
        invalid["pauses"] = "not-a-list"
        XCTAssertThrowsError(try codec.decode(invalid, entity: "DayEntry"))
    }

    func testBackupCodecKeepsDistinctProjectsDistinct() throws {
        let context = try makeContext()
        let codec = BackupCodec(context: context)
        var other = project()
        other["id"] = "project-2"
        _ = try codec.decode(project(), entity: "Project")
        _ = try codec.decode(other, entity: "Project")
        XCTAssertEqual(try context.count(for: NSFetchRequest<NSFetchRequestResult>(entityName: "Project")), 2)
    }

    func testRejectedBackupDoesNotAlterExistingStore() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Backup restore tests run only in the dedicated simulator")
        #else
        let store = try XCTUnwrap(AXDataStore.sharedInstance())
        let context = try XCTUnwrap(store.managedObjectContext)
        let entityNames = ["Pause", "DayEntry", "Project", "Customer", "DefaultPauseSetting", "WorkingWeekSetting", "DayType", "Comment"]
        func identifiers() throws -> [String: Set<NSManagedObjectID>] {
            var result: [String: Set<NSManagedObjectID>] = [:]
            for entity in entityNames {
                let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                result[entity] = Set(try context.fetch(request).map { $0.objectID })
            }
            return result
        }
        let before = try identifiers()
        let hadChanges = context.hasChanges
        let settings = SettingsManager()
        let previousHours = settings.hoursPerDay
        var basic = project()
        basic["basicProject"] = true
        basic["name"] = GlobalConstants.basicGlobalProjectName
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        var invalidDate = entry()
        invalidDate["checkInTime"] = "not-a-date"
        var missingProject = entry()
        missingProject["project"] = NSNull()
        missingProject["pauses"] = [[String: Any]]()
        for (index, badEntry) in [invalidDate, missingProject].enumerated() {
            let payload: [String: Any] = ["settings": ["settings_hoursperday": 1],
                "dayEntries": [badEntry], "projects": [basic], "pauses": [], "customers": [],
                "defaultPauseSettings": [], "workingWeekSettings": [], "dayTypes": []]
            let document: [String: Any] = [
                "kAXSourceApplicationNameKey": try XCTUnwrap(info["CFBundleDisplayName"] as? String),
                "kAXSourceApplicationIdentifierKey": try XCTUnwrap(info["CFBundleIdentifier"] as? String),
                "kAXPayloadKey": payload]
            try JSONSerialization.data(withJSONObject: document).write(to: url)
            XCTAssertThrowsError(try DataSharingController(settingsManager: settings).restoreFromBackup(withBackupFileURL: url)) { error in
                if index == 0 {
                    XCTAssertTrue(error is CodecError, "The invalid date must be rejected during import")
                } else {
                    let validationError = error as NSError
                    XCTAssertEqual(validationError.domain, NSCocoaErrorDomain)
                    XCTAssertTrue([NSValidationMissingMandatoryPropertyError, NSValidationMultipleErrorsError].contains(validationError.code),
                                  "A missing project must fail Core Data validation")
                }
            }
            XCTAssertEqual(try identifiers(), before)
            XCTAssertEqual(context.hasChanges, hadChanges)
            XCTAssertEqual(settings.hoursPerDay, previousHours)
        }
        #endif
    }

    func testCSVExportEscapesProjectNamesAndQuotes() throws {
        let values = ["simple", "A; B, C", "Quote \"inside\""]
        let csv = CSVText(separator: ";", lineBreak: "\n", table: [values.escaped()], isUseBom: false)
        XCTAssertEqual(csv.value(), "\"simple\";\"A; B, C\";\"Quote \"\"inside\"\"\"\n")

        let context = try makeContext()
        let codec = BackupCodec(context: context)
        var data = project()
        data["name"] = "Alpha; \"Beta\", GmbH"
        let item = try XCTUnwrap(codec.decode(data, entity: "Project") as? Project)
        let settings = SettingsManager()
        let originalSeparator = settings.exportDecimalSeparator
        defer { settings.exportDecimalSeparator = originalSeparator }
        for decimalSeparator in [",", "."] {
            settings.exportDecimalSeparator = decimalSeparator
            let result = try ProjectExport(projects: [item], settingsManager: settings).data()
            let text = try XCTUnwrap(String(data: result, encoding: .utf8))
            XCTAssertTrue(text.contains("\"Alpha; \"\"Beta\"\", GmbH\""), "Project name must occupy one CSV field")
        }
    }

    func testLegacyHexColorsPreserveRGBAndAlpha() {
        XCTAssertEqual("#123456".color.hex, "#123456")
        XCTAssertEqual("#12345680".color.hex, "#123456")
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        XCTAssertTrue("#12345680".color.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        XCTAssertEqual(alpha, 128.0 / 255.0, accuracy: 0.0001)
    }

    func testDayTypeChooserOffersAllTypesAndCancel() {
        let options = DayTypeChooser.options
        XCTAssertEqual(options.map { $0.type.rawValue }, [
            DayTypus.noSelectionIsWork.rawValue,
            DayTypus.vacationDay.rawValue,
            DayTypus.sickDay.rawValue,
            DayTypus.holiday.rawValue,
            DayTypus.notAWorkingDay.rawValue
        ])
        var selected: [Int] = []
        let chooser = DayTypeChooserViewController { selected.append(Int($0.rawValue)) }
        chooser.loadViewIfNeeded()
        XCTAssertEqual(chooser.optionButtons.count, options.count)
        for (button, option) in zip(chooser.optionButtons, options) {
            XCTAssertEqual(button.configuration?.title, option.title)
            XCTAssertNotNil(button.configuration?.image)
            XCTAssertEqual(button.configuration?.baseForegroundColor, option.color)
            button.sendActions(for: .touchUpInside)
        }
        XCTAssertEqual(selected, options.map { Int($0.type.rawValue) })
        chooser.cancelButton.sendActions(for: .touchUpInside)
        XCTAssertEqual(selected.count, options.count)
    }
    // Runs only against the dedicated simulator's app container, never the user's backup.
    func testDayTypeSelectionPersistsForOneAndMultipleDays() throws {
        let store = AXDataStore.sharedInstance()!
        let context = store.managedObjectContext!
        let calendar = Calendar.current
        let dates = try (1...4).map { day in
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2157, month: 3, day: day, hour: 12)))
        }
        for date in dates {
            guard store.getDayType(forCalendarDay: date) == nil else {
                throw XCTSkip("Test dates are already in use; existing data must remain untouched")
            }
        }
        defer {
            for date in dates {
                if let created = store.getDayType(forCalendarDay: date) { context.delete(created) }
            }
            try? context.save()
        }

        let single = DayTypeChooserViewController { type in
            AXUtility.dayTypeChanged(with: type.rawValue, with: dates[0])
        }
        single.loadViewIfNeeded()
        single.optionButtons[1].sendActions(for: .touchUpInside)
        context.processPendingChanges()
        XCTAssertEqual(store.getDayType(forCalendarDay: dates[0])?.isVacation, true)

        let multiple = DayTypeChooserViewController { type in
            AXUtility.dayTypeArrayChanged(type.rawValue, withDateArray: NSMutableArray(array: [dates[1], dates[2]]))
        }
        multiple.loadViewIfNeeded()
        multiple.optionButtons[3].sendActions(for: .touchUpInside)
        context.processPendingChanges()
        XCTAssertEqual(store.getDayType(forCalendarDay: dates[1])?.isHoliday, true)
        XCTAssertEqual(store.getDayType(forCalendarDay: dates[2])?.isHoliday, true)

        let cancelled = DayTypeChooserViewController { type in
            AXUtility.dayTypeChanged(with: type.rawValue, with: dates[3])
        }
        cancelled.loadViewIfNeeded()
        cancelled.cancelButton.sendActions(for: .touchUpInside)
        context.processPendingChanges()
        XCTAssertNil(store.getDayType(forCalendarDay: dates[3]))

        // Reload from SQLite rather than reading the existing managed objects.
        if context.hasChanges { try context.save() }
        context.reset()
        XCTAssertEqual(store.getDayType(forCalendarDay: dates[0])?.isVacation, true)
        XCTAssertEqual(store.getDayType(forCalendarDay: dates[1])?.isHoliday, true)
        XCTAssertEqual(store.getDayType(forCalendarDay: dates[2])?.isHoliday, true)
        XCTAssertNil(store.getDayType(forCalendarDay: dates[3]))
    }

    @MainActor
    func testLegacyImportVisibilityTracksAppAvailability() {
        let controller = DataManagementTableViewController(style: .grouped)
        controller.canImportLegacyData = { false }
        XCTAssertEqual(controller.numberOfSections(in: controller.tableView), 2)
        controller.canImportLegacyData = { true }
        XCTAssertEqual(controller.numberOfSections(in: controller.tableView), 3)
    }

    func testBackupRestoreOpensSingleDocumentPicker() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Document picker test runs only in the simulator")
        #else
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousKeyWindow = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        let controller = DataManagementTableViewController(style: .grouped)
        controller.canImportLegacyData = { false }
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer {
            controller.dismiss(animated: false)
            window.isHidden = true
            previousKeyWindow?.makeKeyAndVisible()
        }
        controller.loadViewIfNeeded()
        controller.tableView(controller.tableView, didSelectRowAt: IndexPath(row: 0, section: 1))
        let presented = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            controller.presentedViewController is UINavigationController
        }, object: nil)
        wait(for: [presented], timeout: 5)
        let navigation = try XCTUnwrap(controller.presentedViewController as? UINavigationController)
        let picker = try XCTUnwrap(navigation.viewControllers.first as? UIDocumentPickerViewController)
        XCTAssertFalse(picker.allowsMultipleSelection)
        XCTAssertTrue(picker.delegate === controller)
        XCTAssertTrue(UTType.json.conforms(to: .text), "JSON backups must remain selectable as text")
        #endif
    }

    func testColorAndProductsViewsFillTheirContainer() throws {
        let color = ColorPickerViewController()
        color.viewModel = EmptyColorPickerModel()
        color.loadViewIfNeeded()
        let colorTable = try XCTUnwrap(color.view.subviews.first { $0 is UITableView })
        let products = ProductsViewController()
        products.loadViewIfNeeded()

        for size in [CGSize(width: 390, height: 700), CGSize(width: 700, height: 390)] {
            for (controller, subviews) in [
                (color as UIViewController, [colorTable]),
                (products as UIViewController, [products.tableView, products.activityIndicator] as [UIView])
            ] {
                controller.view.frame = CGRect(origin: .zero, size: size)
                controller.view.setNeedsLayout()
                controller.view.layoutIfNeeded()
                for subview in subviews {
                    XCTAssertEqual(subview.frame, controller.view.bounds)
                }
            }
        }
    }

    @MainActor
    func testEntrySwipeRejectsReplacedRow() throws {
        let context = try makeContext()
        let entity = try XCTUnwrap(NSEntityDescription.entity(forEntityName: "DayEntry", in: context))
        let list = AXDayEntriesListViewController()
        list.date = Date()
        list.entries = []
        list.loadViewIfNeeded()
        let table = try XCTUnwrap(list.view.subviews.first { $0 is UITableView } as? UITableView)
        let delegate = try XCTUnwrap(table.delegate)
        let row = IndexPath(row: 0, section: 1)
        XCTAssertNil(delegate.tableView?(table, trailingSwipeActionsConfigurationForRowAt: row) ?? nil)
        list.entries = [DayEntry(entity: entity, insertInto: context)]
        let header = IndexPath(row: 0, section: 0)
        XCTAssertNil(delegate.tableView?(table, trailingSwipeActionsConfigurationForRowAt: header) ?? nil)
        XCTAssertNil(delegate.tableView?(table, contextMenuConfigurationForRowAt: header, point: .zero) ?? nil)
        XCTAssertNotNil(delegate.tableView?(table, contextMenuConfigurationForRowAt: row, point: .zero) ?? nil)
        let swipe = try XCTUnwrap(delegate.tableView?(table, trailingSwipeActionsConfigurationForRowAt: row) ?? nil)
        XCTAssertFalse(swipe.performsFirstActionWithFullSwipe)
        let action = try XCTUnwrap(swipe.actions.first)
        XCTAssertEqual(action.style, .destructive)
        let replacement = DayEntry(entity: entity, insertInto: context)
        list.entries = [replacement]
        var result: Bool?
        action.handler(action, table) { result = $0 }
        XCTAssertEqual(result, false)
        XCTAssertTrue(list.entries?.first === replacement)
    }

    func testDayEntriesAndProjectSummaryFillTheirContainer() throws {
        let dayEntries = AXDayEntriesListViewController()
        dayEntries.date = Date()
        dayEntries.entries = []
        let controllers: [UIViewController] = [dayEntries, AXProjectsSummaryViewController()]
        for controller in controllers {
            controller.loadViewIfNeeded()
            let table = try XCTUnwrap(controller.view.subviews.first { $0 is UITableView })
            for size in [CGSize(width: 390, height: 700), CGSize(width: 700, height: 390)] {
                controller.view.frame = CGRect(origin: .zero, size: size)
                controller.view.setNeedsLayout()
                controller.view.layoutIfNeeded()
                XCTAssertEqual(table.frame, controller.view.bounds)
            }
        }
    }

    func testOverviewCalendarKeepsItsLayoutAndAdjustableHeight() throws {
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = SelectedDateViewModel(date: Date())
        overview.loadViewIfNeeded()
        let menu = try XCTUnwrap(overview.value(forKey: "calendarMenuView") as? UIView)
        let calendar = try XCTUnwrap(overview.value(forKey: "calendarContentView") as? UIView)
        let container = try XCTUnwrap(overview.value(forKey: "containerView") as? UIView)
        let height = try XCTUnwrap(overview.value(forKey: "calendarContentViewHeightConstraint") as? NSLayoutConstraint)
        for size in [CGSize(width: 390, height: 800), CGSize(width: 700, height: 500)] {
            overview.view.frame = CGRect(origin: .zero, size: size)
            for calendarHeight in [240.0, 300.0] {
                height.constant = calendarHeight
                overview.view.setNeedsLayout()
                overview.view.layoutIfNeeded()
                XCTAssertEqual(menu.frame.height, 50, accuracy: 0.5)
                XCTAssertEqual(calendar.frame.height, calendarHeight, accuracy: 0.5)
                XCTAssertEqual(calendar.frame.minY, menu.frame.maxY, accuracy: 0.5)
                XCTAssertEqual(container.frame.minY, calendar.frame.maxY, accuracy: 0.5)
                XCTAssertEqual(container.frame.maxY, size.height, accuracy: 0.5)
                XCTAssertEqual(menu.frame.width, size.width, accuracy: 0.5)
                XCTAssertEqual(calendar.frame.width, size.width, accuracy: 0.5)
            }
        }
    }

    func testCalendarSelectionUpdatesTheDayListAcrossMonths() throws {
        XCTAssertTrue(Thread.isMainThread)
        let calendar = Calendar.current
        let first = try XCTUnwrap(calendar.date(from: DateComponents(year: 2157, month: 3, day: 12, hour: 12)))
        let nextMonth = try XCTUnwrap(calendar.date(from: DateComponents(year: 2157, month: 4, day: 19, hour: 12)))
        let model = SelectedDateViewModel(date: first)
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = model
        overview.loadViewIfNeeded()

        for date in [first, nextMonth, first] {
            overview.perform(NSSelectorFromString("selectDate:"), with: date)
            XCTAssertTrue(calendar.isDate(model.currentlySelectedDate, inSameDayAs: date))
            let grid = try XCTUnwrap(overview.value(forKey: "calendarContentView") as? UIView)
            XCTAssertTrue(calendar.isDate(try XCTUnwrap(grid.value(forKey: "date") as? Date), inSameDayAs: date))
            let dayList = try XCTUnwrap(overview.value(forKey: "aXDayEntriesListViewController") as? AXDayEntriesListViewController)
            XCTAssertTrue(calendar.isDate(try XCTUnwrap(dayList.date), inSameDayAs: date))
        }
    }

    @MainActor
    func testCalendarReusesOneDayListAcrossModeAndDateChanges() throws {
        let start = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2157, month: 3, day: 31, hour: 12)))
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = SelectedDateViewModel(date: start)
        overview.loadViewIfNeeded()
        overview.perform(NSSelectorFromString("selectDate:"), with: start)
        let list = try XCTUnwrap(overview.children.compactMap { $0 as? AXDayEntriesListViewController }.first)
        let container = try XCTUnwrap(list.view.superview)
        let originalConstraints = container.constraints.filter { $0.firstItem === list.view || $0.secondItem === list.view }
        XCTAssertFalse(originalConstraints.isEmpty)
        for offset in [1, 0, 7, -1] {
            let date = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: offset, to: start))
            overview.perform(NSSelectorFromString("selectDate:"), with: date)
            overview.perform(NSSelectorFromString("switchView"))
            XCTAssertEqual(overview.children.compactMap { $0 as? AXDayEntriesListViewController }, [list])
            XCTAssertTrue(list.view.superview === container)
            XCTAssertTrue(Calendar.current.isDate(try XCTUnwrap(list.date), inSameDayAs: date))
            XCTAssertEqual(container.constraints.filter { $0.firstItem === list.view || $0.secondItem === list.view }.count,
                           originalConstraints.count)
        }
    }

    func testDetailToolbarKeepsVisibleSymbolsOnWhiteInBothModes() throws {
        let overview = AXOverviewViewController()
        overview.loadViewIfNeeded()
        let nav = overview.navigationItem
        XCTAssertEqual(nav.standardAppearance?.backgroundColor, .white)
        let filter = try XCTUnwrap(nav.leftBarButtonItems?.first)
        let actions = try XCTUnwrap(nav.rightBarButtonItems)
        XCTAssertEqual(actions.count, 2)
        for _ in 0..<2 {
            for item in [filter] + actions {
                XCTAssertEqual(item.image?.renderingMode, .alwaysOriginal)
                XCTAssertFalse((item.accessibilityLabel ?? "").isEmpty)
            }
            overview.perform(NSSelectorFromString("switchView"))
        }
        let add = try XCTUnwrap(actions.first)
        overview.selectDate(Date().addingTimeInterval(86400))
        XCTAssertFalse(add.isEnabled)
        overview.selectDate(Date().addingTimeInterval(-86400))
        XCTAssertTrue(add.isEnabled)
    }

    func testCalendarWeekAndMonthSwitchKeepsSelectedDate() throws {
        XCTAssertTrue(Thread.isMainThread)
        let date = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2157, month: 3, day: 12, hour: 12)))
        let model = SelectedDateViewModel(date: date)
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = model
        overview.loadViewIfNeeded()
        let grid = try XCTUnwrap(overview.value(forKey: "calendarContentView") as? UIView)
        let height = try XCTUnwrap(overview.value(forKey: "calendarContentViewHeightConstraint") as? NSLayoutConstraint)

        XCTAssertFalse((grid.value(forKey: "weekModeEnabled") as? Bool ?? false))
        overview.perform(NSSelectorFromString("switchView"))
        XCTAssertTrue((grid.value(forKey: "weekModeEnabled") as? Bool ?? false))
        XCTAssertEqual(height.constant, 86, accuracy: 0.5)
        XCTAssertTrue(Calendar.current.isDate(model.currentlySelectedDate, inSameDayAs: date))
        overview.perform(NSSelectorFromString("switchView"))
        XCTAssertFalse((grid.value(forKey: "weekModeEnabled") as? Bool ?? false))
        XCTAssertEqual(height.constant, 300, accuracy: 0.5)
        XCTAssertTrue(Calendar.current.isDate(model.currentlySelectedDate, inSameDayAs: date))
    }

    func testCalendarMarksSelectedDay() throws {
        XCTAssertTrue(Thread.isMainThread)
        let date = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2157, month: 3, day: 12, hour: 12)))
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = SelectedDateViewModel(date: date)
        overview.loadViewIfNeeded()
        let content = try XCTUnwrap(overview.value(forKey: "calendarContentView") as? UIView)
        content.setValue(date, forKey: "date")
        let selected = AXCalendarDayCell()
        selected.owner = overview
        selected.date = date
        overview.perform(NSSelectorFromString("prepareDayView:"), with: selected)
        XCTAssertFalse(selected.squareView.isHidden)
        let another = AXCalendarDayCell()
        another.owner = overview
        another.date = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: date))
        overview.perform(NSSelectorFromString("prepareDayView:"), with: another)
        XCTAssertTrue(another.squareView.isHidden)
    }

    @MainActor
    func testWorkDaysWithScheduleChangesAndExceptions() throws {
        let model = try XCTUnwrap(AXDataStore.sharedInstance()?.managedObjectContext.persistentStoreCoordinator?.managedObjectModel)
        let container = try openTemporaryStore(at: temporaryStoreURL(), model: model)
        let store = try XCTUnwrap(AXDataStore(container: container))
        let context = container.viewContext
        let calendar = Calendar.defaultCalendar(isStatic: true)
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 2, day: 26)))
        func date(_ offset: Int) throws -> Date { try XCTUnwrap(monday.add(days: offset)) }
        let first = WorkingWeekSetting(context: context)
        first.configure(withValidUntilDate: try date(1))
        first.configure(withWorkingWeek: [1, 0, 0, 0, 0, 0, 0])
        let second = WorkingWeekSetting(context: context)
        second.configure(withValidUntilDate: try date(6))
        second.configure(withWorkingWeek: [0, 1, 1, 1, 1, 0, 0])
        func exception(_ offset: Int) throws -> DayType {
            let type = DayType(context: context)
            type.configure(withDate: try date(offset))
            return type
        }
        try exception(3).setHoliday()
        try exception(4).setVacation()
        try exception(5).setSickness()
        try exception(6).setWork()
        try exception(7).setOff()
        let entry = DayEntry(context: context)
        let project = Project(context: context)
        project.name = "Schedule"
        project.code = "S"
        project.projectDescription = ""
        entry.project = project
        entry.checkInTime = monday as NSDate
        entry.checkInTimeZone = NSTimeZone.system.identifier
        entry.checkOutTime = monday.addingTimeInterval(3600) as NSDate
        entry.checkOutTimeZone = NSTimeZone.system.identifier
        XCTAssertTrue(store.savePendingChanges())
        let calc = AXCalculation()
        let result = try XCTUnwrap(calc.targetDays(.week, date: monday, last: nil, store: store, today: date(2)))
        XCTAssertEqual(result.wholeRangeTargetDays, 3)
        XCTAssertEqual(result.limitedRangeTargetDays, 1)
        XCTAssertEqual(result.dayOffDays, 1)
        XCTAssertEqual(result.vacationDays, 1)
        XCTAssertEqual(result.sicknessDays, 1)
        XCTAssertEqual(result.pulicHolidaysDays, 1)
        let checkedOut = try XCTUnwrap(calc.targetDays(.week, date: monday, last: entry, store: store, today: monday))
        XCTAssertEqual(checkedOut.limitedRangeTargetDays, 1)
        let open = try XCTUnwrap(calc.targetDays(.week, date: monday, last: nil, store: store, today: monday))
        XCTAssertEqual(open.limitedRangeTargetDays, 0)
    }

    func testAnnualTargetIncludesMonthsWithoutEntries() {
        var year = WorkDays()
        year.include(WorkDays(full: 20, elapsed: 20, vacation: 1), hasEntries: false)
        year.include(WorkDays(full: 21, elapsed: 7, sick: 2), hasEntries: true)
        XCTAssertEqual(year.full, 41)
        XCTAssertEqual(year.elapsed, 7)
        XCTAssertEqual(year.vacation, 1)
        XCTAssertEqual(year.sick, 2)
    }

    func testOvertimePreservesFractionalHoursAndPositiveZero() {
        let calc = AXCalculation()
        XCTAssertEqual(calc.overtimeHours(targetDays: 2.5, dailyHours: 7.5, netHours: 18), -0.75)
        XCTAssertEqual(calc.overtimeHours(targetDays: nil, dailyHours: 8, netHours: -0.0).doubleValue.sign, .plus)
    }

    @MainActor
    func testFailedScheduleReadPreservesExistingDayType() throws {
        final class UnavailableSchedule: AXDataStore {
            override func getLatestWorkingWeekSetting(for date: Date,
                                                       readFailed failed: inout Bool) -> WorkingWeekSetting? {
                failed = true
                return nil
            }
        }
        let model = try XCTUnwrap(AXDataStore.sharedInstance()?.managedObjectContext.persistentStoreCoordinator?.managedObjectModel)
        let container = try openTemporaryStore(at: temporaryStoreURL(), model: model)
        let store = try XCTUnwrap(UnavailableSchedule(container: container))
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let day = container.viewContext.newDayTypeEntity(forTargetDate: date)
        day.setHoliday()
        XCTAssertTrue(store.savePendingChanges())
        AXUtility.applyDayType(DayTypus.noSelectionIsWork.rawValue, date: date, store: store)
        XCTAssertFalse(container.viewContext.hasChanges)
        XCTAssertTrue(try XCTUnwrap(store.getDayType(forCalendarDay: date)).isHoliday)
    }

    @MainActor
    func testSettingsEditors() throws {
        final class Recorder: NSObject, AXDefaultCommentViewControllerDelegate, AXWorkingWeekTableViewControllerProtocol {
            var comments: [String?] = []
            var weeks: [[NSNumber]] = []
            func setStringFromTextView(_ text: String?) { comments.append(text) }
            func trySaveWorkWeekSetting(_ week: NSMutableArray?) { if let days = week as? [NSNumber] { weeks.append(days) } }
        }
        let recorder = Recorder()
        let frame = CGRect(x: 0, y: 0, width: 390, height: 550)
        let note = AXDefaultCommentViewController()
        note.controllerTitle = "Standardkommentar"
        note.initialString = "Projektplanung\nNächste Schritte"
        note.delegate = recorder
        note.view.frame = frame
        note.beginAppearanceTransition(true, animated: false)
        note.endAppearanceTransition()
        let text = try XCTUnwrap(note.view.subviews.compactMap { $0 as? UITextView }.first)
        XCTAssertEqual(note.title, note.controllerTitle)
        XCTAssertEqual(text.text, note.initialString)
        let clear = try XCTUnwrap(note.navigationItem.rightBarButtonItem)
        XCTAssertNotNil(clear.image)
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(clear.action), to: clear.target, from: clear, for: nil))
        XCTAssertEqual(text.text, "")
        XCTAssertEqual(recorder.comments, [""])
        text.text = "  Neu 👋\nZeile 2 "
        note.beginAppearanceTransition(false, animated: false)
        note.endAppearanceTransition()
        XCTAssertEqual(recorder.comments, ["", text.text])

        let week = AXWorkingWeekTableViewController()
        week.delegate = recorder
        week.view.frame = frame
        week.beginAppearanceTransition(true, animated: false)
        week.endAppearanceTransition()
        let table = try XCTUnwrap(week.tableView)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual(week.title, "Working week".localized)
        XCTAssertEqual(table.style, .insetGrouped)
        XCTAssertEqual(table.numberOfRows(inSection: 0), 7)
        XCTAssertEqual(table.dataSource?.tableView?(table, titleForFooterInSection: 0), "settingsWorkingWeekFooter".localized)
        let original = SettingsManager().workingWeek
        var expected = original
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: try XCTUnwrap(Locale.preferredLanguages.first))
        for row in 0..<7 {
            let path = IndexPath(row: row, section: 0)
            let cell = try XCTUnwrap(table.cellForRow(at: path))
            XCTAssertEqual(cell.textLabel?.text, formatter.weekdaySymbols[(row + 1) % 7])
            XCTAssertEqual(cell.accessoryType, original[row].boolValue ? .checkmark : .none)
            table.delegate?.tableView?(table, didSelectRowAt: path)
            table.layoutIfNeeded()
            expected[row] = NSNumber(value: !original[row].boolValue)
            XCTAssertEqual(table.cellForRow(at: path)?.accessoryType, expected[row].boolValue ? .checkmark : UITableViewCell.AccessoryType.none)
        }
        XCTAssertTrue(recorder.weeks.isEmpty)
        week.beginAppearanceTransition(false, animated: false)
        week.endAppearanceTransition()
        XCTAssertEqual(recorder.weeks, [expected])
        XCTAssertEqual(SettingsManager().workingWeek, original)
    }

    @MainActor
    func testHourlyWageEditor() throws {
        let frame = CGRect(x: 0, y: 0, width: 390, height: 550)
        let context = try makeContext()
        let day = DayEntry(context: context)
        day.hourlyWage = 125.75
        let wage = AXHourlyWageViewController()
        wage.currentDayEntry = day
        wage.view.frame = frame
        wage.tableView.reloadData()
        wage.tableView.layoutIfNeeded()
        let cell = try XCTUnwrap(wage.tableView.cellForRow(at: IndexPath(row: 0, section: 0)) as? AXNumbersTextFieldTableViewCell)
        let field = try XCTUnwrap(cell.textField)
        XCTAssertEqual(field.text, day.hourlyWageAsDecimalString)
        XCTAssertEqual(cell.customTextLabel.text, "Hourly wage".localized)
        XCTAssertEqual(wage.title, cell.customTextLabel.text)
        XCTAssertNotNil(field.inputAccessoryView)
        let separator = try XCTUnwrap(NumberFormatter.reportFormatter(cached: true).decimalSeparator)
        for (input, value) in [("42" + separator + "756", "42.76"), ("abc", "42.76"), ("  ", "0"), ("", "0"), ("10", "10")] {
            field.text = input
            field.sendActions(for: .editingChanged)
            XCTAssertEqual(day.hourlyWage, NSDecimalNumber(string: value))
        }
        let existingGestures = Set(wage.view.gestureRecognizers ?? [])
        field.delegate?.textFieldDidBeginEditing?(field)
        let tap = try XCTUnwrap(wage.view.gestureRecognizers?.first { $0 is UITapGestureRecognizer && !existingGestures.contains($0) })
        field.text = "11"
        field.delegate?.textFieldDidEndEditing?(field)
        XCTAssertNil(tap.view)
        XCTAssertEqual(day.hourlyWage, 11)
        XCTAssertEqual(field.delegate?.textFieldShouldReturn?(field), true)
    }

    @MainActor
    func testSettingsOverviewDestinations() throws {
        let overview = AXOverviewSettingsTableViewController()
        let navigation = UINavigationController(rootViewController: overview)
        let table = try XCTUnwrap(overview.tableView)
        XCTAssertEqual(table.style, .insetGrouped)
        for section in 0..<overview.numberOfSections(in: table) {
            for row in 0..<overview.tableView(table, numberOfRowsInSection: section) {
                let cell = overview.tableView(table, cellForRowAt: IndexPath(row: row, section: section))
                XCTAssertNotNil(cell.imageView?.image)
                XCTAssertEqual(cell.textLabel?.font.fontName, "HelveticaNeue-Light")
            }
        }
        let pages: [[UIViewController.Type]] = [
            [AXGeneralSettingsTableViewController.self, ReportSettingsTableViewController.self, AXExportSettingsTableViewController.self],
            [AXClientSettingsTableViewController.self, AXProjectSettingsTableViewController.self],
            [DataManagementTableViewController.self], [ProductsViewController.self]
        ]
        for (section, destinations) in pages.enumerated() {
            for (row, type) in destinations.enumerated() {
                let path = IndexPath(row: row, section: section)
                let cell = overview.tableView(table, cellForRowAt: path)
                XCTAssertEqual(cell.accessoryType, .disclosureIndicator)
                XCTAssertFalse((cell.textLabel?.text ?? "").isEmpty)
                overview.tableView(table, didSelectRowAt: path)
                XCTAssertTrue(try XCTUnwrap(navigation.topViewController).isKind(of: type))
                navigation.popViewController(animated: false)
            }
        }
        for row in 0..<3 {
            let cell = overview.tableView(table, cellForRowAt: IndexPath(row: row, section: 4))
            XCTAssertEqual(cell.accessoryType, .none)
        }
    }

    @MainActor
    func testExportSettingsFlow() throws {
        let defaults = UserDefaults.standard
        let keys = [SettingConstants.exportEmail, SettingConstants.exportWage, SettingConstants.exportInclTimeZone]
        let previous = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, previous) { defaults.set(value, forKey: key) }
        }
        let settings = SettingsManager()
        settings.exportEmail = "test@example.org"
        settings.isExportWage = true
        settings.isExportTimeZone = false
        let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let overview = AXOverviewSettingsTableViewController(style: .grouped)
        let navigation = UINavigationController(rootViewController: overview)
        overview.view.frame = frame
        overview.tableView.reloadData()
        XCTAssertEqual(overview.title, "Settings".localized)
        XCTAssertEqual((0..<5).map { overview.tableView.numberOfRows(inSection: $0) }, [3, 2, 1, 1, 3])
        overview.tableView(overview.tableView, didSelectRowAt: IndexPath(row: 2, section: 0))
        let export = try XCTUnwrap(navigation.topViewController as? AXExportSettingsTableViewController)
        export.view.frame = frame
        let table = try XCTUnwrap(export.tableView)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual(export.title, "Export".localized)
        XCTAssertEqual(table.style, .insetGrouped)
        XCTAssertEqual(table.numberOfRows(inSection: 0), 5)
        func cell(_ row: Int) throws -> UITableViewCell {
            try XCTUnwrap(table.cellForRow(at: IndexPath(row: row, section: 0)))
        }
        let field = try XCTUnwrap((try cell(0) as? AXTextFieldTableViewCell)?.textField)
        XCTAssertEqual(field.text, settings.exportEmail)
        XCTAssertEqual(try cell(1).detailTextLabel?.text, settings.exportLanguageLocaleDisplayValue)
        XCTAssertEqual(try cell(2).detailTextLabel?.text, settings.exportDecimalSeparatorDisplayValue)
        field.text = "new@example.org"
        field.sendActions(for: .editingChanged)
        XCTAssertEqual(settings.exportEmail, "new@example.org")
        field.text = ""
        field.delegate?.textFieldDidEndEditing?(field)
        XCTAssertEqual(settings.exportEmail, "")
        for row in [3, 4] {
            let toggle = try XCTUnwrap((try cell(row) as? AXSwitchTableViewCell)?.switchControl)
            XCTAssertEqual(toggle.isOn, row == 3)
            toggle.isOn.toggle()
            toggle.sendActions(for: .valueChanged)
        }
        XCTAssertFalse(settings.isExportWage)
        XCTAssertTrue(settings.isExportTimeZone)
        export.beginAppearanceTransition(true, animated: false)
        export.endAppearanceTransition()
        table.layoutIfNeeded()
        XCTAssertEqual((try cell(3) as? AXSwitchTableViewCell)?.switchControl.isOn, false)
        XCTAssertEqual((try cell(4) as? AXSwitchTableViewCell)?.switchControl.isOn, true)
        let wage = try XCTUnwrap((try cell(3) as? AXSwitchTableViewCell)?.switchControl)
        wage.isOn = true
        wage.sendActions(for: .valueChanged)
        wage.isOn = false
        wage.sendActions(for: .valueChanged)
        XCTAssertTrue(settings.isExportTimeZone)
        XCTAssertFalse(settings.isExportWage)
        for row in [1, 2] {
            export.tableView(table, didSelectRowAt: IndexPath(row: row, section: 0))
            XCTAssertTrue(row == 1 ? navigation.topViewController is LanguageTableViewController
                                   : navigation.topViewController is AXDecimalSeparatorTableViewController)
            navigation.popViewController(animated: false)
        }
    }

    @MainActor
    func testGeneralSettingsFlow() throws {
        let defaults = UserDefaults.standard
        let keys = [SettingConstants.hoursperday, SettingConstants.timeFormatting, SettingConstants.shakeToUndo,
                    SettingConstants.defaultPause, SettingConstants.defaultPauseStart, SettingConstants.defaultPauseEnd]
        let previous = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, previous) { defaults.set(value, forKey: key) }
        }
        let settings = SettingsManager()
        settings.isDefaultPause = true
        settings.defaultPauseStart = settings.initialPauseStart
        settings.defaultPauseEnd = settings.initialPauseEnd
        let frame = CGRect(x: 0, y: 0, width: 390, height: 1100)
        let general = AXGeneralSettingsTableViewController(style: .grouped)
        let navigation = UINavigationController(rootViewController: general)
        general.view.frame = frame
        let table = try XCTUnwrap(general.tableView)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual((0..<4).map { table.numberOfRows(inSection: $0) }, [3, 3, 2, 1])
        let hours = try XCTUnwrap((table.cellForRow(at: IndexPath(row: 1, section: 0)) as? AXNumbersTextFieldTableViewCell)?.textField)
        hours.text = "7" + (NumberFormatter().decimalSeparator ?? ".") + "756"
        hours.sendActions(for: .editingChanged)
        XCTAssertEqual(settings.hoursPerDay.doubleValue, 7.76, accuracy: 0.00001)
        let format = try XCTUnwrap((table.cellForRow(at: IndexPath(row: 0, section: 2)) as? SegmentedControlCell)?.segmentedControl)
        format.selectedSegmentIndex = 1
        format.sendActions(for: .valueChanged)
        XCTAssertEqual(settings.timeFormatting, .hhmm)
        let shake = try XCTUnwrap((table.cellForRow(at: IndexPath(row: 0, section: 3)) as? AXSwitchTableViewCell)?.switchControl)
        shake.isOn.toggle()
        shake.sendActions(for: .valueChanged)
        XCTAssertEqual(settings.isShakeToUndo, shake.isOn)
        let pages: [(Int, Int, UIViewController.Type)] = [
            (0, 0, AXWorkingWeekTableViewController.self), (1, 0, AXDefaultCommentViewController.self),
            (1, 2, AXProjectCheckinSettingsViewController.self), (2, 1, CurrencyTableViewController.self)
        ]
        for (section, row, type) in pages {
            general.tableView(table, didSelectRowAt: IndexPath(row: row, section: section))
            XCTAssertTrue(try XCTUnwrap(navigation.topViewController).isKind(of: type))
            navigation.popViewController(animated: false)
        }
        general.tableView(table, didSelectRowAt: IndexPath(row: 1, section: 1))
        let pause = try XCTUnwrap(navigation.topViewController as? AXDefaultPauseTableViewController)
        pause.view.frame = frame
        pause.beginAppearanceTransition(true, animated: false)
        pause.endAppearanceTransition()
        pause.tableView.reloadData()
        pause.tableView.layoutIfNeeded()
        let toggle = try XCTUnwrap(pause.value(forKey: "defaultPauseSwitch") as? UISwitch)
        let start = try XCTUnwrap(pause.value(forKey: "startPicker") as? UIDatePicker)
        let end = try XCTUnwrap(pause.value(forKey: "endPicker") as? UIDatePicker)
        XCTAssertTrue(toggle.isOn)
        XCTAssertEqual(start.minuteInterval, 5)
        XCTAssertEqual(end.minuteInterval, 5)
        func select(_ row: Int) {
            pause.tableView(pause.tableView, didSelectRowAt: IndexPath(row: row, section: 0))
        }
        func height(_ row: Int) -> CGFloat {
            pause.tableView(pause.tableView, heightForRowAt: IndexPath(row: row, section: 0))
        }
        select(1)
        XCTAssertEqual(height(2), 179)
        XCTAssertEqual(height(4), 0)
        XCTAssertEqual(start.maximumDate, end.date.addingTimeInterval(-300))
        select(3)
        XCTAssertEqual(height(2), 0)
        XCTAssertEqual(height(4), 179)
        XCTAssertEqual(end.minimumDate, start.date.addingTimeInterval(300))
        select(3)
        XCTAssertEqual(height(4), 0)
        toggle.isOn = false
        toggle.sendActions(for: .valueChanged)
        XCTAssertFalse(settings.isDefaultPause)
        XCTAssertEqual(height(0), 44)
        XCTAssertEqual(height(1), 0)
        toggle.isOn = true
        toggle.sendActions(for: .valueChanged)
        XCTAssertTrue(settings.isDefaultPause)
        start.date = settings.initialPauseStart.addingTimeInterval(600)
        start.sendActions(for: .valueChanged)
        XCTAssertEqual(settings.defaultPauseStart, start.date)
        end.date = settings.initialPauseEnd.addingTimeInterval(900)
        end.sendActions(for: .valueChanged)
        XCTAssertEqual(settings.defaultPauseEnd, end.date)
        pause.tableView(pause.tableView, didSelectRowAt: IndexPath(row: 0, section: 1))
        let exceptions = try XCTUnwrap(navigation.topViewController as? UITableViewController)
        exceptions.view.frame = frame
        exceptions.tableView.reloadData()
        exceptions.tableView.layoutIfNeeded()
        XCTAssertEqual(exceptions.tableView.numberOfRows(inSection: 0), 7)
        exceptions.tableView.delegate?.tableView?(exceptions.tableView, didSelectRowAt: IndexPath(row: 0, section: 0))
        let monday = try XCTUnwrap(navigation.topViewController as? AXDefaultPauseTableViewController)
        monday.loadViewIfNeeded()
        let label = try XCTUnwrap(monday.value(forKey: "defaultPauseLabel") as? UILabel)
        let weekday = try XCTUnwrap(exceptions.tableView.cellForRow(at: IndexPath(row: 0, section: 0))?.textLabel?.text)
        XCTAssertEqual(label.text, "Default pause".localized + ": " + weekday)
    }

    @MainActor
    func testPauseExceptionsAndResetInIsolatedStore() throws {
        let context = try makeContext()
        let settings = SettingsManager()
        let defaultStart = settings.defaultPauseStart
        let defaultEnd = settings.defaultPauseEnd
        let defaultEnabled = settings.isDefaultPause
        let list = AXDefaultPauseExceptionsTableViewController(context: context)
        let navigation = UINavigationController(rootViewController: list)
        list.loadViewIfNeeded()
        let table = try XCTUnwrap(list.tableView)
        func openDay(_ row: Int) throws -> AXDefaultPauseTableViewController {
            list.tableView(table, didSelectRowAt: IndexPath(row: row, section: 0))
            let day = try XCTUnwrap(navigation.topViewController as? AXDefaultPauseTableViewController)
            day.loadViewIfNeeded()
            return day
        }
        func setEnabled(_ day: AXDefaultPauseTableViewController, _ enabled: Bool) throws {
            let toggle = try XCTUnwrap(day.value(forKey: "defaultPauseSwitch") as? UISwitch)
            toggle.isOn = enabled
            toggle.sendActions(for: .valueChanged)
        }
        func reset(_ controller: UIViewController) throws {
            let button = try XCTUnwrap(controller.navigationItem.rightBarButtonItem)
            XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(button.action), to: button.target, from: button, for: nil))
        }
        for index in 0..<7 {
            let day = try openDay(index)
            try setEnabled(day, true)
            let start = try XCTUnwrap(day.value(forKey: "startPicker") as? UIDatePicker)
            let end = try XCTUnwrap(day.value(forKey: "endPicker") as? UIDatePicker)
            start.date = settings.initialPauseStart.addingTimeInterval(Double(index * 300))
            start.sendActions(for: .valueChanged)
            end.date = settings.initialPauseEnd.addingTimeInterval(600)
            end.sendActions(for: .valueChanged)
            let entries = try context.fetch(DefaultPauseSetting.fetchRequest())
            XCTAssertEqual(entries.count, index + 1)
            let saved = try XCTUnwrap(entries.first { $0.dayOfWeek?.intValue == index })
            XCTAssertEqual(saved.start as Date?, start.date)
            XCTAssertEqual(saved.end as Date?, end.date)
            navigation.popViewController(animated: false)
            list.beginAppearanceTransition(true, animated: false)
            list.endAppearanceTransition()
            let path = IndexPath(row: index, section: 0)
            XCTAssertEqual(list.tableView(table, cellForRowAt: path).detailTextLabel?.text, "On".localized)
        }
        try context.save()
        context.reset()
        let sunday = try openDay(6)
        let picker = try XCTUnwrap(sunday.value(forKey: "startPicker") as? UIDatePicker)
        XCTAssertEqual(picker.date, settings.initialPauseStart.addingTimeInterval(1800))
        try setEnabled(sunday, false)
        XCTAssertEqual(try context.fetch(DefaultPauseSetting.fetchRequest()).count, 6)
        try reset(sunday)
        XCTAssertTrue(try context.fetch(DefaultPauseSetting.fetchRequest()).isEmpty)
        try setEnabled(sunday, true)
        XCTAssertEqual(try context.fetch(DefaultPauseSetting.fetchRequest()).count, 1)
        navigation.popViewController(animated: false)
        try reset(list)
        XCTAssertTrue(try context.fetch(DefaultPauseSetting.fetchRequest()).isEmpty)
        XCTAssertEqual(settings.defaultPauseStart, defaultStart)
        XCTAssertEqual(settings.defaultPauseEnd, defaultEnd)
        XCTAssertEqual(settings.isDefaultPause, defaultEnabled)

        let keys = [SettingConstants.defaultPause, SettingConstants.defaultPauseStart, SettingConstants.defaultPauseEnd]
        let previous = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, previous) { UserDefaults.standard.set(value, forKey: key) }
        }
        settings.isDefaultPause = true
        settings.defaultPauseStart = settings.initialPauseStart.addingTimeInterval(-600)
        settings.defaultPauseEnd = settings.initialPauseEnd.addingTimeInterval(600)
        let global = AXDefaultPauseTableViewController.editor(context: context)
        global.loadViewIfNeeded()
        try reset(global)
        XCTAssertFalse(settings.isDefaultPause)
        XCTAssertEqual(settings.defaultPauseStart, settings.initialPauseStart)
        XCTAssertEqual(settings.defaultPauseEnd, settings.initialPauseEnd)
    }

    @MainActor
    func testCustomerLists() throws {
        let context = try makeContext()
        func customer(_ name: String, _ color: String, active: Bool = true) -> Customer {
            let item = Customer(context: context)
            item.displayName = name
            item.colourAsHex = color
            item.active = NSNumber(value: active)
            return item
        }
        let beta = customer("Beta", "#165FBA")
        let alpha = customer("Alpha Beispiel GmbH", "#EA5D23")
        _ = customer("Archived", "#000000", active: false)
        let project = Project(context: context)
        project.customer = beta
        context.processPendingChanges()
        let frame = CGRect(x: 0, y: 0, width: 390, height: 550)
        let list = AXClientSettingsTableViewController(context: context)
        let navigation = UINavigationController(rootViewController: list)
        list.view.frame = frame
        let table = try XCTUnwrap(list.tableView)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual(list.title, "Clients".localized)
        XCTAssertEqual(table.style, .insetGrouped)
        XCTAssertNotNil(list.navigationItem.rightBarButtonItem)
        XCTAssertEqual(table.numberOfRows(inSection: 0), 2)
        for (row, item) in [alpha, beta].enumerated() {
            let path = IndexPath(row: row, section: 0)
            let cell = try XCTUnwrap(table.cellForRow(at: path) as? ColorLeftSideTableViewCell)
            XCTAssertEqual(cell.customTextLabel.text, item.displayName)
            XCTAssertGreaterThan(cell.customTextLabel.bounds.width, 90)
            XCTAssertEqual(cell.colorView.backgroundColor, item.color)
            XCTAssertEqual(cell.accessoryType, .disclosureIndicator)
        }
        list.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertTrue((navigation.topViewController as? DisplayClientTableViewController)?.customer === alpha)
        let picker = AXClientSelectionTableViewController(style: .grouped)
        picker.project = project
        picker.view.frame = frame
        let choices = try XCTUnwrap(picker.tableView)
        choices.reloadData()
        choices.layoutIfNeeded()
        XCTAssertEqual(picker.title, list.title)
        XCTAssertEqual(choices.style, .insetGrouped)
        XCTAssertNotNil(picker.navigationItem.rightBarButtonItem)
        XCTAssertEqual(choices.numberOfRows(inSection: 0), 1)
        XCTAssertEqual(choices.numberOfRows(inSection: 1), 2)
        let none = IndexPath(row: 0, section: 0)
        let first = IndexPath(row: 0, section: 1)
        let second = IndexPath(row: 1, section: 1)
        XCTAssertEqual(choices.cellForRow(at: none)?.textLabel?.text, "No Client".localized)
        XCTAssertEqual(choices.cellForRow(at: second)?.accessoryType, .checkmark)
        picker.tableView(choices, didSelectRowAt: first)
        XCTAssertTrue(project.customer === alpha)
        XCTAssertEqual(choices.cellForRow(at: first)?.accessoryType, .checkmark)
        XCTAssertEqual(choices.cellForRow(at: second)?.accessoryType, UITableViewCell.AccessoryType.none)
        picker.tableView(choices, didSelectRowAt: none)
        XCTAssertNil(project.customer)
        XCTAssertEqual(choices.cellForRow(at: none)?.accessoryType, .checkmark)
    }

    @MainActor
    func testCustomerListUpdatesAndEmptyHint() throws {
        let context = try makeContext()
        let list = AXClientSettingsTableViewController(context: context)
        list.view.frame = CGRect(x: 0, y: 0, width: 390, height: 550)
        let table = try XCTUnwrap(list.tableView)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 0), 0)
        XCTAssertEqual((table.backgroundView as? UILabel)?.text, "AddClientsHint".localized)
        let beta = Customer(context: context)
        beta.displayName = "Beta"
        beta.active = true
        let alpha = Customer(context: context)
        alpha.displayName = "Alpha"
        alpha.active = true
        context.processPendingChanges()
        XCTAssertEqual(table.numberOfRows(inSection: 0), 2)
        XCTAssertNil(table.backgroundView)
        let first = IndexPath(row: 0, section: 0)
        XCTAssertTrue(list.customer(at: first) === alpha)
        beta.displayName = "Aardvark"
        context.processPendingChanges()
        XCTAssertTrue(list.customer(at: first) === beta)
        beta.colourAsHex = "#123456"
        context.processPendingChanges()
        table.layoutIfNeeded()
        let cell = try XCTUnwrap(table.cellForRow(at: first) as? ColorLeftSideTableViewCell)
        XCTAssertEqual(cell.colorView.backgroundColor, beta.color)
        beta.active = false
        context.delete(alpha)
        context.processPendingChanges()
        XCTAssertEqual(table.numberOfRows(inSection: 0), 0)
        XCTAssertEqual((table.backgroundView as? UILabel)?.text, "AddClientsHint".localized)
    }

    @MainActor
    func testNewCustomerAppearsWithoutSavingProjectDraft() async throws {
        let parent = try makeContext()
        let draft = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        draft.parent = parent
        let project = Project(context: draft)
        project.name = "Draft"
        let picker = AXClientSelectionTableViewController()
        picker.project = project
        picker.view.frame = CGRect(x: 0, y: 0, width: 390, height: 550)
        let table = try XCTUnwrap(picker.tableView)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 1), 0)
        let client = Customer(context: parent)
        client.displayName = "New customer"
        client.active = true
        try parent.save()
        for _ in 0..<20 where table.numberOfRows(inSection: 1) == 0 {
            await Task.yield()
            draft.processPendingChanges()
        }
        XCTAssertEqual(table.numberOfRows(inSection: 1), 1)
        let path = IndexPath(row: 0, section: 1)
        picker.tableView(table, didSelectRowAt: path)
        XCTAssertEqual(project.customer?.objectID, client.objectID)
        XCTAssertTrue(project.customer?.managedObjectContext === draft)
        XCTAssertTrue(project.isInserted)
        XCTAssertFalse(parent.hasChanges)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual(table.cellForRow(at: path)?.accessoryType, .checkmark)
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 0, section: 0))?.accessoryType, UITableViewCell.AccessoryType.none)
    }

    @MainActor
    func testCustomerEditor() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let existing = Customer(context: context)
        existing.active = true
        existing.displayName = "Beispiel GmbH"
        existing.code = "K-123"
        existing.email = "info@example.org"
        existing.phone = "+49 123 456"
        existing.notes = "Zeile 1\nZeile 2"
        existing.colourAsHex = "#6666ff"
        existing.addressCity = "Berlin"
        XCTAssertTrue(store.savePendingChanges())
        for isNew in [true, false] {
            let editor = AXEditCustomerTableViewController(store: store)
            editor.newCustomer = isNew
            editor.customer = isNew ? nil : existing
            let navigation = UINavigationController(rootViewController: editor)
            editor.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            editor.beginAppearanceTransition(true, animated: false)
            editor.endAppearanceTransition()
            let table = try XCTUnwrap(editor.tableView)
            table.reloadData()
            table.layoutIfNeeded()
            let draft = try XCTUnwrap(editor.customer)
            XCTAssertTrue(draft.managedObjectContext?.parent === context)
            XCTAssertEqual(editor.title, (isNew ? "New Client" : "Edit Client").localized)
            XCTAssertEqual(table.style, .insetGrouped)
            XCTAssertEqual(table.backgroundColor, DetailPalette.canvas)
            XCTAssertEqual(table.numberOfSections, isNew ? 3 : 4)
            let done = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
            XCTAssertEqual(done.isEnabled, !isNew)
            func field(_ section: Int, _ row: Int) throws -> UITextField {
                let cell = table.cellForRow(at: IndexPath(row: row, section: section))
                return try XCTUnwrap((cell as? AXTextFieldTableViewCell)?.textField)
            }
            let name = try field(0, 0)
            XCTAssertEqual(name.placeholder, "Required".localized)
            XCTAssertEqual(name.font?.fontName, ReportStyle.light(17).fontName)
            XCTAssertEqual(done.tintColor, DetailPalette.teal)
            XCTAssertEqual(name.textColor, DetailPalette.teal)
            let gestures = Set(table.gestureRecognizers ?? [])
            name.delegate?.textFieldDidBeginEditing?(name)
            let tap = try XCTUnwrap(table.gestureRecognizers?.first { $0 is UITapGestureRecognizer && !gestures.contains($0) })
            name.text = "   "
            name.sendActions(for: .editingChanged)
            XCTAssertFalse(done.isEnabled)
            XCTAssertEqual(name.delegate?.textFieldShouldReturn?(name), true)
            name.delegate?.textFieldDidEndEditing?(name)
            XCTAssertNil(tap.view)
            for (input, value) in [(name, "Firma"), (try field(0, 1), "K-34"),
                                   (try field(1, 0), "test@example.org"), (try field(1, 1), "+49 30 1")] {
                input.text = "  " + value + "  "
                input.sendActions(for: .editingChanged)
            }
            XCTAssertTrue(done.isEnabled)
            XCTAssertEqual(draft.displayName, "Firma")
            XCTAssertEqual(draft.code, "K-34")
            XCTAssertEqual(draft.email, "test@example.org")
            XCTAssertEqual(draft.phone, "+49 30 1")
            editor.tableView(table, didSelectRowAt: IndexPath(row: 2, section: 0))
            let colors = try XCTUnwrap(navigation.topViewController as? ColorPickerViewController)
            XCTAssertEqual(colors.viewModel.numberOfRowsInSection, SettingsManager().colorPool.count)
            colors.view.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
            colors.view.layoutIfNeeded()
            let palette = try XCTUnwrap(colors.view.subviews.compactMap { $0 as? UITableView }.first)
            XCTAssertEqual(palette.style, .insetGrouped)
            let invalid = IndexPath(row: colors.viewModel.numberOfRowsInSection, section: 0)
            XCTAssertNil(colors.viewModel.color(indexPath: invalid))
            let first = IndexPath(row: 0, section: 0)
            let third = IndexPath(row: 2, section: 0)
            colors.tableView(palette, didSelectRowAt: first)
            colors.tableView(palette, didSelectRowAt: third)
            colors.viewModel.selectedIndexPath(indexPath: invalid)
            XCTAssertEqual(palette.cellForRow(at: first)?.accessoryType, UITableViewCell.AccessoryType.none)
            let selected = try XCTUnwrap(palette.cellForRow(at: third) as? ColorTableViewCell)
            XCTAssertEqual(selected.accessoryType, .checkmark)
            XCTAssertEqual(selected.colorView.backgroundColor, SettingsManager().colorPool[2])
            XCTAssertEqual(selected.tintColor, DetailPalette.teal)
            XCTAssertEqual(draft.colourAsHex, SettingsManager().colorPool[2].hex)
            navigation.popViewController(animated: false)
            editor.tableView(table, didSelectRowAt: IndexPath(row: 3, section: 0))
            let notes = try XCTUnwrap(navigation.topViewController as? AXDefaultCommentViewController)
            XCTAssertEqual(notes.initialString, draft.notes)
            notes.delegate?.setStringFromTextView("  Notiz\nFortsetzung ")
            XCTAssertEqual(draft.notes, "  Notiz\nFortsetzung ")
            navigation.popViewController(animated: false)
            editor.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 2))
            XCTAssertTrue((navigation.topViewController as? ClientProjectsTableViewController)?.client === draft)
            navigation.popViewController(animated: false)
            let cancel = try XCTUnwrap(editor.navigationItem.leftBarButtonItem)
            XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(cancel.action), to: cancel.target, from: cancel, for: nil))
            XCTAssertEqual(existing.displayName, "Beispiel GmbH")
            XCTAssertEqual(existing.addressCity, "Berlin")
            XCTAssertFalse(context.hasChanges)
            XCTAssertEqual(try context.count(for: Customer.fetchRequest()), 1)
        }
    }

    @MainActor
    func testCustomerSaveEditAndDeletePreserveLinkedProject() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let key = SettingConstants.clientColorRotation
        let previous = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(previous, forKey: key) }
        let settings = SettingsManager()
        settings.setClientColorRotationIndex(0)
        func save(_ editor: AXEditCustomerTableViewController) throws {
            let button = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
            XCTAssertTrue(button.isEnabled)
            XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(button.action), to: button.target, from: button, for: nil))
            XCTAssertFalse(store.hasPendingSaveFailure)
        }
        let create = AXEditCustomerTableViewController(store: store)
        create.newCustomer = true
        create.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        create.tableView.reloadData()
        create.tableView.layoutIfNeeded()
        let cell = create.tableView.cellForRow(at: IndexPath(row: 0, section: 0))
        let name = try XCTUnwrap((cell as? AXTextFieldTableViewCell)?.textField)
        name.text = "  Example  "
        name.sendActions(for: .editingChanged)
        XCTAssertEqual(create.customer?.colourAsHex, settings.colorPool[0].hex)
        try save(create)
        XCTAssertEqual(settings.colorForClient(), settings.colorPool[1])
        context.reset()
        let customer = try XCTUnwrap(context.fetch(Customer.fetchRequest()).first)
        XCTAssertEqual(customer.displayName, "Example")
        XCTAssertEqual(customer.active, true)
        customer.addressCity = "Frankfurt"
        let linked = try XCTUnwrap(BackupCodec(context: context).decode(project(), entity: "Project") as? Project)
        linked.customer = customer
        XCTAssertTrue(store.savePendingChanges())
        let projectID = linked.objectID
        let edit = AXEditCustomerTableViewController(store: store)
        edit.customer = customer
        edit.beginAppearanceTransition(true, animated: false)
        edit.endAppearanceTransition()
        let draft = try XCTUnwrap(edit.customer)
        draft.code = "K-22"
        draft.phone = "+49 123"
        draft.email = "mail@example.org"
        draft.selectionChanged(color: settings.colorPool[4])
        edit.setStringFromTextView("A\nB")
        try save(edit)
        context.reset()
        let rows = try context.fetch(Customer.fetchRequest())
        XCTAssertEqual(rows.count, 1)
        let saved = try XCTUnwrap(rows.first)
        XCTAssertEqual(saved.code, "K-22")
        XCTAssertEqual(saved.phone, "+49 123")
        XCTAssertEqual(saved.email, "mail@example.org")
        XCTAssertEqual(saved.notes, "A\nB")
        XCTAssertEqual(saved.colourAsHex, settings.colorPool[4].hex)
        XCTAssertEqual(saved.addressCity, "Frankfurt")
        XCTAssertEqual(saved.sortedProjects.map(\.objectID), [projectID])
        XCTAssertEqual(settings.colorForClient(), settings.colorPool[2])
        let deletion = AXEditCustomerTableViewController(store: store)
        deletion.customer = saved
        deletion.loadViewIfNeeded()
        deletion.deleteCustomer()
        context.reset()
        XCTAssertEqual(try context.count(for: Customer.fetchRequest()), 0)
        let remaining = try XCTUnwrap(context.existingObject(with: projectID) as? Project)
        XCTAssertNil(remaining.customer)
        XCTAssertEqual(settings.colorForClient(), settings.colorPool[2])
    }

    @MainActor
    func testCustomerColorAdvancesOnlyAfterSuccessfulRetry() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let key = SettingConstants.clientColorRotation
        let previous = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(previous, forKey: key) }
        let settings = SettingsManager()
        settings.setClientColorRotationIndex(0)
        let editor = AXEditCustomerTableViewController(store: store)
        editor.newCustomer = true
        editor.loadViewIfNeeded()
        editor.customer?.displayName = "Retry"
        editor.beginAppearanceTransition(true, animated: false)
        editor.endAppearanceTransition()
        let button = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
        let action = try XCTUnwrap(button.action)
        let observer = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextWillSave, object: context, queue: nil
        ) { notification in
            let parent = notification.object as? NSManagedObjectContext
            (parent?.insertedObjects.first as? Customer)?.displayName = nil
        }
        let sent = UIApplication.shared.sendAction(action, to: button.target, from: button, for: nil)
        NotificationCenter.default.removeObserver(observer)
        XCTAssertTrue(sent)
        XCTAssertTrue(store.hasPendingSaveFailure)
        XCTAssertEqual(settings.colorForClient(), settings.colorPool[0])
        let pending = try XCTUnwrap(context.insertedObjects.first as? Customer)
        pending.displayName = "Retry"
        XCTAssertTrue(store.savePendingChanges())
        XCTAssertTrue(store.savePendingChanges())
        XCTAssertEqual(settings.colorForClient(), settings.colorPool[1])
        context.reset()
        XCTAssertEqual(try context.fetch(Customer.fetchRequest()).map(\.displayName), ["Retry"])
    }

    @MainActor
    func testProjectOverviewAndSubproject() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let frame = CGRect(x: 0, y: 0, width: 390, height: 760)
        func project(_ name: String, _ color: String, start: TimeInterval, end: TimeInterval? = nil) -> Project {
            let item = Project(context: context)
            item.name = name
            item.code = "P-42"
            item.projectDescription = "Planung\nUmsetzung"
            item.colourAsHex = color
            item.basicProject = false
            item.fromDate = Date(timeIntervalSince1970: start) as NSDate
            item.fromDateTimeZone = "Europe/Berlin"
            item.toDate = end.map { Date(timeIntervalSince1970: $0) as NSDate }
            item.toDateTimeZone = "Europe/Berlin"
            item.budget = 22.5
            return item
        }
        let basic = project(GlobalConstants.basicGlobalProjectName, "#aaaaaa", start: 0)
        basic.basicProject = true
        context.processPendingChanges()
        let list = AXProjectSettingsTableViewController(store: store)
        let navigation = UINavigationController(rootViewController: list)
        list.view.frame = frame
        list.beginAppearanceTransition(true, animated: false)
        list.endAppearanceTransition()
        let table = try XCTUnwrap(list.tableView)
        table.layoutIfNeeded()
        XCTAssertEqual(list.title, "Projects".localized)
        XCTAssertEqual(table.style, .insetGrouped)
        XCTAssertNotNil(list.navigationItem.rightBarButtonItem)
        XCTAssertEqual(table.numberOfSections, 1)
        XCTAssertEqual(table.numberOfRows(inSection: 0), 0)
        XCTAssertEqual((table.backgroundView as? UILabel)?.text, "AddProjectsHint".localized)
        let active = project("Beta", "#3567ac", start: 1_600_000_000)
        let closed = project("Alpha", "#ee8811", start: 1_600_000_000, end: 1_700_000_000)
        let future = project("Gamma", "#25a588", start: 4_000_000_000)
        let child = project("Teilprojekt", "#887744", start: 1_600_000_000)
        child.budget = 12.25
        child.parent = active
        active.useSubProjectsBudget = true
        context.processPendingChanges()
        list.beginAppearanceTransition(true, animated: false)
        list.endAppearanceTransition()
        table.layoutIfNeeded()
        XCTAssertNil(table.backgroundView)
        XCTAssertEqual(table.numberOfSections, 2)
        XCTAssertEqual(table.numberOfRows(inSection: 0), 2)
        XCTAssertEqual(table.numberOfRows(inSection: 1), 1)
        for (section, items) in [[active, future], [closed]].enumerated() {
            for (row, item) in items.enumerated() {
                let path = IndexPath(row: row, section: section)
                let cell = try XCTUnwrap(table.cellForRow(at: path) as? ColorProjectListTableViewCell)
                XCTAssertEqual(cell.customTextLabel.text, item.name)
                XCTAssertEqual(cell.customSubtitleTextLabel.text, item.timeRangeDisplayValue)
                XCTAssertEqual(cell.customDetailTextLabel.text, item.budgetDaysDisplayValue())
                XCTAssertEqual(cell.customDetailTwoTextLabel.text, item.remainingBudgetDaysLeftTotalDisplayValue())
                XCTAssertEqual(cell.colorView.backgroundColor, item.color)
                XCTAssertEqual(cell.accessoryType, .disclosureIndicator)
                list.tableView(table, didSelectRowAt: path)
                XCTAssertTrue((navigation.topViewController as? AXDisplayProjectTableViewController)?.project === item)
                navigation.popViewController(animated: false)
            }
        }
        let formatter = DateFormatter.dayMonthYear(isStatic: false)
        formatter.timeZone = .current
        closed.fromDateTimeZone = nil
        closed.toDateTimeZone = nil
        let start = try XCTUnwrap(closed.fromDate as Date?)
        let end = try XCTUnwrap(closed.toDate as Date?)
        XCTAssertEqual(closed.timeRangeDisplayValue, formatter.string(from: start) + " - " + formatter.string(from: end))
        XCTAssertNil(closed.fromDateTimeZone)
        XCTAssertNil(closed.toDateTimeZone)
        let main = AXDisplayProjectTableViewController(style: .grouped)
        main.project = active
        main.view.frame = frame
        XCTAssertEqual(main.tableView.style, .insetGrouped)
        let projectName = try XCTUnwrap(main.tableView(main.tableView, cellForRowAt: IndexPath(row: 0, section: 0)) as? ColorRightSideTableViewCell)
        XCTAssertEqual(projectName.customDetailTextLabel.text, active.name)
        XCTAssertEqual(projectName.colorView.backgroundColor, active.color)
        XCTAssertEqual(projectName.customDetailTextLabel.textColor, DetailPalette.teal)
        let childRow = main.tableView(main.tableView, cellForRowAt: IndexPath(row: 0, section: 2))
        XCTAssertEqual(childRow.textLabel?.text, child.name)
        XCTAssertEqual(childRow.accessoryType, .disclosureIndicator)
        let detail = AXDisplaySubProjectTableViewController()
        detail.subProject = child
        detail.view.frame = frame
        let info = try XCTUnwrap(detail.tableView)
        info.reloadData()
        info.layoutIfNeeded()
        XCTAssertEqual(detail.title, "Subproject Details".localized)
        XCTAssertEqual(info.style, .insetGrouped)
        XCTAssertNotNil(detail.navigationItem.rightBarButtonItem)
        XCTAssertEqual(info.numberOfRows(inSection: 0), 5)
        func row(_ index: Int) throws -> UITableViewCell {
            try XCTUnwrap(info.cellForRow(at: IndexPath(row: index, section: 0)))
        }
        XCTAssertEqual(try row(0).detailTextLabel?.text, child.name)
        XCTAssertEqual(try row(1).detailTextLabel?.text, child.code)
        XCTAssertEqual((try row(2) as? AXStandardTableViewCell)?.customDetailTextLabel.text, child.projectDescription)
        XCTAssertEqual(try row(3).detailTextLabel?.text, child.budget?.stringValueNumberFormatted().append(withWhiteSpace: "days".localized))
        XCTAssertEqual(try row(4).detailTextLabel?.text, child.remainingBudgetDaysTotalDisplayValue())
        let editor = try XCTUnwrap(detail.editingPage()?.topViewController as? AXEditSubProjectTableViewController)
        XCTAssertTrue(editor.subProject === child)
        XCTAssertTrue(editor.parentProject === active)
        XCTAssertEqual(editor.controllerTitle, "Edit Subproject".localized)
        XCTAssertFalse(editor.newSubProject)
        active.useSubProjectsBudget = false
        detail.beginAppearanceTransition(true, animated: false)
        detail.endAppearanceTransition()
        info.layoutIfNeeded()
        XCTAssertEqual(info.numberOfRows(inSection: 0), 3)
    }

    @MainActor
    func testProjectLimitAndSectionChanges() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let basic = Project(context: context)
        basic.basicProject = true
        basic.name = GlobalConstants.basicGlobalProjectName
        let first = Project(context: context)
        first.name = "Beta"
        first.basicProject = false
        first.fromDate = NSDate(timeIntervalSince1970: 1_600_000_000)
        let child = Project(context: context)
        child.name = "Child"
        child.basicProject = false
        child.parent = first
        context.processPendingChanges()
        let list = AXProjectSettingsTableViewController(store: store)
        let table = try XCTUnwrap(list.tableView)
        XCTAssertEqual(table.numberOfRows(inSection: 0), 1)
        XCTAssertFalse(list.tableView(table, canEditRowAt: IndexPath(row: 0, section: 0)))
        XCTAssertEqual(list.tableView(table, titleForHeaderInSection: 0), "Active".localized)
        XCTAssertEqual(list.tableView(table, titleForFooterInSection: 1), "Inactive_projects_description".localized)
        func verifyEditor(unlocked: Bool) throws {
            let navigation = try XCTUnwrap(list.creationPage(unlocked: unlocked) as? UINavigationController)
            let editor = try XCTUnwrap(navigation.topViewController as? AXEditProjectTableViewController)
            XCTAssertTrue(editor.newProject)
            XCTAssertNil(editor.project)
            XCTAssertEqual(editor.controllerTitle, "New Project".localized)
        }
        try verifyEditor(unlocked: false)
        let second = Project(context: context)
        second.name = "Alpha"
        second.basicProject = false
        second.fromDate = first.fromDate
        context.processPendingChanges()
        XCTAssertEqual(table.numberOfRows(inSection: 0), 2)
        let premium = try XCTUnwrap(list.creationPage(unlocked: false) as? UIAlertController)
        XCTAssertEqual(premium.message, "premiumFeatureInfo".localized)
        XCTAssertEqual(premium.actions.map(\.title), ["buy".localized, "OK".localized])
        try verifyEditor(unlocked: true)
        first.toDate = NSDate(timeIntervalSince1970: 1_700_000_000)
        context.processPendingChanges()
        XCTAssertEqual(table.numberOfRows(inSection: 0), 1)
        XCTAssertEqual(table.numberOfRows(inSection: 1), 1)
        context.delete(child)
        context.delete(first)
        context.delete(second)
        context.processPendingChanges()
        XCTAssertEqual(table.numberOfSections, 1)
        XCTAssertEqual((table.backgroundView as? UILabel)?.text, "AddProjectsHint".localized)
    }

    @MainActor
    func testSubprojectEditor() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let parent = try XCTUnwrap(BackupCodec(context: context).decode(project(), entity: "Project") as? Project)
        parent.hourlyWage = 125.75
        let child = Project(context: context)
        child.name = "Teilprojekt"
        child.code = "T-1"
        child.projectDescription = "Planung"
        child.budget = 12.25
        child.parent = parent
        XCTAssertTrue(store.savePendingChanges())
        for index in 0...2 {
            let isNew = index == 0
            let hasBudget = index == 1
            parent.useSubProjectsBudget = NSNumber(value: index != 2)
            XCTAssertTrue(store.savePendingChanges())
            let editor = AXEditSubProjectTableViewController(store: store)
            editor.newSubProject = isNew
            editor.parentProject = parent
            editor.subProject = isNew ? nil : child
            editor.controllerTitle = isNew ? LocalizationConstants.addSubproject : "Edit Subproject".localized
            let navigation = UINavigationController(rootViewController: editor)
            editor.view.frame = CGRect(x: 0, y: 0, width: 390, height: 640)
            editor.beginAppearanceTransition(true, animated: false)
            editor.endAppearanceTransition()
            let table = try XCTUnwrap(editor.tableView)
            table.reloadData()
            table.layoutIfNeeded()
            let draft = try XCTUnwrap(editor.subProject)
            XCTAssertTrue(draft.managedObjectContext?.parent === context)
            XCTAssertEqual(editor.title, editor.controllerTitle)
            XCTAssertEqual(table.style, .insetGrouped)
            XCTAssertEqual(table.backgroundColor, DetailPalette.canvas)
            XCTAssertEqual(table.numberOfSections, isNew ? 1 : (hasBudget ? 3 : 2))
            XCTAssertEqual(table.numberOfRows(inSection: 0), 3)
            let done = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
            XCTAssertEqual(done.isEnabled, !isNew)
            func cell(_ section: Int, _ row: Int) throws -> UITableViewCell {
                try XCTUnwrap(table.cellForRow(at: IndexPath(row: row, section: section)))
            }
            let name = try XCTUnwrap((try cell(0, 0) as? AXTextFieldTableViewCell)?.textField)
            let code = try XCTUnwrap((try cell(0, 1) as? AXTextFieldTableViewCell)?.textField)
            XCTAssertEqual(name.placeholder, "Required".localized)
            XCTAssertEqual(name.font?.fontName, ReportStyle.light(17).fontName)
            XCTAssertEqual(done.tintColor, DetailPalette.teal)
            XCTAssertEqual(name.textColor, DetailPalette.teal)
            name.text = "   "
            name.sendActions(for: .editingChanged)
            XCTAssertFalse(done.isEnabled)
            name.text = "  Neu "
            name.sendActions(for: .editingChanged)
            code.text = "  X  "
            code.sendActions(for: .editingChanged)
            XCTAssertTrue(done.isEnabled)
            XCTAssertEqual(draft.name, "Neu")
            XCTAssertEqual(draft.code, "X")
            if !isNew {
                XCTAssertEqual(draft.actualHourlyWage, 125.75)
                XCTAssertEqual(try cell(hasBudget ? 2 : 1, 0).textLabel?.text, "Delete Subproject".localized)
            }
            if hasBudget {
                let field = try XCTUnwrap((try cell(1, 0) as? AXNumbersTextFieldTableViewCell)?.textField)
                XCTAssertEqual(field.text, child.budget?.stringValueNumberFormatted())
                let separator = try XCTUnwrap(NumberFormatter.reportFormatter(cached: true).decimalSeparator)
                field.text = "  "
                field.sendActions(for: .editingChanged)
                XCTAssertEqual(draft.budget, 0)
                field.text = "15" + separator + "75"
                field.sendActions(for: .editingChanged)
                XCTAssertEqual(draft.budget, 15.75)
            }
            editor.tableView(table, didSelectRowAt: IndexPath(row: 2, section: 0))
            let notes = try XCTUnwrap(navigation.topViewController as? AXDefaultCommentViewController)
            XCTAssertEqual(notes.initialString, draft.projectDescription)
            notes.delegate?.setStringFromTextView("A\nB")
            XCTAssertEqual(draft.projectDescription, "A\nB")
            navigation.popViewController(animated: false)
            let cancel = try XCTUnwrap(editor.navigationItem.leftBarButtonItem)
            XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(cancel.action), to: cancel.target, from: cancel, for: nil))
            XCTAssertFalse(context.hasChanges)
            XCTAssertEqual(child.name, "Teilprojekt")
            XCTAssertEqual(child.budget, 12.25)
            XCTAssertEqual(parent.hourlyWage, 125.75)
        }
    }

    @MainActor
    func testSubprojectSaveTransfersEntriesOnceAndPreservesRates() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let day = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let parent = try XCTUnwrap(day.project)
        parent.useSubProjectsBudget = true
        parent.hourlyWage = 110
        parent.defaultProject = true
        XCTAssertTrue(store.savePendingChanges())
        let dayID = day.objectID
        let parentID = parent.objectID
        let checkIn = day.checkInTime
        let checkOut = day.checkOutTime
        let pauseIDs = try XCTUnwrap(day.pauses?.allObjects as? [NSManagedObject]).map(\.objectID)
        XCTAssertEqual(pauseIDs.count, 1)
        func save(_ editor: AXEditSubProjectTableViewController) throws {
            editor.beginAppearanceTransition(true, animated: false)
            editor.endAppearanceTransition()
            let button = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
            XCTAssertTrue(button.isEnabled)
            XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(button.action), to: button.target, from: button, for: nil))
            XCTAssertFalse(store.hasPendingSaveFailure)
        }
        for name in ["First", "Second"] {
            let editor = AXEditSubProjectTableViewController(store: store)
            editor.newSubProject = true
            editor.parentProject = parent
            editor.loadViewIfNeeded()
            editor.subProject?.name = name
            try save(editor)
            XCTAssertEqual(day.project?.name, "First")
        }
        XCTAssertEqual(parent.subProjects?.count, 2)
        XCTAssertEqual(parent.defaultProject, false)
        let first = try XCTUnwrap(day.project)
        XCTAssertEqual(first.defaultProject, true)
        let edit = AXEditSubProjectTableViewController(store: store)
        edit.subProject = first
        edit.parentProject = parent
        edit.view.frame = CGRect(x: 0, y: 0, width: 390, height: 640)
        edit.tableView.reloadData()
        edit.tableView.layoutIfNeeded()
        let cell = edit.tableView.cellForRow(at: IndexPath(row: 0, section: 1))
        let field = try XCTUnwrap((cell as? AXNumbersTextFieldTableViewCell)?.textField)
        let separator = try XCTUnwrap(NumberFormatter.reportFormatter(cached: true).decimalSeparator)
        field.text = "23" + separator + "25"
        field.sendActions(for: .editingChanged)
        edit.setStringFromTextView("Teil A\nTeil B")
        XCTAssertEqual(edit.deletionPrompt().message, "projectDeletionForbidden".localized)
        edit.deleteSubproject()
        XCTAssertFalse(first.isDeleted)
        try save(edit)
        context.reset()
        let saved = try XCTUnwrap(context.existingObject(with: dayID) as? DayEntry)
        let child = try XCTUnwrap(saved.project)
        XCTAssertEqual(child.parent?.objectID, parentID)
        XCTAssertEqual(child.name, "First")
        XCTAssertEqual(child.budget, 23.25)
        XCTAssertEqual(child.projectDescription, "Teil A\nTeil B")
        XCTAssertEqual(child.actualHourlyWage, 110)
        XCTAssertEqual(saved.hourlyWage, 125.75)
        XCTAssertEqual(saved.checkInTime, checkIn)
        XCTAssertEqual(saved.checkOutTime, checkOut)
        XCTAssertEqual((saved.pauses?.allObjects as? [NSManagedObject])?.map(\.objectID), pauseIDs)
        XCTAssertEqual(try context.count(for: DayEntry.fetchRequest()), 1)
    }

    @MainActor
    func testDeletingDefaultSubprojectWithoutBudgetKeepsParent() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let keys = [SettingConstants.projectsNoProject, SettingConstants.projectsLastProject]
        let previous = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, previous) { UserDefaults.standard.set(value, forKey: key) }
        }
        let basic = Project(context: context)
        basic.name = GlobalConstants.basicGlobalProjectName
        basic.basicProject = true
        basic.code = ""
        basic.projectDescription = ""
        basic.defaultProject = false
        let parent = try XCTUnwrap(BackupCodec(context: context).decode(project(), entity: "Project") as? Project)
        parent.useSubProjectsBudget = false
        let child = Project(context: context)
        child.name = "Delete"
        child.code = ""
        child.projectDescription = ""
        child.parent = parent
        child.defaultProject = true
        XCTAssertTrue(store.savePendingChanges())
        let parentID = parent.objectID
        let editor = AXEditSubProjectTableViewController(store: store)
        editor.subProject = child
        editor.parentProject = parent
        editor.loadViewIfNeeded()
        XCTAssertEqual(editor.tableView.numberOfSections, 2)
        let close = try showTestController(editor)
        defer { close() }
        editor.tableView(editor.tableView, didSelectRowAt: IndexPath(row: 0, section: 1))
        let prompt = try XCTUnwrap(editor.presentedViewController as? UIAlertController)
        XCTAssertEqual(prompt.preferredStyle, .actionSheet)
        XCTAssertEqual(prompt.actions.map(\.style), [.destructive, .cancel])
        prompt.dismiss(animated: false)
        editor.deleteSubproject()
        XCTAssertTrue(SettingsManager().isCheckinSettingNoProject)
        XCTAssertFalse(SettingsManager().isCheckinSettingLastProject)
        context.reset()
        let saved = try XCTUnwrap(context.existingObject(with: parentID) as? Project)
        XCTAssertEqual(saved.subProjects?.count, 0)
        XCTAssertEqual(store.getBasicProject(with: context)?.defaultProject, true)
        XCTAssertEqual(try context.count(for: Project.fetchRequest()), 2)
    }

    @MainActor
    func testMainProjectEditor() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let parent = try XCTUnwrap(BackupCodec(context: context).decode(project(), entity: "Project") as? Project)
        let basic = Project(context: context)
        basic.basicProject = true
        basic.name = GlobalConstants.basicGlobalProjectName
        basic.code = ""
        basic.projectDescription = ""
        basic.hourlyWage = 110
        basic.timeUnit = 15
        basic.roundingBehaviour = 0
        basic.defaultComment = "ABC"
        parent.basicProject = false
        parent.budget = 30
        parent.fromDate = NSDate(timeIntervalSince1970: 1700000000)
        parent.hourlyWage = 125.75
        let child = Project(context: context)
        child.name = "Teilprojekt"
        child.code = "T-1"
        child.projectDescription = "Planung"
        child.budget = 12.25
        child.parent = parent
        XCTAssertTrue(store.savePendingChanges())
        for index in 0...2 {
            let isNew = index == 0
            parent.toDate = index == 1 ? NSDate(timeIntervalSince1970: 1750000000) : nil
            parent.useSubProjectsBudget = NSNumber(value: index == 2)
            XCTAssertTrue(store.savePendingChanges())
            let editor = AXEditProjectTableViewController(store: store)
            editor.newProject = isNew
            editor.project = isNew ? nil : parent
            editor.controllerTitle = "Projekt"
            let navigation = UINavigationController(rootViewController: editor)
            editor.view.frame = CGRect(x: 0, y: 0, width: 390, height: 1300)
            editor.beginAppearanceTransition(true, animated: false)
            editor.endAppearanceTransition()
            let table = try XCTUnwrap(editor.tableView)
            table.reloadData()
            table.layoutIfNeeded()
            let draft = try XCTUnwrap(editor.project)
            XCTAssertTrue(draft.managedObjectContext?.parent === context)
            XCTAssertEqual(editor.title, editor.controllerTitle)
            XCTAssertEqual(table.style, .insetGrouped)
            XCTAssertEqual(table.backgroundColor, DetailPalette.canvas)
            XCTAssertEqual(table.numberOfSections, isNew ? 3 : 4)
            XCTAssertEqual(table.numberOfRows(inSection: 0), 6)
            let done = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
            XCTAssertEqual(done.isEnabled, !isNew)
            func cell(_ section: Int, _ row: Int) throws -> UITableViewCell {
                try XCTUnwrap(table.cellForRow(at: IndexPath(row: row, section: section)))
            }
            let name = try XCTUnwrap((try cell(0, 0) as? AXTextFieldTableViewCell)?.textField)
            let code = try XCTUnwrap((try cell(0, 1) as? AXTextFieldTableViewCell)?.textField)
            XCTAssertEqual(name.placeholder, "Required".localized)
            XCTAssertEqual(name.font?.fontName, ReportStyle.light(17).fontName)
            XCTAssertEqual(done.tintColor, DetailPalette.teal)
            XCTAssertEqual(name.textColor, DetailPalette.teal)
            name.text = "   "
            name.sendActions(for: .editingChanged)
            XCTAssertFalse(done.isEnabled)
            name.text = "  Neu "
            name.sendActions(for: .editingChanged)
            code.text = "  X  "
            code.sendActions(for: .editingChanged)
            XCTAssertTrue(done.isEnabled)
            XCTAssertEqual(draft.name, "Neu")
            XCTAssertEqual(draft.code, "X")
            let budget = try XCTUnwrap(try cell(2, 2) as? AXNumbersTextFieldTableViewCell)
            XCTAssertEqual(budget.isUserInteractionEnabled, index != 2)
            XCTAssertTrue(budget.customTextLabel.isEnabled)
            XCTAssertEqual(budget.textField.textColor, index == 2 ? DetailPalette.secondary : DetailPalette.teal)
            XCTAssertEqual(budget.textField.text, (index == 2 ? child.budget : draft.budget)?.stringValueNumberFormatted())
            editor.tableView(table, didSelectRowAt: IndexPath(row: 3, section: 0))
            let notes = try XCTUnwrap(navigation.topViewController as? AXDefaultCommentViewController)
            XCTAssertEqual(notes.initialString, draft.projectDescription)
            notes.delegate?.setStringFromTextView("A\nB")
            XCTAssertEqual(draft.projectDescription, "A\nB")
            navigation.popViewController(animated: false)
            let cancel = try XCTUnwrap(editor.navigationItem.leftBarButtonItem)
            XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(cancel.action), to: cancel.target, from: cancel, for: nil))
            XCTAssertFalse(context.hasChanges)
            XCTAssertEqual(child.name, "Teilprojekt")
            XCTAssertEqual(child.budget, 12.25)
            XCTAssertEqual(parent.hourlyWage, 125.75)
        }
    }

    @MainActor
    func testMainProjectSaveAndDelete() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let keys = [SettingConstants.projectsNoProject, SettingConstants.projectsLastProject, SettingConstants.projectColorRotation]
        let previous = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, previous) { UserDefaults.standard.set(value, forKey: key) }
        }
        let basic = Project(context: context)
        basic.basicProject = true
        basic.defaultProject = true
        basic.name = GlobalConstants.basicGlobalProjectName
        basic.code = ""
        basic.projectDescription = ""
        basic.hourlyWage = 110
        basic.timeUnit = 15
        basic.roundingBehaviour = 0
        basic.defaultComment = "ABC"
        let client = Customer(context: context)
        client.displayName = "Alpha"
        client.active = true
        XCTAssertTrue(store.savePendingChanges())
        let basicID = basic.objectID
        let clientID = client.objectID
        let editor = AXEditProjectTableViewController(store: store)
        editor.newProject = true
        let navigation = UINavigationController(rootViewController: editor)
        editor.view.frame = CGRect(x: 0, y: 0, width: 390, height: 1300)
        editor.beginAppearanceTransition(true, animated: false)
        editor.endAppearanceTransition()
        let table = try XCTUnwrap(editor.tableView)
        table.layoutIfNeeded()
        let draft = try XCTUnwrap(editor.project)
        XCTAssertEqual(draft.hourlyWage, 110)
        XCTAssertEqual(draft.timeUnit, 15)
        XCTAssertEqual(draft.defaultComment, "ABC")
        XCTAssertEqual(draft.toDate as Date?, draft.fromDate?.addingMonths(2))
        func cell(_ section: Int, _ row: Int) throws -> UITableViewCell {
            table.layoutIfNeeded()
            return try XCTUnwrap(table.cellForRow(at: IndexPath(row: row, section: section)))
        }
        func tap(_ section: Int, _ row: Int) {
            editor.tableView(table, didSelectRowAt: IndexPath(row: row, section: section))
            table.layoutIfNeeded()
        }
        let name = try XCTUnwrap((try cell(0, 0) as? AXTextFieldTableViewCell)?.textField)
        name.text = "Alpha Project"
        name.sendActions(for: .editingChanged)
        let wage = try XCTUnwrap((try cell(2, 0) as? AXNumbersTextFieldTableViewCell)?.textField)
        let separator = try XCTUnwrap(NumberFormatter.reportFormatter(cached: true).decimalSeparator)
        wage.text = "125" + separator + "75"
        wage.sendActions(for: .editingChanged)
        let budget = try XCTUnwrap((try cell(2, 2) as? AXNumbersTextFieldTableViewCell)?.textField)
        budget.text = "12" + separator + "25"
        budget.sendActions(for: .editingChanged)
        let basis = try XCTUnwrap((try cell(2, 1) as? SegmentedControlCell)?.segmentedControl)
        for index in [1, 0] {
            basis.selectedSegmentIndex = index
            basis.sendActions(for: .valueChanged)
            XCTAssertEqual(try cell(2, 2).isUserInteractionEnabled, index == 0)
            XCTAssertEqual(draft.budget, 12.25)
        }
        tap(1, 0)
        let start = try XCTUnwrap((try cell(1, 1) as? AXDatePickerTableViewCell)?.datePicker)
        XCTAssertEqual(start.preferredDatePickerStyle, .wheels)
        XCTAssertEqual(start.maximumDate, draft.toDate?.addingDays(-1))
        start.date = try XCTUnwrap(draft.fromDate?.addingDays(2))
        start.sendActions(for: .valueChanged)
        let expectedStart = start.date.truncateHours()
        tap(1, 2)
        let end = try XCTUnwrap((try cell(1, 2) as? AXDatePickerTableViewCell)?.datePicker)
        XCTAssertEqual(end.minimumDate, draft.fromDate?.addingDays(1))
        XCTAssertNil(end.maximumDate)
        let clear = try XCTUnwrap((try cell(1, 1) as? DeletionCell)?.deletionButton)
        clear.sendActions(for: .touchUpInside)
        XCTAssertNil(draft.toDate)
        XCTAssertEqual(table.numberOfRows(inSection: 1), 2)
        tap(1, 1)
        XCTAssertEqual(draft.toDate as Date?, draft.fromDate?.addingDays(30))
        tap(1, 1)
        tap(0, 4)
        let clients = try XCTUnwrap(navigation.topViewController as? AXClientSelectionTableViewController)
        clients.loadViewIfNeeded()
        XCTAssertEqual(clients.tableView.numberOfRows(inSection: 1), clients.customerCount)
        clients.tableView(clients.tableView, didSelectRowAt: IndexPath(row: 0, section: 1))
        XCTAssertEqual(draft.customer?.objectID, clientID)
        navigation.popViewController(animated: false)
        tap(2, 3)
        let units = try XCTUnwrap(navigation.topViewController as? AXTimeUnitSettingsTableViewController)
        units.delegate?.setSelectedTimeUnit(30)
        navigation.popViewController(animated: false)
        tap(2, 4)
        let rules = try XCTUnwrap(navigation.topViewController as? AXRoundingSettingsTableViewController)
        rules.delegate?.setSelectedRoundingBehaviour(.roundUp)
        navigation.popViewController(animated: false)
        XCTAssertFalse(context.hasChanges)
        let button = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(button.action), to: button.target, from: button, for: nil))
        XCTAssertFalse(context.hasChanges)
        context.reset()
        let request = NSFetchRequest<Project>(entityName: "Project")
        request.predicate = NSPredicate(format: "name == %@", "Alpha Project")
        let saved = try XCTUnwrap(context.fetch(request).first)
        XCTAssertEqual(saved.customer?.objectID, clientID)
        XCTAssertEqual(saved.hourlyWage, 125.75)
        XCTAssertEqual(saved.budget, 12.25)
        XCTAssertEqual(saved.timeUnit, 30)
        XCTAssertEqual(saved.actualRoundingBehaviour, .roundUp)
        XCTAssertEqual(saved.fromDate as Date?, expectedStart)
        XCTAssertEqual(saved.toDate as Date?, saved.fromDate?.addingDays(30))
        XCTAssertEqual(saved.fromDateTimeZone, NSTimeZone.system.identifier)
        XCTAssertEqual(saved.toDateTimeZone, NSTimeZone.system.identifier)
        XCTAssertEqual(saved.defaultProject, true)
        let restored = try XCTUnwrap(try context.existingObject(with: basicID) as? Project)
        XCTAssertEqual(restored.defaultProject, false)
        let edit = AXEditProjectTableViewController(store: store)
        edit.project = saved
        edit.loadViewIfNeeded()
        edit.beginAppearanceTransition(true, animated: false)
        edit.endAppearanceTransition()
        let existing = try XCTUnwrap(edit.project)
        existing.customer = nil
        existing.toDate = nil
        edit.setSelectedRoundingBehaviour(.roundDown)
        let save = try XCTUnwrap(edit.navigationItem.rightBarButtonItem)
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(save.action), to: save.target, from: save, for: nil))
        XCTAssertFalse(context.hasChanges)
        context.refresh(saved, mergeChanges: false)
        XCTAssertNil(saved.customer)
        XCTAssertNil(saved.toDate)
        XCTAssertEqual(saved.actualRoundingBehaviour, .roundDown)
        XCTAssertEqual(saved.budget, 12.25)
        XCTAssertEqual(saved.hourlyWage, 125.75)
        let deletion = AXEditProjectTableViewController(store: store)
        deletion.project = saved
        deletion.loadViewIfNeeded()
        XCTAssertEqual(deletion.deletionPrompt().preferredStyle, .actionSheet)
        deletion.deleteProject()
        XCTAssertEqual(try context.count(for: request), 0)
        XCTAssertEqual(restored.defaultProject, true)
        XCTAssertNoThrow(try context.existingObject(with: clientID))
    }

    @MainActor
    func testMainProjectProtectsEntries() throws {
        for onChild in [false, true] {
            let store = try editingStore()
            let context = try XCTUnwrap(store.managedObjectContext)
            let day = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
            let parent = try XCTUnwrap(day.project)
            let child = Project(context: context)
            child.name = "Child"
            child.code = ""
            child.projectDescription = ""
            child.parent = parent
            if onChild { day.project = child }
            context.processPendingChanges()
            XCTAssertTrue(store.savePendingChanges())
            let owner = onChild ? child : parent
            let ownerID = owner.objectID
            let dayID = day.objectID
            XCTAssertFalse(context.hasChanges, "Fixture must be clean")
            let editor = AXEditProjectTableViewController(store: store)
            editor.project = parent
            editor.loadViewIfNeeded()
            XCTAssertEqual(editor.deletionPrompt().preferredStyle, .alert)
            editor.deleteProject()
            XCTAssertFalse(parent.isDeleted)
            XCTAssertTrue(day.project === owner)
            XCTAssertFalse(context.hasChanges, "Unexpected edits: \(context.updatedObjects.map { $0.changedValues().keys.sorted() })")
            context.reset()
            let persisted = try XCTUnwrap(try context.existingObject(with: dayID) as? DayEntry)
            XCTAssertEqual(persisted.project?.objectID, ownerID)
        }
    }

    @MainActor
    func testNoteAndPauseEditors() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        for index in 0..<33 {
            let item = Comment(context: context)
            item.commentText = "Text \(index)"
            item.lastUsedDate = NSDate(timeIntervalSinceNow: -Double(index * 60))
            item.usage = NSNumber(value: index + 1)
        }
        XCTAssertTrue(store.savePendingChanges())
        let frame = CGRect(x: 0, y: 0, width: 390, height: 640)
        let scene = UIStoryboard(name: "MainStoryboard", bundle: nil).instantiateViewController(withIdentifier: "AXNoteViewController")
        let note = try XCTUnwrap(scene as? AXNoteViewController)
        note.store = store
        note.textToDisplay = "Text\nKommentar"
        note.view.frame = frame
        note.beginAppearanceTransition(true, animated: false)
        note.endAppearanceTransition()
        let segments = try XCTUnwrap(note.value(forKey: "noteSegmentedControl") as? UISegmentedControl)
        let text = try XCTUnwrap(note.value(forKey: "textView") as? UITextView)
        let list = try XCTUnwrap(note.value(forKey: "tableView") as? UITableView)
        XCTAssertEqual(text.text, note.textToDisplay)
        XCTAssertEqual(text.font?.fontName, "HelveticaNeue-Light")
        XCTAssertEqual(list.style, .insetGrouped)
        XCTAssertEqual(segments.selectedSegmentTintColor, DetailPalette.teal)
        for index in [1, 2] {
            segments.selectedSegmentIndex = index
            segments.sendActions(for: .valueChanged)
            note.view.layoutIfNeeded()
            XCTAssertTrue(text.isHidden)
            XCTAssertFalse(list.isHidden)
            XCTAssertNil(note.navigationItem.rightBarButtonItem)
            XCTAssertEqual(list.numberOfRows(inSection: 0), 30)
            let first = IndexPath(row: 0, section: 0)
            let cell = try XCTUnwrap(list.cellForRow(at: first) as? AXStandardTableViewCell)
            XCTAssertEqual(cell.customTextLabel.text, index == 1 ? "Text 32" : "Text 0")
            list.delegate?.tableView?(list, willDisplay: cell, forRowAt: IndexPath(row: 29, section: 0))
            XCTAssertEqual(list.numberOfRows(inSection: 0), 33)
            list.delegate?.tableView?(list, didSelectRowAt: IndexPath(row: 32, section: 0))
            XCTAssertEqual(text.text, index == 1 ? "Text 0" : "Text 32")
            XCTAssertEqual(segments.selectedSegmentIndex, 0)
        }
        let clear = try XCTUnwrap(note.navigationItem.rightBarButtonItem)
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(clear.action), to: clear.target, from: clear, for: nil))
        XCTAssertEqual(text.text, "")
        final class Recipient: NSObject, AXNoteViewControllerProtocol {
            var received: String?
            func doneChangingComment(_ comment: String?) { received = comment }
        }
        let recipient = Recipient()
        note.delegate = recipient
        text.text = "  Eins\nZwei  "
        note.beginAppearanceTransition(false, animated: false)
        note.endAppearanceTransition()
        XCTAssertEqual(recipient.received, "Eins\nZwei")
        let day = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let pause = try XCTUnwrap(day.sortedPauses.first)
        for isNew in [false, true] {
            let editor = AXPauseViewController(style: .grouped)
            editor.currentDayEntry = day
            editor.newPause = isNew
            editor.currentPause = isNew ? nil : pause
            editor.view.frame = frame
            editor.beginAppearanceTransition(true, animated: false)
            editor.endAppearanceTransition()
            let table = try XCTUnwrap(editor.tableView)
            table.layoutIfNeeded()
            XCTAssertEqual(table.numberOfSections, isNew ? 1 : 2)
            XCTAssertEqual(table.numberOfRows(inSection: 0), 2)
            XCTAssertEqual(table.cellForRow(at: IndexPath(row: 1, section: 0))?.isUserInteractionEnabled, !isNew)
        }
    }

    @MainActor
    func testPauseDraftLimitsAndPersistence() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let day = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let original = try XCTUnwrap(day.sortedPauses.first)
        context.processPendingChanges()
        let lastEnd = try XCTUnwrap(original.endTime as Date?)
        let checkout = try XCTUnwrap(day.checkOutTime as Date?)
        XCTAssertTrue(store.savePendingChanges())
        XCTAssertFalse(context.hasChanges, "Uncommitted fixture")
        let id = day.objectID
        func open(_ item: Pause? = nil) -> AXPauseViewController {
            let editor = AXPauseViewController(style: .grouped)
            editor.currentDayEntry = day
            editor.currentPause = item
            editor.newPause = item == nil
            editor.view.frame = CGRect(x: 0, y: 0, width: 390, height: 640)
            editor.beginAppearanceTransition(true, animated: false)
            editor.endAppearanceTransition()
            editor.tableView.layoutIfNeeded()
            return editor
        }
        func tap(_ editor: AXPauseViewController, _ row: Int) throws -> UIDatePicker {
            let table = try XCTUnwrap(editor.tableView)
            editor.tableView(table, didSelectRowAt: IndexPath(row: row, section: 0))
            table.layoutIfNeeded()
            let path = IndexPath(row: row == 0 ? 1 : 2, section: 0)
            return try XCTUnwrap((table.cellForRow(at: path) as? AXDatePickerTableViewCell)?.datePicker)
        }
        func press(_ item: UIBarButtonItem?) throws {
            let button = try XCTUnwrap(item)
            XCTAssertTrue(button.isEnabled)
            XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(button.action), to: button.target, from: button, for: nil))
        }
        let cancelled = open()
        XCTAssertEqual(cancelled.navigationItem.rightBarButtonItem?.isEnabled, false)
        _ = try tap(cancelled, 0)
        XCTAssertFalse(context.hasChanges)
        try press(cancelled.navigationItem.leftBarButtonItem)
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(day.sortedPauses.count, 1)

        let editor = open()
        let start = try tap(editor, 0)
        XCTAssertEqual(start.preferredDatePickerStyle, .wheels)
        XCTAssertEqual(start.minimumDate, lastEnd)
        XCTAssertEqual(start.maximumDate, checkout.addingTimeInterval(-60))
        start.date = lastEnd.addingTimeInterval(600)
        start.sendActions(for: .valueChanged)
        let end = try tap(editor, 2)
        XCTAssertEqual(end.minimumDate, lastEnd.addingTimeInterval(660))
        XCTAssertEqual(end.maximumDate, checkout)
        end.date = lastEnd.addingTimeInterval(1200)
        end.sendActions(for: .valueChanged)
        XCTAssertEqual(day.sortedPauses.count, 1)
        try press(editor.navigationItem.rightBarButtonItem)
        XCTAssertEqual(day.sortedPauses.count, 2)
        let added = try XCTUnwrap(day.sortedPauses.last)
        XCTAssertEqual(added.minutesPaused(), 10)
        XCTAssertEqual(added.startTimeZone, NSTimeZone.system.identifier)
        XCTAssertEqual(added.endTimeZone, NSTimeZone.system.identifier)
        XCTAssertTrue(store.savePendingChanges())
        let running = open()
        let thirdStart = try tap(running, 0)
        XCTAssertEqual(thirdStart.minimumDate, added.endTime as Date?)
        let thirdEnd = try tap(running, 2)
        XCTAssertEqual(thirdEnd.maximumDate, checkout)
        try press(running.navigationItem.leftBarButtonItem)
        XCTAssertFalse(context.hasChanges)
        let edit = open(original)
        let first = try tap(edit, 0)
        XCTAssertEqual(first.minimumDate, day.checkInTime as Date?)
        XCTAssertEqual(first.maximumDate, lastEnd.addingTimeInterval(-60))
        let second = try tap(edit, 2)
        XCTAssertEqual(second.maximumDate, added.startTime as Date?)
        XCTAssertEqual(original.endTimeZone, "Europe/Berlin")
        second.date = lastEnd.addingTimeInterval(60)
        second.sendActions(for: .valueChanged)
        XCTAssertEqual(original.endTime as Date?, lastEnd.addingTimeInterval(60))
        let deletion = open(added)
        deletion.tableView(deletion.tableView, didSelectRowAt: IndexPath(row: 0, section: 1))
        XCTAssertTrue(store.savePendingChanges())
        context.reset()
        let saved = try XCTUnwrap(try context.existingObject(with: id) as? DayEntry)
        XCTAssertEqual(saved.sortedPauses.count, 1)
        XCTAssertEqual(saved.sortedPauses.first?.endTime as Date?, lastEnd.addingTimeInterval(60))
        XCTAssertEqual(try context.count(for: NSFetchRequest<Pause>(entityName: "Pause")), 1)
    }

    @MainActor
    func testRunningPauseCanBeSavedWithoutEnd() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let day = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        day.checkOutTime = nil
        let editor = AXPauseViewController(style: .grouped)
        editor.store = store
        editor.currentDayEntry = day
        editor.newPause = true
        editor.loadViewIfNeeded()
        editor.tableView(editor.tableView, didSelectRowAt: IndexPath(row: 0, section: 0))
        let done = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
        XCTAssertTrue(done.isEnabled)
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(done.action), to: done.target, from: done, for: nil))
        XCTAssertTrue(store.savePendingChanges())
        let id = day.objectID
        context.reset()
        let saved = try XCTUnwrap(try context.existingObject(with: id) as? DayEntry)
        XCTAssertEqual(saved.sortedPauses.count, 2)
        XCTAssertEqual(saved.sortedPauses.last?.isCurrentlyRunning, true)
    }

    @MainActor
    func testDayEntryEditor() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let entry = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let basic = Project(context: context)
        basic.name = GlobalConstants.basicGlobalProjectName
        basic.basicProject = true
        basic.defaultProject = true
        basic.active = true
        basic.code = ""
        basic.projectDescription = ""
        context.processPendingChanges()
        XCTAssertTrue(store.savePendingChanges())
        for index in 0...3 {
            let isNew = index == 0
            let editor = AXDayEntryEditViewController()
            editor.store = store
            editor.newDayEntry = isNew
            editor.dayEntry = isNew ? nil : entry
            editor.date = Date(timeIntervalSince1970: 1700000000)
            editor.view.frame = CGRect(x: 0, y: 0, width: 390, height: 900)
            let draft = try XCTUnwrap(editor.dayEntry)
            XCTAssertTrue(draft.managedObjectContext?.parent === context)
            if index >= 2 {
                draft.checkOutTime = nil
                draft.checkOutTimeZone = nil
            }
            if index == 3 { draft.sortedPauses.first?.endTime = nil }
            editor.beginAppearanceTransition(true, animated: false)
            editor.endAppearanceTransition()
            let table = try XCTUnwrap(editor.view.subviews.compactMap { $0 as? UITableView }.first)
            editor.view.layoutIfNeeded()
            table.layoutIfNeeded()
            XCTAssertEqual(table.style, .insetGrouped)
            XCTAssertEqual(table.numberOfSections, isNew ? 3 : 4)
            XCTAssertEqual(table.numberOfRows(inSection: 0), 3)
            XCTAssertEqual(table.numberOfRows(inSection: 1), isNew ? 1 : 2)
            XCTAssertEqual(editor.navigationItem.rightBarButtonItem?.isEnabled, !isNew)
            let checkout = try XCTUnwrap(table.cellForRow(at: IndexPath(row: 2, section: 0)) as? DeletionCell)
            XCTAssertEqual(checkout.isUserInteractionEnabled, index == 1 || index == 2)
            XCTAssertEqual(checkout.customTextLabel.font.fontName, "HelveticaNeue-Light")
            XCTAssertEqual(checkout.customDetailTextLabel.textColor, checkout.isUserInteractionEnabled ? DetailPalette.teal : DetailPalette.secondary)
            XCTAssertEqual(checkout.deletionButton.isHidden, index != 1)
            if isNew {
                draft.project = nil
                let wage = try XCTUnwrap(editor.tableView(table, cellForRowAt: IndexPath(row: 1, section: 2)) as? AXStandardTableViewCell)
                XCTAssertEqual(wage.customTextLabel.text, "Hourly wage".localized)
                XCTAssertFalse(wage.isUserInteractionEnabled)
            }
            let add = try XCTUnwrap(table.cellForRow(at: IndexPath(row: isNew ? 0 : 1, section: 1)))
            XCTAssertEqual(add.isUserInteractionEnabled, index == 1 || index == 2)
            let cancel = try XCTUnwrap(editor.navigationItem.leftBarButtonItem)
            XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(cancel.action), to: cancel.target, from: cancel, for: nil))
            XCTAssertNotNil(entry.checkOutTime)
            XCTAssertNotNil(entry.sortedPauses.first?.endTime)
        }
    }

    @MainActor
    func testDayEntryEditorNavigationAndSave() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let entry = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        entry.checkInTime = entry.checkInTime?.addingTimeInterval(17)
        entry.checkInTimeZone = "Europe/London"
        entry.checkOutTimeZone = "Europe/Berlin"
        let pause = try XCTUnwrap(entry.sortedPauses.first)
        let pauseEnd = try XCTUnwrap(pause.endTime as Date?)
        context.processPendingChanges()
        XCTAssertTrue(store.savePendingChanges())
        let id = entry.objectID
        let editor = AXDayEntryEditViewController()
        editor.store = store
        editor.dayEntry = entry
        let navigation = UINavigationController(rootViewController: editor)
        editor.view.frame = CGRect(x: 0, y: 0, width: 390, height: 900)
        editor.beginAppearanceTransition(true, animated: false)
        editor.endAppearanceTransition()
        editor.view.layoutIfNeeded()
        let table = try XCTUnwrap(editor.view.subviews.compactMap { $0 as? UITableView }.first)
        let draft = try XCTUnwrap(editor.dayEntry)
        func tap(_ section: Int, _ row: Int) {
            editor.tableView(table, didSelectRowAt: IndexPath(row: row, section: section))
            table.layoutIfNeeded()
        }
        tap(0, 1)
        let start = try XCTUnwrap((table.cellForRow(at: IndexPath(row: 2, section: 0)) as? AXDatePickerTableViewCell)?.datePicker)
        XCTAssertEqual(start.datePickerMode, .time)
        XCTAssertEqual(start.preferredDatePickerStyle, .wheels)
        XCTAssertEqual(start.maximumDate, pause.startTime as Date?)
        tap(0, 3)
        let end = try XCTUnwrap((table.cellForRow(at: IndexPath(row: 3, section: 0)) as? AXDatePickerTableViewCell)?.datePicker)
        XCTAssertEqual(end.datePickerMode, .dateAndTime)
        XCTAssertEqual(end.minimumDate, pauseEnd)
        tap(0, 2)
        XCTAssertEqual(table.numberOfRows(inSection: 0), 3)
        tap(1, 0)
        let pauseEditor = try XCTUnwrap(navigation.topViewController as? AXPauseViewController)
        XCTAssertTrue(pauseEditor.currentDayEntry === draft)
        XCTAssertTrue(pauseEditor.currentPause === draft.sortedPauses.first)
        pauseEditor.currentPause?.configure(withEnd: pauseEnd.addingTimeInterval(60))
        XCTAssertEqual(pause.endTime as Date?, pauseEnd)
        navigation.popViewController(animated: false)
        tap(2, 0)
        let note = try XCTUnwrap(navigation.topViewController as? AXNoteViewController)
        XCTAssertEqual(note.textToDisplay, entry.comment)
        note.delegate?.doneChangingComment("New comment")
        navigation.popViewController(animated: false)
        tap(0, 0)
        let projects = try XCTUnwrap(navigation.topViewController as? AXProjectCheckinSettingsViewController)
        XCTAssertTrue(projects.childContext === draft.managedObjectContext)
        XCTAssertTrue(editor.relevantProject() === draft.project)
        navigation.popViewController(animated: false)
        let button = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
        XCTAssertTrue(button.isEnabled)
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(button.action), to: button.target, from: button, for: nil))
        context.reset()
        let saved = try XCTUnwrap(try context.existingObject(with: id) as? DayEntry)
        XCTAssertEqual(saved.comment, "New comment")
        XCTAssertEqual(saved.checkInTimeZone, "Europe/London")
        XCTAssertEqual(saved.checkOutTimeZone, "Europe/Berlin")
        XCTAssertEqual(saved.sortedPauses.first?.endTime as Date?, pauseEnd.addingTimeInterval(60))
        XCTAssertEqual(saved.hourlyWage, 125.75)
        let deletion = AXDayEntryEditViewController()
        deletion.store = store
        deletion.dayEntry = saved
        deletion.loadViewIfNeeded()
        XCTAssertEqual(deletion.deletionPrompt().preferredStyle, .actionSheet)
        deletion.deleteEntry()
        XCTAssertEqual(try context.count(for: NSFetchRequest<DayEntry>(entityName: "DayEntry")), 0)
        XCTAssertEqual(try context.count(for: NSFetchRequest<Pause>(entityName: "Pause")), 0)
    }

    @MainActor
    func testDayEntryEditorNewTimesAndReopen() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let settings = SettingsManager()
        let keys = [SettingConstants.projectsNoProject, SettingConstants.projectsLastProject, SettingConstants.defaultPause]
        let previous = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, previous) { UserDefaults.standard.set(value, forKey: key) }
        }
        settings.isCheckinSettingNoProject = true
        settings.isCheckinSettingLastProject = false
        settings.isDefaultPause = false
        let basic = Project(context: context)
        basic.name = GlobalConstants.basicGlobalProjectName
        basic.basicProject = true
        basic.active = true
        basic.code = ""
        basic.projectDescription = ""
        let previousEntry = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let boundary = try XCTUnwrap(previousEntry.checkOutTime as Date?)
        context.processPendingChanges()
        XCTAssertTrue(store.savePendingChanges())
        let editor = AXDayEntryEditViewController()
        editor.store = store
        editor.newDayEntry = true
        editor.date = boundary.addingTimeInterval(-600)
        let navigation = UINavigationController(rootViewController: editor)
        editor.view.frame = CGRect(x: 0, y: 0, width: 390, height: 900)
        editor.beginAppearanceTransition(true, animated: false)
        editor.endAppearanceTransition()
        editor.view.layoutIfNeeded()
        let table = try XCTUnwrap(editor.view.subviews.compactMap { $0 as? UITableView }.first)
        let draft = try XCTUnwrap(editor.dayEntry)
        func tap(_ section: Int, _ row: Int) {
            editor.tableView(table, didSelectRowAt: IndexPath(row: row, section: section))
            table.layoutIfNeeded()
        }
        tap(0, 1)
        XCTAssertEqual(draft.checkInTime as Date?, boundary)
        let start = try XCTUnwrap((table.cellForRow(at: IndexPath(row: 2, section: 0)) as? AXDatePickerTableViewCell)?.datePicker)
        start.date = boundary.addingTimeInterval(600)
        start.sendActions(for: .valueChanged)
        tap(0, 3)
        let end = try XCTUnwrap((table.cellForRow(at: IndexPath(row: 3, section: 0)) as? AXDatePickerTableViewCell)?.datePicker)
        XCTAssertEqual(end.minimumDate, boundary.addingTimeInterval(660))
        end.date = boundary.addingTimeInterval(3600)
        end.sendActions(for: .valueChanged)
        tap(0, 2)
        tap(2, 1)
        let wage = try XCTUnwrap(navigation.topViewController as? AXHourlyWageViewController)
        XCTAssertTrue(wage.currentDayEntry === draft)
        navigation.popViewController(animated: false)
        func save(_ editor: AXDayEntryEditViewController) throws {
            let button = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
            XCTAssertTrue(button.isEnabled)
            XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(button.action), to: button.target, from: button, for: nil))
        }
        try save(editor)
        context.reset()
        let saved = try XCTUnwrap(store.previousDayEntry(withCheckinLesser: Date()))
        let id = saved.objectID
        XCTAssertEqual(saved.checkInTime as Date?, boundary.addingTimeInterval(600))
        XCTAssertEqual(saved.checkOutTime as Date?, boundary.addingTimeInterval(3600))
        XCTAssertEqual(saved.project?.isBasic, true)
        let reopen = AXDayEntryEditViewController()
        reopen.store = store
        reopen.dayEntry = saved
        reopen.view.frame = editor.view.frame
        reopen.beginAppearanceTransition(true, animated: false)
        reopen.endAppearanceTransition()
        reopen.view.layoutIfNeeded()
        let list = try XCTUnwrap(reopen.view.subviews.compactMap { $0 as? UITableView }.first)
        let checkout = try XCTUnwrap(list.cellForRow(at: IndexPath(row: 2, section: 0)) as? DeletionCell)
        XCTAssertFalse(checkout.deletionButton.isHidden)
        checkout.deletionButton.sendActions(for: .touchUpInside)
        XCTAssertNotNil(saved.checkOutTime)
        try save(reopen)
        context.reset()
        let open = try XCTUnwrap(try context.existingObject(with: id) as? DayEntry)
        XCTAssertNil(open.checkOutTime)
        XCTAssertNil(open.checkOutTimeZone)
    }

    @MainActor
    func testDayEntryEditorDefaultPauseOnCheckout() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let settings = SettingsManager()
        let keys = [SettingConstants.defaultPause, SettingConstants.defaultPauseStart, SettingConstants.defaultPauseEnd]
        let previous = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, previous) { UserDefaults.standard.set(value, forKey: key) }
        }
        let calendar = Calendar.current
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 5, day: 14, hour: 8)))
        settings.isDefaultPause = true
        settings.defaultPauseStart = date.addingTimeInterval(4 * 3600)
        settings.defaultPauseEnd = date.addingTimeInterval(4 * 3600 + 1800)
        let project = try XCTUnwrap(BackupCodec(context: context).decode(project(), entity: "Project") as? Project)
        let item = DayEntry(context: context)
        item.configure(withStart: date)
        item.project = project
        item.hourlyWage = 80
        item.comment = ""
        context.processPendingChanges()
        XCTAssertTrue(store.savePendingChanges())
        let id = item.objectID
        for _ in 0..<2 {
            let editor = AXDayEntryEditViewController()
            editor.store = store
            editor.dayEntry = try XCTUnwrap(try context.existingObject(with: id) as? DayEntry)
            editor.beginAppearanceTransition(true, animated: false)
            editor.endAppearanceTransition()
            let draft = try XCTUnwrap(editor.dayEntry)
            if draft.checkOutTime == nil { draft.configure(withEnd: date.addingTimeInterval(9 * 3600)) }
            let done = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
            XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(done.action), to: done.target, from: done, for: nil))
            context.reset()
            let saved = try XCTUnwrap(try context.existingObject(with: id) as? DayEntry)
            XCTAssertEqual(saved.sortedPauses.count, 1)
            XCTAssertEqual(saved.sortedPauses.first?.minutesPaused(), 30)
        }
    }

    @MainActor
    func testEntryListAndDetails() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let item = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let date = try XCTUnwrap(item.checkInTime as Date?)
        let open = DayEntry(context: context)
        open.configure(withStart: date.addingTimeInterval(14400))
        open.project = item.project
        open.comment = "Test\nKommentar"
        open.hourlyWage = 110
        context.processPendingChanges()
        XCTAssertTrue(store.savePendingChanges())
        let frame = CGRect(x: 0, y: 0, width: 390, height: 760)
        let list = AXDayEntriesListViewController()
        list.store = store
        list.date = date
        list.working = true
        list.view.frame = frame
        list.view.layoutIfNeeded()
        let table = try XCTUnwrap(list.view.subviews.compactMap { $0 as? UITableView }.first)
        list.refresh()
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfSections, 1)
        let first = IndexPath(row: 0, section: 0)
        let work = try XCTUnwrap(table.cellForRow(at: first) as? AXSummaryRegularTableViewCell)
        XCTAssertEqual(work.customTextLabel.text, "Work day".localized)
        list.working = false
        list.entries = [item, open]
        list.refresh()
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfSections, 2)
        XCTAssertEqual(table.numberOfRows(inSection: 1), 2)
        let off = try XCTUnwrap(table.cellForRow(at: first) as? AXSummaryRegularTableViewCell)
        XCTAssertEqual(off.customTextLabel.text, "Day off".localized)
        let path = IndexPath(row: 0, section: 1)
        let cell = try XCTUnwrap(table.cellForRow(at: path) as? DayEntryTableViewCell)
        XCTAssertEqual(cell.customDetailTextLabel.text, item.netHoursDisplayValue)
        XCTAssertEqual(cell.projectTextLabel.text, item.project?.displayName())
        XCTAssertEqual(cell.colorView.backgroundColor, item.project?.color)
        let running = try XCTUnwrap(table.cellForRow(at: IndexPath(row: 1, section: 1)) as? DayEntryTableViewCell)
        XCTAssertEqual(running.customDetailTextLabel.text, "")
        XCTAssertNil(table.delegate?.tableView?(table, trailingSwipeActionsConfigurationForRowAt: first) ?? nil)
        let swipe = table.delegate?.tableView?(table, trailingSwipeActionsConfigurationForRowAt: path) ?? nil
        XCTAssertEqual(swipe?.performsFirstActionWithFullSwipe, false)

        let details = AXDayEntryDetailsTableViewController(style: .grouped)
        details.store = store
        details.dayEntry = item
        details.view.frame = frame
        details.beginAppearanceTransition(true, animated: false)
        details.endAppearanceTransition()
        let values = try XCTUnwrap(details.tableView)
        values.layoutIfNeeded()
        XCTAssertEqual(values.numberOfSections, 3)
        XCTAssertEqual((0...2).map { values.numberOfRows(inSection: $0) }, [4, 2, 1])
        XCTAssertEqual(details.toolbarItems?.count, 4)
        XCTAssertEqual(details.toolbarItems?[2].isEnabled, false)
        XCTAssertEqual(details.toolbarItems?[3].isEnabled, true)
        let summary = try XCTUnwrap(values.cellForRow(at: IndexPath(row: 0, section: 2)) as? AXDayEntrySummaryTableViewCell)
        XCTAssertEqual(summary.grossTimeLabel.text, item.hoursDisplayValue)
        XCTAssertEqual(summary.netTimeLabel.text, item.netHoursDisplayValue)
        XCTAssertEqual(summary.salaryLabel.text, item.incomeWithCurrencyDisplayValue)
    }

    @MainActor
    func testDayListNavigationAndLiveSummary() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let first = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let start = try XCTUnwrap(first.checkInTime as Date?)
        let excluded = Project(context: context)
        excluded.name = "Excluded"
        excluded.code = ""
        excluded.projectDescription = ""
        excluded.filterActive = false
        let hidden = DayEntry(context: context)
        hidden.project = excluded
        hidden.configure(withStart: start.addingTimeInterval(12000))
        hidden.configure(withEnd: start.addingTimeInterval(12600))
        let open = DayEntry(context: context)
        open.configure(withStart: start.addingTimeInterval(14400))
        open.hourlyWage = 110
        open.project = first.project
        context.processPendingChanges()
        XCTAssertTrue(store.savePendingChanges())
        let list = AXDayEntriesListViewController()
        list.store = store
        list.entries = [first, open]
        list.date = start
        let navigation = UINavigationController(rootViewController: list)
        list.view.frame = CGRect(x: 0, y: 0, width: 390, height: 760)
        list.view.layoutIfNeeded()
        let table = try XCTUnwrap(list.view.subviews.compactMap { $0 as? UITableView }.first)
        let path = IndexPath(row: 0, section: 1)
        list.tableView(table, didSelectRowAt: path)
        let details = try XCTUnwrap(navigation.topViewController as? AXDayEntryDetailsTableViewController)
        XCTAssertTrue(details.dayEntry === first)
        XCTAssertTrue(details.hidesBottomBarWhenPushed)
        details.view.frame = list.view.frame
        details.beginAppearanceTransition(true, animated: false)
        details.endAppearanceTransition()
        func press(_ index: Int) throws {
            let item = try XCTUnwrap(details.toolbarItems?[index])
            XCTAssertTrue(item.isEnabled)
            XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(item.action), to: item.target, from: item, for: nil))
            details.tableView.layoutIfNeeded()
        }
        try press(3)
        XCTAssertTrue(details.dayEntry === open)
        XCTAssertEqual(details.toolbarItems?[3].isEnabled, false)
        let summaryPath = IndexPath(row: 0, section: 2)
        let summary = try XCTUnwrap(details.tableView.cellForRow(at: summaryPath) as? AXDayEntrySummaryTableViewCell)
        XCTAssertNotEqual(summary.grossTimeLabel.text, "-")
        let now = try XCTUnwrap(open.checkInTime as Date?).addingTimeInterval(3600)
        details.updateClock(summary, entry: open, now: now)
        XCTAssertEqual(summary.grossTimeLabel.text, NSNumber(value: 1).displayTime)
        XCTAssertEqual(summary.netTimeLabel.text, NSNumber(value: 1).displayTime)
        let income = try XCTUnwrap(NumberFormatter.reportFormatter(cached: true).string(from: open.income(withMinutesWorked: 60)))
        XCTAssertEqual(summary.salaryLabel.text, income + " " + SettingsManager().currencyIso)
        try press(2)
        XCTAssertTrue(details.dayEntry === first)
        XCTAssertEqual(details.toolbarItems?[2].isEnabled, false)
        let closed = try XCTUnwrap(details.tableView.cellForRow(at: summaryPath) as? AXDayEntrySummaryTableViewCell)
        XCTAssertEqual(closed.netTimeLabel.text, first.netHoursDisplayValue)
        first.comment = "Changed in editor"
        XCTAssertTrue(store.savePendingChanges())
        details.tableView.layoutIfNeeded()
        let notes = try XCTUnwrap(details.tableView.cellForRow(at: IndexPath(row: 1, section: 0)) as? AXStandardTableViewCell)
        XCTAssertEqual(notes.customDetailTextLabel.text, first.comment)
        details.beginAppearanceTransition(false, animated: false)
        details.endAppearanceTransition()
        XCTAssertTrue(navigation.isToolbarHidden)
    }

    @MainActor
    func testDayListSwipeDeletesOnlySelectedEntry() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let first = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let other = DayEntry(context: context)
        other.configure(withStart: Date().addingTimeInterval(-3600))
        other.project = first.project
        other.hourlyWage = 100
        context.processPendingChanges()
        XCTAssertTrue(store.savePendingChanges())
        let otherID = other.objectID
        let list = AXDayEntriesListViewController()
        list.store = store
        list.date = try XCTUnwrap(first.checkInTime as Date?)
        list.entries = [first, other]
        list.view.frame = CGRect(x: 0, y: 0, width: 390, height: 760)
        list.view.layoutIfNeeded()
        let table = try XCTUnwrap(list.view.subviews.compactMap { $0 as? UITableView }.first)
        let path = IndexPath(row: 0, section: 1)
        let configuration = try XCTUnwrap(list.tableView(table, trailingSwipeActionsConfigurationForRowAt: path))
        let action = try XCTUnwrap(configuration.actions.first)
        var deleted = false
        action.handler(action, table) { deleted = $0 }
        XCTAssertTrue(deleted)
        XCTAssertEqual(table.numberOfRows(inSection: 1), 1)
        XCTAssertEqual(list.entries?.first?.objectID, otherID)
        XCTAssertEqual(try context.count(for: NSFetchRequest<Pause>(entityName: "Pause")), 0)
        XCTAssertEqual(try context.count(for: NSFetchRequest<DayEntry>(entityName: "DayEntry")), 1)
        list.tableView(table, commit: .delete, forRowAt: path)
        XCTAssertEqual(table.numberOfSections, 1)
        XCTAssertEqual(try context.count(for: NSFetchRequest<DayEntry>(entityName: "DayEntry")), 0)
        XCTAssertFalse(context.hasChanges)
        let vacation = DayType(context: context)
        vacation.vacation = true
        list.dayType = vacation
        list.refresh()
        table.layoutIfNeeded()
        let header = try XCTUnwrap(table.cellForRow(at: IndexPath(row: 0, section: 0)) as? AXSummaryRegularTableViewCell)
        XCTAssertEqual(header.customTextLabel.text, vacation.title)
        XCTAssertEqual(header.customImageView.image, vacation.image)
    }

    @MainActor
    func testEntryDetailsCopyPresentation() throws {
        final class Presenter: UIViewController {
            var destination: UIViewController?
            override func present(_ viewControllerToPresent: UIViewController, animated: Bool,
                                  completion: (() -> Void)? = nil) {
                destination = viewControllerToPresent
                viewControllerToPresent.loadViewIfNeeded()
                (viewControllerToPresent as? UINavigationController)?.topViewController?.loadViewIfNeeded()
                completion?()
            }
        }
        let context = try makeContext()
        let item = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let presenter = Presenter()
        AXDayEntryDetailsTableViewController.presentCopy(for: item, from: presenter)
        let navigation = try XCTUnwrap(presenter.destination as? UINavigationController)
        XCTAssertEqual(navigation.modalPresentationStyle, .formSheet)
        let copy = try XCTUnwrap(navigation.topViewController as? AXCpyViewController)
        XCTAssertTrue(copy.currentDayEntry === item)
        XCTAssertEqual(copy.datePicker.date, item.checkInTime?.addingDays(1))
        item.checkOutTime = nil
        AXDayEntryDetailsTableViewController.presentCopy(for: item, from: presenter)
        let warning = try XCTUnwrap(presenter.destination as? UIAlertController)
        XCTAssertEqual(warning.message, "You cannot copy an incomplete entry.".localized)
    }

    @MainActor
    func testCopyAndProjectViews() throws {
        let context = try makeContext()
        let item = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let parent = try XCTUnwrap(item.project)
        let child = Project(context: context)
        child.name = "Alpha"
        child.parent = parent
        let request = NSFetchRequest<Project>(entityName: "Project")
        request.predicate = NSPredicate(format: "parent == nil")
        request.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        let results = NSFetchedResultsController(fetchRequest: request, managedObjectContext: context,
                                                 sectionNameKeyPath: nil, cacheName: nil)
        try results.performFetch()
        let spy = ProjectSelectionSpy(child)
        let controller = AXProjectCheckinSettingsViewController()
        controller.projectSelectionDelegate = spy
        controller.childContext = context
        controller.setValue(results, forKey: "fetchedResultsController")
        let frame = CGRect(x: 0, y: 0, width: 390, height: 760)
        controller.view.frame = frame
        controller.view.layoutIfNeeded()
        let table = try XCTUnwrap(controller.value(forKey: "tableView") as? UITableView)
        table.reloadData()
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 1), 2)
        let path = IndexPath(row: 0, section: 1)
        table.delegate?.tableView?(table, didSelectRowAt: path)
        table.layoutIfNeeded()
        XCTAssertEqual(table.numberOfRows(inSection: 1), 1)
        let row = try XCTUnwrap(table.cellForRow(at: path) as? ColorSimpleProjectListTableViewCell)
        let button = try XCTUnwrap(row.getExpandButton())
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(table.numberOfRows(inSection: 1), 2)
        XCTAssertTrue(controller.getSelectedProject() === child)
        let scene = UIStoryboard(name: "MainStoryboard", bundle: nil).instantiateViewController(withIdentifier: "CopyNavigationController")
        let copy = try XCTUnwrap((scene as? UINavigationController)?.topViewController as? AXCpyViewController)
        copy.currentDayEntry = item
        copy.view.frame = frame
        copy.datePicker.date = try XCTUnwrap(item.checkInTime?.addingDays(1))
        copy.view.layoutIfNeeded()
        XCTAssertEqual(copy.datePicker.datePickerMode, .date)
        XCTAssertNotNil(copy.datePicker.maximumDate)
    }

    @MainActor
    func testCopyPreservesDurationAndPausesAcrossDaylightSaving() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let source = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        context.processPendingChanges()
        XCTAssertTrue(store.savePendingChanges())
        let sourceID = source.objectID
        let projectID = source.project?.objectID
        let originalStart = try XCTUnwrap(source.checkInTime as Date?)
        let target = try XCTUnwrap(source.checkInTime?.addingDays(2))
        let controller = AXCpyViewController()
        controller.store = store
        controller.currentDayEntry = source
        let (draft, copy) = try controller.prepareCopy(on: target)
        XCTAssertTrue(copy.managedObjectContext === draft)
        XCTAssertTrue(draft.parent === context)
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(copy.project?.objectID, projectID)
        XCTAssertEqual(copy.comment, source.comment)
        XCTAssertEqual(copy.hourlyWage, source.hourlyWage)
        XCTAssertEqual(copy.checkInTimeZone, source.checkInTimeZone)
        XCTAssertEqual(copy.checkOutTimeZone, source.checkOutTimeZone)
        let start = try XCTUnwrap(copy.checkInTime as Date?)
        XCTAssertEqual(start, originalStart.updateDayMonthYearComponent(withDate: target))
        XCTAssertEqual(copy.checkOutTime?.timeIntervalSince(start), source.checkOutTime?.timeIntervalSince(originalStart))
        let originalPause = try XCTUnwrap(source.sortedPauses.first)
        let newPause = try XCTUnwrap(copy.sortedPauses.first)
        XCTAssertNotEqual(newPause.objectID, originalPause.objectID)
        XCTAssertEqual(newPause.startTime?.timeIntervalSince(start), originalPause.startTime?.timeIntervalSince(originalStart))
        XCTAssertEqual(newPause.minutesPaused(), originalPause.minutesPaused())
        XCTAssertEqual(newPause.startTimeZone, originalPause.startTimeZone)
        XCTAssertEqual(newPause.endTimeZone, originalPause.endTimeZone)
        XCTAssertTrue(AXUtility.acceptDraft(draft, store: store, from: controller, afterSave: nil))
        context.reset()
        let saved = try XCTUnwrap(store.nextDayEntry(withCheckinEqualGreater: start))
        XCTAssertNotEqual(saved.objectID, sourceID)
        XCTAssertEqual(saved.checkInTime as Date?, start)
        XCTAssertEqual(saved.sortedPauses.count, 1)
        XCTAssertEqual(saved.project?.objectID, projectID)
        let original = try XCTUnwrap(try context.existingObject(with: sourceID) as? DayEntry)
        XCTAssertEqual(original.checkInTime as Date?, originalStart)
        XCTAssertEqual(original.sortedPauses.count, 1)
        controller.currentDayEntry = original
        XCTAssertThrowsError(try controller.prepareCopy(on: target)) { error in
            XCTAssertEqual(error as? AXCpyViewController.CopyFailure, .overlap)
        }
        XCTAssertEqual(try context.count(for: NSFetchRequest<DayEntry>(entityName: "DayEntry")), 2)
    }

    @MainActor
    func testCopyRejectsOpenHiddenAndFutureConflicts() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let source = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        let target = try XCTUnwrap(source.checkInTime?.addingDays(3))
        let blocked = DayEntry(context: context)
        blocked.project = source.project
        blocked.project?.filterActive = false
        blocked.hourlyWage = 80
        blocked.configure(withStart: target.addingTimeInterval(-3600))
        context.processPendingChanges()
        XCTAssertTrue(store.savePendingChanges())
        let controller = AXCpyViewController()
        controller.store = store
        controller.currentDayEntry = source
        XCTAssertThrowsError(try controller.prepareCopy(on: target)) { error in
            XCTAssertEqual(error as? AXCpyViewController.CopyFailure, .overlap)
        }
        XCTAssertThrowsError(try controller.prepareCopy(on: target, now: target)) { error in
            XCTAssertEqual(error as? AXCpyViewController.CopyFailure, .future)
        }
        controller.currentDayEntry = blocked
        XCTAssertThrowsError(try controller.prepareCopy(on: target)) { error in
            XCTAssertEqual(error as? AXCpyViewController.CopyFailure, .incomplete)
        }
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(try context.count(for: NSFetchRequest<DayEntry>(entityName: "DayEntry")), 2)
        XCTAssertEqual(try context.count(for: NSFetchRequest<Pause>(entityName: "Pause")), 1)
    }

    @MainActor
    func testLiveActionsFollowRecordingState() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let item = try XCTUnwrap(BackupCodec(context: context).decode(project(), entity: "Project") as? Project)
        try context.save()
        defer { context.reset() }
        let board = UIStoryboard(name: "MainStoryboard", bundle: nil)
        let live = try XCTUnwrap(board.instantiateViewController(withIdentifier: "AXMainViewController") as? AXMainViewController)
        live.store = store
        let animations = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animations) }
        let dismiss = try showTestController(live)
        defer { dismiss() }
        live.view.layoutIfNeeded()
        func button(_ name: String) throws -> AXRoundButton {
            let buttons = live.view.subviews.compactMap { $0 as? AXRoundButton }
            let control = try XCTUnwrap(buttons.first { $0.accessibilityIdentifier == "live." + name })
            XCTAssertNotNil(control.currentImage)
            XCTAssertFalse(control.actions(forTarget: live, forControlEvent: .touchUpInside)?.isEmpty ?? true)
            return control
        }
        let check = try button("check")
        let pause = try button("pause")
        let note = try button("note")
        let projectButton = try button("project")
        XCTAssertEqual(check.accessibilityLabel, "Check-In".localized)
        XCTAssertEqual(pause.alpha, 0)
        XCTAssertEqual(note.alpha, 0)
        XCTAssertFalse(projectButton.isHidden)
        XCTAssertTrue(check.point(inside: CGPoint(x: check.bounds.midX, y: check.bounds.maxY + 12), with: nil))
        XCTAssertLessThan(check.frame.maxY + 26, projectButton.frame.minY)

        live.triggerCheckIn(on: item)
        let entry = try XCTUnwrap(store.previousDayEntry(withCheckinLesser: Date().addingTimeInterval(60)))
        entry.checkInTime = Date().addingTimeInterval(-3600) as NSDate
        XCTAssertTrue(entry.project === item)
        XCTAssertEqual(check.accessibilityLabel, "Check-Out".localized)
        XCTAssertFalse(pause.isHidden || note.isHidden)
        XCTAssertLessThan(pause.frame.maxX, check.frame.minX)
        XCTAssertLessThan(check.frame.maxX, note.frame.minX)
        live.doneChangingComment("Live")
        pause.sendActions(for: .touchUpInside)
        let activePause = try XCTUnwrap(entry.lastSortedPause)
        activePause.startTime = Date().addingTimeInterval(-180) as NSDate
        XCTAssertEqual(pause.accessibilityLabel, "Continue".localized)
        XCTAssertEqual(check.alpha, 0)
        XCTAssertFalse(note.isHidden || projectButton.isHidden)
        pause.sendActions(for: .touchUpInside)
        XCTAssertNotNil(activePause.endTime)
        XCTAssertEqual(check.alpha, 1)
        check.sendActions(for: .touchUpInside)
        try context.save()
        XCTAssertNotNil(entry.checkOutTime)
        XCTAssertEqual(entry.comment, "Live")
        XCTAssertEqual(check.accessibilityLabel, "Check-In".localized)
        XCTAssertEqual(pause.alpha, 0)
        XCTAssertEqual(note.alpha, 0)
    }

    @MainActor
    func testLiveCounterPagesAndProjectButton() throws {
        let board = UIStoryboard(name: "MainStoryboard", bundle: nil)
        let live = try XCTUnwrap(board.instantiateViewController(withIdentifier: "AXMainViewController") as? AXMainViewController)
        let dismiss = try showTestController(live)
        defer { dismiss() }
        live.view.layoutIfNeeded()
        let pages = try XCTUnwrap(live.value(forKey: "pageControl") as? UIPageControl)
        let scroll = try XCTUnwrap(live.value(forKey: "scrollView") as? UIScrollView)
        XCTAssertEqual(pages.numberOfPages, 4)
        XCTAssertGreaterThan(scroll.bounds.width, 0)
        XCTAssertEqual(scroll.contentSize.width, scroll.bounds.width * 4, accuracy: 0.1)
        scroll.contentOffset.x = scroll.bounds.width * 2
        live.scrollViewDidScroll(scroll)
        XCTAssertEqual(pages.currentPage, 2)
        XCTAssertEqual(live.view.subviews.filter { $0 is AXRoundButton }.count, 4)
        XCTAssertTrue(live.canBecomeFirstResponder)
    }

    @MainActor
    func testReportSegmentsAndPeriodNavigation() throws {
        let board = UIStoryboard(name: "MainStoryboard", bundle: nil)
        let report = try XCTUnwrap(board.instantiateViewController(withIdentifier: "AXSummaryCalendarViewController") as? AXSummaryCalendarViewController)
        let calendar = Calendar.defaultCalendar(isStatic: true)
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 12, day: 30)))
        report.selectedDateViewModel = SelectedDateViewModel(date: date)
        let dismiss = try showTestController(report)
        defer { dismiss() }
        let control = try XCTUnwrap(report.value(forKey: "calendarSegmentedControl") as? UISegmentedControl)
        func select(_ index: Int) {
            control.selectedSegmentIndex = index
            control.sendActions(for: .valueChanged)
        }
        let enabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(enabled) }
        let next = try XCTUnwrap(report.value(forKey: "nextButton") as? UIButton)
        let previous = try XCTUnwrap(report.value(forKey: "previousButton") as? UIButton)
        XCTAssertNotNil(report.navigationItem.rightBarButtonItem?.image)
        select(0)
        next.sendActions(for: .touchUpInside)
        XCTAssertEqual(report.selectedDateViewModel.currentlySelectedDate, calendar.date(byAdding: .day, value: 7, to: date))
        previous.sendActions(for: .touchUpInside)
        XCTAssertEqual(report.selectedDateViewModel.currentlySelectedDate, date)
        select(1)
        report.navigateForward(true)
        let january = report.selectedDateViewModel.currentlySelectedDate
        XCTAssertEqual(calendar.component(.month, from: january), 1)
        XCTAssertEqual(calendar.component(.day, from: january), 1)
        select(2)
        report.navigateForward(false)
        XCTAssertEqual(calendar.component(.year, from: report.selectedDateViewModel.currentlySelectedDate), 2024)
        select(3)
        XCTAssertTrue(report.children.contains { $0 is AXProjectsSummaryViewController })
        select(0)
        XCTAssertFalse(report.children.contains { $0 is AXProjectsSummaryViewController })
        XCTAssertNotNil(report.calculationResult)
    }

    @MainActor
    func testInputCellKeyboardAndDoneAction() throws {
        final class Delegate: NSObject, AXNumbersTextFieldTableViewCellProtocol {
            var count = 0
            func donePressed() { count += 1 }
        }
        let delegate = Delegate()
        let number = try loadedCell(AXNumbersTextFieldTableViewCell.self)
        number.delegate = delegate
        XCTAssertEqual(number.textField.keyboardType, .decimalPad)
        XCTAssertTrue(number.textField.adjustsFontForContentSizeCategory)
        number.isUserInteractionEnabled = false
        XCTAssertFalse(number.customTextLabel.isEnabled)
        XCTAssertEqual(number.textField.textColor, .lightGray)
        number.isUserInteractionEnabled = true
        XCTAssertTrue(number.customTextLabel.isEnabled)
        XCTAssertEqual(number.textField.textColor, .black)
        let toolbar = try XCTUnwrap(number.textField.inputAccessoryView as? UIToolbar)
        let done = try XCTUnwrap(toolbar.items?.last)
        let action = try XCTUnwrap(done.action)
        XCTAssertTrue(UIApplication.shared.sendAction(action, to: done.target, from: done, for: nil))
        XCTAssertEqual(delegate.count, 1)
        let email = try loadedCell(AXTextFieldTableViewCell.self)
        XCTAssertEqual(email.textField.keyboardType, .emailAddress)
        XCTAssertEqual(email.textField.autocorrectionType, .no)
        XCTAssertEqual(email.textField.clearButtonMode, .whileEditing)
        let text = try loadedCell(AXTextViewTableViewCell.self)
        XCTAssertNotNil(text.textView)
        let picker = try loadedCell(AXDatePickerTableViewCell.self)
        XCTAssertEqual(picker.datePicker.locale?.identifier, Locale.current.identifier)
    }

    @MainActor
    private func loadedCell<Cell: UITableViewCell>(_ type: Cell.Type) throws -> Cell {
        let nib = UINib(nibName: String(describing: type), bundle: Bundle(for: type))
        return try XCTUnwrap(nib.instantiate(withOwner: nil).first as? Cell)
    }

    @MainActor
    func testFilterHighlightAndExpansionReuse() throws {
        let filter = try loadedCell(AXProjectFilterCell.self)
        filter.colorView.backgroundColor = .orange
        filter.setHighlighted(true, animated: false)
        XCTAssertEqual(filter.colorView.backgroundColor, .orange)
        filter.setHighlighted(false, animated: false)
        filter.setSelected(true, animated: false)
        XCTAssertEqual(filter.colorView.backgroundColor, .orange)
        let summary = try loadedCell(AXSummaryAllTableViewCell.self)
        let regular = try loadedCell(AXSummaryRegularTableViewCell.self)
        filter.setExpandable(true)
        summary.setExpandable(true)
        regular.setExpandable(true)
        let cells: [UITableViewCell & AXExpandableCell] = [filter, summary, regular]
        for cell in cells {
            cell.setSecondaryColor(.lightGray)
            cell.setExpanded(true)
            cell.layoutIfNeeded()
            cell.addIndicatorView()
            cell.addIndicatorView()
            let indicators = cell.contentView.subviews.compactMap { $0 as? AXExpansionIndicatorView }
            XCTAssertEqual(indicators.count, 1)
            XCTAssertEqual(indicators.first?.indicatorColor, .lightGray)
            cell.prepareForReuse()
            XCTAssertFalse(cell.isExpanded())
            XCTAssertFalse(cell.contentView.subviews.contains { $0 is AXExpansionIndicatorView })
        }
        let width = try XCTUnwrap(summary.accessoryView).bounds.width
        summary.setExpandable(false)
        XCTAssertFalse(summary.isExpandable())
        XCTAssertFalse(summary.accessoryView is UIButton)
        XCTAssertEqual(summary.accessoryView?.bounds.width, width)
    }

    @MainActor
    func testLiveRoundButtonStatesAndSize() throws {
        let button = AXRoundButton(frame: CGRect(x: 0, y: 0, width: 70, height: 70), color: .blue, backgroundColor: .white)
        button.setImage(try XCTUnwrap(UIImage(named: "Check-In")), for: .normal)
        XCTAssertNotNil(button.image(for: .highlighted))
        XCTAssertNotNil(button.image(for: .disabled))
        XCTAssertEqual(button.layer.cornerRadius, 35)
        button.frame.size = CGSize(width: 65, height: 65)
        XCTAssertEqual(button.layer.cornerRadius, 32.5)
        button.isHighlighted = true
        let highlighted = try XCTUnwrap(button.layer.borderColor)
        button.isHighlighted = false
        XCTAssertEqual(button.layer.borderColor, UIColor.blue.cgColor)
        button.isEnabled = false
        XCTAssertEqual(button.layer.borderColor, highlighted)
        button.isEnabled = true
        button.signalColor = .red
        XCTAssertEqual(button.layer.borderColor, UIColor.red.cgColor)
    }

    func testDecimalDisplayKeepsHalfUpRounding() {
        let formatter = NumberFormatter.reportFormatter(cached: false)
        for (input, expected) in [("2.5555555", "2.56"), ("1.005", "1.01"), ("-1.005", "-1.01"), ("0.0049", "0"),
                                  ("1234567.895", "1234567.90"), ("99.999", "100"), ("-9999999.995", "-10000000")] {
            let number = NSDecimalNumber(string: input)
            XCTAssertEqual(number.stringValueNumberFormatted(), formatter.string(from: NSDecimalNumber(string: expected)))
        }
    }

    @MainActor
    func testLegacyIconRenderingAndScale() throws {
        let background = UIImage.solidColor(.orange, width: 1, height: 1)
        XCTAssertEqual(background.size, CGSize(width: 20, height: 20))
        XCTAssertEqual(background.scale, 1)
        let icon = try XCTUnwrap(UIImage(named: "Check-In"))
        let scaled = icon.scaledForAXTimes(to: CGSize(width: 19, height: 28))
        XCTAssertEqual(scaled.size, CGSize(width: 19, height: 28))
        XCTAssertEqual(scaled.scale, 1)
        let normal = icon.withBurnTint(.red)
        let muted = icon.withBurnTint(UIColor.black.withAlphaComponent(0.1))
        XCTAssertEqual(normal.size, icon.size)
        XCTAssertNotEqual(try XCTUnwrap(normal.pngData()), try XCTUnwrap(muted.pngData()))
    }

    @MainActor
    func testTableCheckmarkIsExclusiveAcrossSections() throws {
        final class Source: NSObject, UITableViewDataSource {
            func numberOfSections(in tableView: UITableView) -> Int { 2 }
            func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 2 }
            func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
                UITableViewCell(style: .default, reuseIdentifier: nil)
            }
        }
        let source = Source()
        let table = UITableView(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        table.dataSource = source
        defer { withExtendedLifetime(source) {} }
        table.reloadData()
        table.layoutIfNeeded()
        let first = IndexPath(row: 1, section: 0)
        let second = IndexPath(row: 0, section: 1)
        let old = try XCTUnwrap(table.cellForRow(at: first))
        let new = try XCTUnwrap(table.cellForRow(at: second))
        XCTAssertTrue(table.toggleCheckmark(first))
        XCTAssertEqual(old.accessoryType, .checkmark)
        XCTAssertFalse(table.toggleCheckmark(first))
        new.isSelected = true
        XCTAssertTrue(table.toggleCheckmark(second))
        XCTAssertFalse(new.isSelected)
        XCTAssertEqual(old.accessoryType, .none)
        XCTAssertEqual(new.accessoryType, .checkmark)
    }

    @MainActor
    func testEmbeddedControllerTracksSizeAndFindsMenu() {
        let root = AXRootViewController()
        let parent = UIViewController()
        root.contentViewController = parent
        root.leftMenuViewController = UIViewController()
        root.loadViewIfNeeded()
        let container = UIView(frame: CGRect(x: 10, y: 20, width: 300, height: 400))
        parent.view.addSubview(container)
        let child = UIViewController()
        parent.embed(child, in: container, useAutoLayout: true)
        XCTAssertTrue(child.parent === parent)
        XCTAssertTrue(child.sideMenuViewController === root)
        XCTAssertEqual(child.view.frame, container.bounds)
        container.frame.size = CGSize(width: 320, height: 480)
        container.layoutIfNeeded()
        XCTAssertEqual(child.view.frame, container.bounds)
        parent.detach(child)
        XCTAssertNil(child.parent)
        XCTAssertNil(child.view.superview)
        XCTAssertNil(child.sideMenuViewController)
    }

    @MainActor
    func testReportFilesForAllSegments() throws {
        let board = UIStoryboard(name: "MainStoryboard", bundle: nil)
        let report = try XCTUnwrap(board.instantiateViewController(withIdentifier: "AXSummaryCalendarViewController") as? AXSummaryCalendarViewController)
        let calendar = Calendar.defaultCalendar(isStatic: true)
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 1, day: 3)))
        report.selectedDateViewModel = SelectedDateViewModel(date: date)
        let dismiss = try showTestController(report)
        defer { dismiss() }
        let segments = try XCTUnwrap(report.value(forKey: "calendarSegmentedControl") as? UISegmentedControl)
        for index in 0..<4 {
            segments.selectedSegmentIndex = index
            segments.sendActions(for: .valueChanged)
            let share = try report.makeReportShare()
            let attachment = try share.writeAttachment()
            defer { attachment.remove() }
            XCTAssertEqual(attachment.url.lastPathComponent, share.filename)
            XCTAssertTrue(share.filename.hasSuffix(".csv"))
            XCTAssertTrue(share.filename.contains(try XCTUnwrap(segments.titleForSegment(at: index))))
            XCTAssertEqual(share.recipient, SettingsManager().exportEmail)
            XCTAssertTrue(share.subject.contains("Report".localized))
            XCTAssertTrue(share.body.contains("aXimilate Technology GmbH"))
            XCTAssertFalse(share.data.isEmpty)
            XCTAssertEqual(try Data(contentsOf: attachment.url), share.data)
            if index == 0 {
                let week = (date as NSDate).formattedWeek()
                XCTAssertTrue(share.subject.hasSuffix(week))
                XCTAssertTrue(share.filename.hasSuffix(week.replacingOccurrences(of: "/", with: "-") + ".csv"))
            }
        }
    }

    @MainActor
    func testShareActivitiesAndTemporaryFileIsolation() throws {
        let csv = "Projekt;Kommentar\nÄÖÜ;\"Test, Bericht\"\n"
        let report = ReportShare(data: Data(csv.utf8), filename: "Bericht_1/2024.csv",
                                 recipient: "test@example.org", subject: "Bericht 1/2024", body: "Test")
        let first = try report.writeAttachment()
        defer { first.remove() }
        let second = try report.writeAttachment()
        defer { second.remove() }
        XCTAssertNotEqual(first.url, second.url)
        XCTAssertEqual(first.url.lastPathComponent, "Bericht_1-2024.csv")
        XCTAssertTrue(first.matches(first.items))
        XCTAssertFalse(first.matches(second.items))
        XCTAssertEqual(first.items.first as? URL, first.url)
        XCTAssertEqual(first.items.last as? String, csv)
        XCTAssertEqual(first.items.compactMap { $0 as? Data }, [report.data])
        let mail = AXActivityMail(file: first)
        let message = AXActivityMessages(file: first)
        XCTAssertEqual(mail.activityTitle, "Mail".localized)
        XCTAssertEqual(message.activityTitle, "Message".localized)
        XCTAssertNotNil(mail.activityImage)
        XCTAssertNotNil(message.activityImage)
        XCTAssertFalse(mail.canPerform(withActivityItems: second.items))
        XCTAssertFalse(message.canPerform(withActivityItems: second.items))
        XCTAssertEqual(mail.canPerform(withActivityItems: first.items), MFMailComposeViewController.canSendMail())
        XCTAssertEqual(message.canPerform(withActivityItems: first.items),
                       MFMessageComposeViewController.canSendText() && MFMessageComposeViewController.canSendAttachments())
        let sheet = try report.makeSheet(anchor: nil)
        XCTAssertTrue(sheet.excludedActivityTypes?.contains(.mail) == true)
        XCTAssertTrue(sheet.excludedActivityTypes?.contains(.message) == true)
        sheet.completionWithItemsHandler?(nil, false, nil, nil)
        first.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.url.path))
        XCTAssertEqual(try Data(contentsOf: second.url), report.data)
    }

    @MainActor
    func testShareCompletionDistinguishesCancellationAndFailure() {
        XCTAssertTrue(AXActivityMail.completed(.sent, error: nil))
        XCTAssertTrue(AXActivityMail.completed(.saved, error: nil))
        XCTAssertFalse(AXActivityMail.completed(.cancelled, error: nil))
        XCTAssertFalse(AXActivityMail.completed(.failed, error: nil))
        XCTAssertFalse(AXActivityMail.completed(.sent, error: ExportError.dataConstructionFailed))
        XCTAssertTrue(AXActivityMessages.completed(.sent))
        XCTAssertFalse(AXActivityMessages.completed(.cancelled))
        XCTAssertFalse(AXActivityMessages.completed(.failed))
    }

    @MainActor
    func testShareControllerIsCreatedOnlyOnceWhenAvailable() throws {
        final class PreviewActivity: ReportActivity {
            @MainActor override func makeComposer() -> UIViewController? { UIViewController() }
        }
        let report = ReportShare(data: Data("A;B".utf8), filename: "Preview.csv",
                                 recipient: "", subject: "", body: "")
        let file = try report.writeAttachment()
        defer { file.remove() }
        let unavailable = PreviewActivity(file: file, available: false)
        XCTAssertFalse(unavailable.canPerform(withActivityItems: file.items))
        XCTAssertNil(unavailable.activityViewController)
        let available = PreviewActivity(file: file, available: true)
        XCTAssertTrue(available.canPerform(withActivityItems: file.items))
        let first = try XCTUnwrap(available.activityViewController)
        XCTAssertTrue(first === available.activityViewController)
    }

    @MainActor
    func testCalendarDotsStayCenteredBelowSelection() throws {
        let day = AXCalendarDayCell()
        day.squareView.isHidden = false
        let container = try XCTUnwrap(day.value(forKey: "axDotsContainer") as? UIView)
        for width in [320, 375, 402, 430, 700] {
            for height in [CGFloat(240) / 7, CGFloat(300) / 7, 43] {
                day.frame = CGRect(x: 0, y: 0, width: CGFloat(width) / 7, height: height)
                day.setDotViewColors([])
                day.layoutIfNeeded()
                let labelFrame = day.textLabel.frame
                let colors: [UIColor] = [.orange, .blue, .green, .purple, .red]
                for count in 1...5 {
                    day.setDotViewColors(Array(colors.prefix(count)))
                    day.layoutIfNeeded()
                    let dots = container.subviews.reduce(CGRect.null) { $0.union($1.frame) }
                    let frame = day.convert(dots, from: container)
                    XCTAssertEqual(container.subviews.compactMap(\.backgroundColor), Array(colors.prefix(min(count, 4))))
                    XCTAssertEqual(day.textLabel.frame, labelFrame)
                    XCTAssertGreaterThanOrEqual(frame.minY, day.squareView.frame.maxY + 4)
                    XCTAssertGreaterThanOrEqual(frame.minY, day.circleView.frame.maxY + 4)
                    for (left, right) in zip(container.subviews, container.subviews.dropFirst()) {
                        XCTAssertLessThan(left.frame.maxX, right.frame.minX)
                    }
                    XCTAssertEqual(frame.midX, day.bounds.midX, accuracy: 0.01)
                    XCTAssertTrue(day.bounds.contains(frame))
                }
            }
        }
    }

    @MainActor
    func testCalendarTodayUsesWhiteTextOnDarkCircle() throws {
        let now = Date()
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = SelectedDateViewModel(date: now)
        overview.loadViewIfNeeded()
        overview.calendarContentView.date = now
        let today = try XCTUnwrap(overview.calendarContentView.dayCells.first {
            Calendar.current.isDate($0.date, inSameDayAs: now)
        })
        XCTAssertFalse(today.circleView.isHidden)
        XCTAssertEqual(today.textLabel.textColor, .white)
    }

    @MainActor
    func testAppLaunchAndSceneLifecycle() throws {
        let delegate = try XCTUnwrap(UIApplication.shared.delegate as? AXAppDelegate)
        XCTAssertTrue(delegate.dataReady)
        XCTAssertTrue(WatchCommunication.shared.appDelegate === delegate)
        let window = try XCTUnwrap(delegate.window)
        let scene = try XCTUnwrap(window.windowScene)
        let owner = try XCTUnwrap(scene.delegate as? AXTimesSceneDelegate)
        XCTAssertTrue(owner.window === window)
        let root = try XCTUnwrap(window.rootViewController as? AXRootViewController)
        owner.sceneWillResignActive(scene)
        owner.sceneDidBecomeActive(scene)
        XCTAssertTrue(window.rootViewController === root)
        XCTAssertFalse(delegate.open(URL(fileURLWithPath: "/unused"), source: "com.aximilate.other"))
    }

    @MainActor
    func testUnavailableStoreShowsRecoveryAndRejectsImport() throws {
        let delegate = AXAppDelegate()
        XCTAssertFalse(delegate.open(URL(fileURLWithPath: "/unused.json"), source: nil))
        let recovery = AXTimesSceneDelegate.recoveryController()
        let label = try XCTUnwrap(recovery.view.subviews.compactMap { $0 as? UILabel }.first)
        XCTAssertEqual(label.text, "database_open_failed".localized)
        XCTAssertTrue(label.adjustsFontForContentSizeCategory)
    }

    @MainActor
    func testBasicProjectIsCreatedOnlyOnce() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        XCTAssertTrue(AXAppDelegate.setupBasicProject(in: store))
        let first = try XCTUnwrap(store.getBasicProject())
        let id = first.objectID
        XCTAssertFalse(id.isTemporaryID)
        XCTAssertEqual(first.timeUnit, 1)
        XCTAssertEqual(first.roundingBehaviour, 0)
        XCTAssertEqual(first.colourAsHex, "#359BA5")
        XCTAssertEqual(first.defaultProject, true)
        first.defaultComment = "Preserve"
        XCTAssertTrue(store.savePendingChanges())
        context.reset()
        XCTAssertTrue(AXAppDelegate.setupBasicProject(in: store))
        let projects = try context.fetch(Project.fetchRequest())
        XCTAssertEqual(projects.map(\.objectID), [id])
        XCTAssertEqual(projects.first?.defaultComment, "Preserve")
    }

    @MainActor
    func testWatchCommandsPreserveStateAndPersist() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        XCTAssertTrue(AXAppDelegate.setupBasicProject(in: store))
        let delegate = AXAppDelegate()
        let keys = [SettingConstants.projectsNoProject, SettingConstants.defaultPause]
        let previous = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, previous) { UserDefaults.standard.set(value, forKey: key) }
        }
        let settings = SettingsManager()
        settings.isCheckinSettingNoProject = true
        settings.isDefaultPause = false
        let start = Date(timeIntervalSince1970: 1_700_000_040)
        func send(_ action: String, _ minute: Int, changed: Bool) -> [String: Any] {
            let time = start.addingTimeInterval(Double(minute * 60))
            let result = delegate.processWatchAction(action, at: time, in: store)
            XCTAssertEqual(result.changed, changed, action)
            if result.changed { XCTAssertTrue(store.savePendingChanges()) }
            return result.payload
        }
        XCTAssertTrue(send("load", 0, changed: false).isEmpty)
        XCTAssertTrue(send("pauseIn", 0, changed: false).isEmpty)
        XCTAssertEqual(send("checkIn", 0, changed: true)["checkInTime"] as? Date, start)
        _ = send("checkIn", 1, changed: false)
        _ = send("pauseOut", 2, changed: false)
        let paused = send("pauseIn", 60, changed: true)
        XCTAssertEqual(paused["startTime"] as? Date, start.addingTimeInterval(3600))
        XCTAssertNil(paused["secondsPaused"])
        _ = send("pauseIn", 61, changed: false)
        _ = send("checkOut", 62, changed: false)
        let resumed = send("pauseOut", 90, changed: true)
        XCTAssertNil(resumed["startTime"])
        XCTAssertEqual(resumed["secondsPaused"] as? NSNumber, 1800)
        let finished = send("checkOut", 480, changed: true)
        XCTAssertEqual(finished["checkoutTimeString"] as? String, "07:30:00")
        _ = send("checkOut", 481, changed: false)
        context.reset()
        let loaded = send("load", 482, changed: false)
        XCTAssertEqual(loaded as NSDictionary, finished as NSDictionary)
        XCTAssertEqual(send("unknown", 483, changed: false) as NSDictionary, loaded as NSDictionary)
        XCTAssertEqual(try context.count(for: DayEntry.fetchRequest()), 1)
        XCTAssertEqual(try context.count(for: Pause.fetchRequest()), 1)
    }

    @MainActor
    func testSharedStateClearsStaleFieldsOnly() throws {
        let suite = "test.watch." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("keep", forKey: "unrelated")
        AXAppDelegate.write(["startTime": Date(), "comment": "draft"], to: defaults)
        XCTAssertEqual(defaults.string(forKey: "comment"), "draft")
        AXAppDelegate.write(["secondsPaused": 60], to: defaults)
        XCTAssertNil(defaults.object(forKey: "startTime"))
        XCTAssertNil(defaults.object(forKey: "comment"))
        XCTAssertEqual(defaults.integer(forKey: "secondsPaused"), 60)
        AXAppDelegate.write([:], to: defaults)
        XCTAssertNil(defaults.object(forKey: "secondsPaused"))
        XCTAssertEqual(defaults.string(forKey: "unrelated"), "keep")
    }

    @MainActor
    func testWatchMessageViaSessionDelegate() async throws {
        guard WCSession.isSupported() else { throw XCTSkip("WatchConnectivity unavailable") }
        let receiver: WCSessionDelegate = WatchCommunication.shared
        let reply = expectation(description: "WCSession reply")
        reply.assertForOverFulfill = true
        let delivered: Void? = receiver.session?(.default, didReceiveMessage: ["action": "load"]) { payload in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertTrue(PropertyListSerialization.propertyList(payload, isValidFor: .binary))
            reply.fulfill()
        }
        guard delivered != nil else { return XCTFail("Missing WCSession callback") }
        await fulfillment(of: [reply], timeout: 3)
    }

    @MainActor
    func testWatchLoadFromBackgroundRepliesOnMainThread() async throws {
        let delegate = try XCTUnwrap(UIApplication.shared.delegate as? AXAppDelegate)
        let reply = expectation(description: "Watch reply")
        reply.assertForOverFulfill = true
        DispatchQueue.global().async {
            delegate.didReceiveMessage(["action": "load"]) { payload in
                XCTAssertTrue(Thread.isMainThread)
                XCTAssertTrue(PropertyListSerialization.propertyList(payload, isValidFor: .binary))
                reply.fulfill()
            }
        }
        await fulfillment(of: [reply], timeout: 3)
    }

    @MainActor
    func testSettingsSelectors() throws {
        final class Selection: NSObject, AXTimeUnitSettingsTableViewControllerDelegate,
                               AXRoundingSettingsTableViewControllerDelegate {
            var minutes: [UInt] = []
            var rounding: [UInt] = []
            func setSelectedTimeUnit(_ value: UInt) { minutes.append(value) }
            func setSelectedRoundingBehaviour(_ value: RoundingBehaviour) { rounding.append(value.rawValue) }
        }
        let settings = SettingsManager()
        let previous = settings.exportDecimalSeparator
        defer { settings.exportDecimalSeparator = previous }
        settings.exportDecimalSeparator = ","
        let selection = Selection()
        let units = AXTimeUnitSettingsTableViewController()
        units.initialValue = 15
        units.delegate = selection
        let rounding = AXRoundingSettingsTableViewController()
        rounding.initialValue = .roundDown
        rounding.delegate = selection
        let decimal = AXDecimalSeparatorTableViewController()
        let controllers: [UITableViewController] = [units, rounding, decimal]
        let titles = ["Time unit", "Rounding", "Decimal Separator"]
        let formatter = NumberFormatter()
        let unitLabels = [1, 5, 10, 15, 30].map {
            (formatter.string(from: NSNumber(value: $0)) ?? String($0)) + " " + LocalizationConstants.minuteShort
        }
        let labels = [unitLabels,
                      GlobalConstants.roundingBehaviourNames,
                      ["System".localized + " (" + (NumberFormatter().decimalSeparator ?? "") + ")", ",", "."]]
        for (index, controller) in controllers.enumerated() {
            controller.loadViewIfNeeded()
            let table = try XCTUnwrap(controller.tableView)
            table.frame = CGRect(x: 0, y: 0, width: 390, height: 380)
            table.reloadData()
            table.layoutIfNeeded()
            XCTAssertEqual(controller.title, titles[index].localized)
            XCTAssertEqual(table.style, .insetGrouped)
            XCTAssertEqual(table.numberOfSections, 1)
            XCTAssertEqual(table.numberOfRows(inSection: 0), labels[index].count)
            let paths = labels[index].indices.map { IndexPath(row: $0, section: 0) }
            let cells = try paths.map { try XCTUnwrap(table.cellForRow(at: $0)) }
            XCTAssertEqual(cells.compactMap { $0.textLabel?.text }, labels[index])
            func checked() -> [Int] { cells.indices.filter { cells[$0].accessoryType == .checkmark } }
            XCTAssertEqual(checked(), [[3], [1], [1]][index])
            for path in paths {
                table.delegate?.tableView?(table, didSelectRowAt: path)
                XCTAssertEqual(checked(), [path.row])
                if index == 2 { XCTAssertEqual(settings.exportDecimalSeparator, settings.decimalSeparators[path.row]) }
            }
            table.reloadData()
            table.layoutIfNeeded()
            let checkedAfterReload = paths.filter { table.cellForRow(at: $0)?.accessoryType == .checkmark }
            XCTAssertEqual(checkedAfterReload, [try XCTUnwrap(paths.last)])
        }
        XCTAssertEqual(selection.minutes, [1, 5, 10, 15, 30])
        XCTAssertEqual(selection.rounding, [0, 1, 2])
    }

    func testDayTypeResultDefaultsAndFractionalDays() {
        let days = AXDayTypesCalculationResult()
        XCTAssertEqual([days.wholeRangeTargetDays, days.limitedRangeTargetDays, days.vacationDays,
                        days.sicknessDays, days.pulicHolidaysDays, days.dayOffDays, days.isRelevantForYearOvertime],
                       Array(repeating: NSNumber(value: 0), count: 7))
        days.limitedRangeTargetDays = 0.5
        XCTAssertTrue(days.description.contains("Limited Range Target Days 0.5"))
        XCTAssertEqual(days.wholeRangeTargetDays, 0)
    }

    @MainActor
    func testScheduleExceptionsFollowHistoricalWeekAndCanBeRemoved() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let calendar = Calendar.defaultCalendar(isStatic: true)
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 2, day: 26, hour: 12)))
        let tuesday = try XCTUnwrap(monday.add(days: 1))
        let schedule = WorkingWeekSetting(context: context)
        schedule.configure(withValidUntilDate: tuesday)
        schedule.configure(withWorkingWeek: [0, 1, 0, 0, 0, 0, 0])
        XCTAssertTrue(store.savePendingChanges())
        for (date, isWorking) in [(monday, false), (tuesday, true)] {
            let work = DayTypus.noSelectionIsWork.rawValue
            let off = DayTypus.notAWorkingDay.rawValue
            AXUtility.applyDayType(isWorking ? off : work, date: date, store: store)
            XCTAssertTrue(store.savePendingChanges())
            let exception = try XCTUnwrap(store.getDayType(forCalendarDay: date))
            XCTAssertEqual(exception.isWork, !isWorking)
            AXUtility.applyDayType(isWorking ? work : off, date: date, store: store)
            XCTAssertTrue(store.savePendingChanges())
            XCTAssertNil(store.getDayType(forCalendarDay: date))
        }
    }

    @MainActor
    func testCommentWhitespaceDoesNotChangeUsage() throws {
        let store = try editingStore()
        let context = try XCTUnwrap(store.managedObjectContext)
        let day = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        XCTAssertTrue(store.savePendingChanges())
        let draft = try XCTUnwrap(store.editingContext())
        let copy = try XCTUnwrap(draft.existingObject(with: day.objectID) as? DayEntry)
        let comments = NSFetchRequest<Comment>(entityName: "Comment")
        let oldUsage = try XCTUnwrap(draft.fetch(comments).first?.usage)
        XCTAssertTrue(AXUtility.updateComment(copy, text: " Test "))
        XCTAssertEqual(copy.comment, " Test ")
        XCTAssertEqual(try draft.fetch(comments).map(\.usage), [oldUsage])
        XCTAssertEqual(day.comment, "Test")
    }

    func testDateFormatPatternsAndIndependentInstances() {
        let cached = DateFormatter.monthYear(isStatic: true)
        XCTAssertTrue(cached === DateFormatter.monthYear(isStatic: true))
        let local = DateFormatter.monthYear(isStatic: false)
        XCTAssertFalse(cached === local)
        local.locale = Locale(identifier: "de_DE")
        local.timeZone = TimeZone(secondsFromGMT: 0)
        XCTAssertEqual(local.string(from: Date(timeIntervalSince1970: 0)), "Januar 1970")
        XCTAssertEqual(DateFormatter.dayMonthYear(isStatic: false).dateFormat, "dd.MM.yyyy")
    }

    func testCommentWhitespaceAndLineCounting() {
        XCTAssertEqual((" \nGrüße 👋\t" as NSString).trim(), "Grüße 👋")
        XCTAssertEqual(("" as NSString).numberOfLines(), 1)
        XCTAssertEqual(("a\r\nb\u{2028}" as NSString).numberOfLines(), 4)
        XCTAssertEqual("10".append(withWhiteSpace: "h"), "10 h")
    }

    func testPaletteShorthandAndTransparency() {
        XCTAssertEqual(UIColor.paletteColor(hex: "#aB3").hex, "#aabb33")
        let color = UIColor.paletteColor(hex: "12345680")
        XCTAssertEqual(color.hex, "#123456")
        XCTAssertEqual(color.cgColor.alpha, 128.0 / 255, accuracy: 0.000001)
        XCTAssertEqual(UIColor.paletteColor(hex: "xyz"), .black)
    }

    func testSummaryDistinguishesMissingValuesFromZero() {
        let days = AXDayTypesCalculationResult()
        days.wholeRangeTargetDays = 20
        days.vacationDays = 2
        let empty = AXSummaryCalculationResult(calculationResults: [], with: days)
        XCTAssertNil(empty.netWorkingTimeHours)
        XCTAssertNil(empty.overtimeHours)
        XCTAssertEqual(empty.displayInfo.netWorkingTimeHours, "-")
        XCTAssertEqual(empty.displayInfo.plannedWorkingTimeDays, "20")
        XCTAssertEqual(empty.displayInfo.vacation, "2")

        let row = AXSummaryCalculationResult(dayTypesCalculationResult: days)
        row.netWorkingTimeHours = 0
        let zero = AXSummaryCalculationResult(calculationResults: [row], with: days)
        XCTAssertEqual(zero.netWorkingTimeHours, 0)
        XCTAssertEqual(zero.displayInfo.netWorkingTimeHours, NSNumber(value: 0).displayTime)
        XCTAssertFalse(zero.displayInfo.overtimeUseColor)
        XCTAssertNil(zero.income)
    }

    func testNestedReportAppliesTargetOnceAndPreservesDisplay() {
        let settings = SettingsManager()
        let previous = settings.hoursPerDay
        defer { settings.hoursPerDay = previous }
        settings.hoursPerDay = 8
        let days = AXDayTypesCalculationResult()
        days.limitedRangeTargetDays = 1
        let first = AXSummaryCalculationResult(dayTypesCalculationResult: days)
        first.netWorkingTimeHours = 5
        first.averageTimePerDay = 2
        first.income = NSDecimalNumber(string: "12.35")
        let group = AXSummaryCalculationResult(calculationResults: [first], with: days)
        XCTAssertEqual(group.overtimeHours, -3)
        XCTAssertTrue(group.displayInfo.overtimeUseColor)
        XCTAssertEqual(group.displayInfo.overTimeColor, UIColor(red: 205/255, green: 38/255, blue: 38/255, alpha: 1))
        let second = AXSummaryCalculationResult(dayTypesCalculationResult: days)
        second.netWorkingTimeHours = 7
        second.averageTimePerDay = 3
        second.income = NSDecimalNumber(string: "0.65")
        let total = AXSummaryCalculationResult(calculationResults: [group, second], with: days)
        XCTAssertEqual(total.netWorkingTimeHours, 12)
        XCTAssertEqual(total.overtimeHours, 4)
        XCTAssertEqual(total.overtimeDays, 0.5)
        XCTAssertEqual(total.averageTimePerDay, 5)
        XCTAssertEqual(total.income, 13)
        XCTAssertEqual(total.displayInfo.income, NSNumber(value: 13).stringValueNumberFormatted() + " " + settings.currencyIso)
        XCTAssertEqual(total.displayInfo.overTimeColor, UIColor(red: 108/255, green: 162/255, blue: 21/255, alpha: 1))
    }

    func testReportNumberFormattingAndAddition() {
        let cached = NumberFormatter.reportFormatter(cached: true)
        XCTAssertTrue(cached === NumberFormatter.reportFormatter(cached: true))
        let formatter = NumberFormatter.reportFormatter(cached: false)
        XCTAssertFalse(cached === formatter)
        formatter.locale = Locale(identifier: "de_DE")
        XCTAssertEqual(formatter.string(from: 1234.5), "1.234,50")
        XCTAssertEqual(formatter.string(from: NSDecimalNumber(string: "-1.235")), "-1,24")
        formatter.locale = Locale(identifier: "en_US")
        XCTAssertEqual(formatter.string(from: 1234.5), "1,234.50")
        let sum = NSDecimalNumber(string: "0.1").addingDecimal(NSDecimalNumber(string: "0.2"))
        XCTAssertEqual(sum, NSDecimalNumber(string: "0.3"))
    }

    func testWorkCalendarYearBoundariesAndLeapDays() throws {
        let calendar = Calendar.defaultCalendar(isStatic: true)
        XCTAssertEqual(calendar.firstWeekday, 2)
        XCTAssertEqual(calendar.minimumDaysInFirstWeek, 4)
        func noon(_ year: Int, _ month: Int, _ day: Int) throws -> NSDate {
            try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))) as NSDate
        }
        let january = try noon(2021, 1, 1)
        XCTAssertEqual(january.formattedWeek(), "53/2020")
        XCTAssertEqual(try noon(2021, 1, 4).formattedWeek(), "1/2021")
        XCTAssertEqual(january.weekBeginning(), try noon(2020, 12, 28).truncateHours())
        let leap = try noon(2024, 2, 29)
        XCTAssertEqual(leap.monthBeginning(), try noon(2024, 2, 1).truncateHours())
        XCTAssertEqual(leap.daysInMonth(), 29)
        XCTAssertEqual(leap.daysInYear(), 366)
        XCTAssertEqual(try noon(1900, 2, 1).daysInYear(), 365)
        XCTAssertEqual(try noon(2000, 2, 1).daysInYear(), 366)
        XCTAssertEqual(try noon(2100, 2, 1).daysInMonth(), 28)
        XCTAssertEqual(try noon(2024, 1, 31).addingMonths(1), leap as Date)
        XCTAssertEqual(leap.addingYears(1), try noon(2025, 2, 28) as Date)
        XCTAssertEqual(january.daysBetween(try noon(2020, 12, 31) as Date), -1)
        XCTAssertTrue(january.isWithin(begin: january as Date, end: january as Date))
        XCTAssertEqual((1...7).map { AXUtility.mondayBasedWeekday(UInt($0)) }, [6, 0, 1, 2, 3, 4, 5])
    }

    func testCalendarDayDifferencesAcrossBothBerlinClockChanges() throws {
        var calendar = Calendar.defaultCalendar(isStatic: false)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        for (month, day, hours) in [(3, 29, 23), (10, 25, 25)] {
            let from = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: month, day: day, hour: 12)))
            let to = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: from))
            XCTAssertEqual(to.timeIntervalSince(from), Double(hours * 3600))
            XCTAssertEqual(calendar.daysBetweenNoons(from: from, to: to), 1)
            XCTAssertEqual(calendar.daysBetweenNoons(from: to, to: from), -1)
            XCTAssertEqual(calendar.daysBetweenStarts(from: from, to: to), 1)
            XCTAssertEqual(calendar.daysBetweenStarts(from: to, to: from), -1)
        }
    }

    func testLocalDayAndMonthComparisonsUseBothTimeZones() throws {
        let formatter = ISO8601DateFormatter()
        let midnight = try XCTUnwrap(formatter.date(from: "2025-12-31T23:30:00Z"))
        let later = try XCTUnwrap(formatter.date(from: "2026-01-01T05:30:00Z"))
        let berlin = "Europe/Berlin"
        let newYork = "America/New_York"
        XCTAssertFalse(midnight.isSameDay(midnight, receiverTimeZoneName: berlin, inputTimeZoneName: newYork))
        XCTAssertFalse(midnight.isSameMonth(midnight, receiverTimeZoneName: berlin, inputTimeZoneName: newYork))
        XCTAssertTrue(midnight.isSameDay(later, receiverTimeZoneName: berlin, inputTimeZoneName: newYork))
        XCTAssertTrue(midnight.isSameMonth(later, receiverTimeZoneName: berlin, inputTimeZoneName: newYork))
        XCTAssertTrue(midnight.isSameDay(midnight, receiverTimeZoneName: "Invalid/Zone", inputTimeZoneName: nil))
    }

    func testCalendarDayAndMonthComparisonsAcrossYearBoundary() throws {
        let calendar = Calendar(identifier: .gregorian)
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
        }
        let selectedDate = try date(2157, 12, 31, 12)
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = SelectedDateViewModel(date: selectedDate)
        overview.loadViewIfNeeded()
        let content = try XCTUnwrap(overview.value(forKey: "calendarContentView") as? UIView)
        content.setValue(selectedDate, forKey: "date")

        func dayView(_ date: Date) throws -> AXCalendarDayCell {
            let day = AXCalendarDayCell()
            day.owner = overview
            day.date = date
            overview.perform(NSSelectorFromString("prepareDayView:"), with: day)
            return day
        }
        let sameDay = try dayView(date(2157, 12, 31, 20))
        let nextMonth = try dayView(date(2158, 1, 1, 12))
        let sameMonthNextYear = try dayView(date(2158, 12, 31, 12))
        XCTAssertFalse(sameDay.squareView.isHidden)
        XCTAssertTrue(nextMonth.squareView.isHidden)
        XCTAssertTrue(sameMonthNextYear.squareView.isHidden)
        XCTAssertEqual(nextMonth.textLabel.textColor, sameMonthNextYear.textLabel.textColor)
        XCTAssertNotEqual(sameDay.textLabel.textColor, nextMonth.textLabel.textColor)
    }

    func testUIKitCalendarGridAndSwipeNavigation() throws {
        let calendar = Calendar(identifier: .gregorian)
        let initial = try XCTUnwrap(calendar.date(from: DateComponents(year: 2157, month: 3, day: 12, hour: 12)))
        let model = SelectedDateViewModel(date: initial)
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = model
        overview.loadViewIfNeeded()
        let grid = try XCTUnwrap(overview.value(forKey: "calendarContentView") as? UIView)
        XCTAssertEqual(String(describing: type(of: grid)), "AXCalendarGridView")
        overview.view.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        overview.view.layoutIfNeeded()
        let cells = try XCTUnwrap(grid.value(forKey: "dayCells") as? [UIView])
        XCTAssertEqual(cells.count, 42)
        XCTAssertEqual(cells.filter { !$0.isHidden }.count, 42)
        XCTAssertGreaterThan(cells[0].frame.width, 0)
        XCTAssertGreaterThan(cells[0].frame.height, 0)
        func swipe(_ direction: UISwipeGestureRecognizer.Direction) {
            let gesture = UISwipeGestureRecognizer()
            gesture.direction = direction
            grid.perform(NSSelectorFromString("swipePage:"), with: gesture)
        }
        swipe(.left)
        XCTAssertEqual(calendar.component(.month, from: model.currentlySelectedDate), 4)
        XCTAssertEqual(calendar.component(.day, from: model.currentlySelectedDate), 1)
        swipe(.right)
        XCTAssertEqual(calendar.component(.month, from: model.currentlySelectedDate), 3)
        overview.perform(NSSelectorFromString("switchView"))
        XCTAssertEqual(cells.filter { !$0.isHidden }.count, 7)
        let before = model.currentlySelectedDate
        swipe(.left)
        XCTAssertEqual(calendar.dateComponents([.day], from: before, to: model.currentlySelectedDate).day, 7)
        overview.perform(NSSelectorFromString("switchView"))
        XCTAssertEqual(cells.filter { !$0.isHidden }.count, 42)
    }

    func testUIKitGridShowsTodayAndUpdatesSelectionOnTap() throws {
        let calendar = Calendar(identifier: .gregorian)
        let today = Date()
        let model = SelectedDateViewModel(date: today)
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = model
        overview.loadViewIfNeeded()
        let grid = try XCTUnwrap(overview.value(forKey: "calendarContentView") as? UIView)
        let cells = try XCTUnwrap(grid.value(forKey: "dayCells") as? [AXCalendarDayCell])
        let todayCell = try XCTUnwrap(cells.first { calendar.isDate($0.date, inSameDayAs: today) })
        XCTAssertFalse(todayCell.circleView.isHidden)
        XCTAssertFalse(todayCell.squareView.isHidden)
        let another = try XCTUnwrap(cells.first {
            !calendar.isDate($0.date, inSameDayAs: today) &&
            calendar.isDate($0.date, equalTo: today, toGranularity: .month)
        })
        let targetDate = try XCTUnwrap(another.date)
        another.perform(NSSelectorFromString("axDidTouch"))
        XCTAssertTrue(calendar.isDate(model.currentlySelectedDate, inSameDayAs: targetDate))
        let selected = try XCTUnwrap(cells.first { calendar.isDate($0.date, inSameDayAs: targetDate) })
        XCTAssertFalse(selected.squareView.isHidden)
    }

    func testCalendarWeekdayHeaderFollowsCalendarFirstDay() throws {
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = SelectedDateViewModel(date: Date())
        overview.loadViewIfNeeded()
        let grid = try XCTUnwrap(overview.value(forKey: "calendarContentView") as? UIView)
        let header = try XCTUnwrap(grid.value(forKey: "weekdayHeader") as? UIView)
        let calendar = try XCTUnwrap(header.value(forKey: "calendar") as? NSCalendar)
        let original = calendar.firstWeekday
        defer { calendar.firstWeekday = original }
        let formatter = DateFormatter()
        formatter.locale = calendar.locale
        for first in [1, 2] {
            calendar.firstWeekday = first
            header.perform(NSSelectorFromString("reload"))
            header.frame = CGRect(x: 0, y: 0, width: 350, height: 30)
            header.layoutIfNeeded()
            let labels = header.subviews.compactMap { $0 as? UILabel }
            XCTAssertEqual(labels.count, 7)
            XCTAssertEqual(labels.first?.text, formatter.shortStandaloneWeekdaySymbols[first - 1].uppercased(with: calendar.locale))
            XCTAssertEqual(labels.first?.frame.width ?? 0, 50, accuracy: 0.5)
        }
    }

    func testCalendarProjectDotsUseDistinctParentColorsAndClearOnReuse() throws {
        let context = try makeContext()
        let parent = Project(context: context)
        parent.colourAsHex = "#123456"
        let child = Project(context: context)
        child.parent = parent
        child.colourAsHex = "#ABCDEF"
        let other = Project(context: context)
        other.colourAsHex = "#AABBCC"
        let first = DayEntry(context: context)
        first.project = parent
        let second = DayEntry(context: context)
        second.project = child
        let third = DayEntry(context: context)
        third.project = other
        let projects = DayEntry.distinctParentProjects(forArray: [first, second, third])
        XCTAssertEqual(projects.map(\.objectID), [parent.objectID, other.objectID])
        XCTAssertEqual(child.color, parent.color)

        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = SelectedDateViewModel(date: Date())
        overview.loadViewIfNeeded()
        let day = AXCalendarDayCell()
        day.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        day.setDotViewColors(projects.map(\.color))
        let dots = try XCTUnwrap(day.value(forKey: "axDots") as? [UIView])
        XCTAssertEqual(dots.map(\.backgroundColor), projects.map { Optional($0.color) })
        day.setDotViewColors([.red, .green, .blue, .orange, .purple])
        XCTAssertEqual((day.value(forKey: "axDots") as? [UIView])?.count, 4)
        day.setDotViewColors([])
        XCTAssertEqual((day.value(forKey: "axDots") as? [UIView])?.count, 0)
        XCTAssertTrue(try XCTUnwrap(day.value(forKey: "axDotsContainer") as? UIView).isHidden)
    }

    func testCalendarDisplaysSavedDayTypeColors() throws {
        let store = AXDataStore.sharedInstance()!
        let context = store.managedObjectContext!
        let calendar = Calendar.current
        let dates = try [10, 11, 12, 14].map { day in
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2159, month: 5, day: day, hour: 12)))
        }
        guard dates.allSatisfy({ store.getDayType(forCalendarDay: $0) == nil }) else {
            throw XCTSkip("Test dates are already in use; existing data must remain untouched")
        }
        defer {
            for date in dates {
                if let created = store.getDayType(forCalendarDay: date) { context.delete(created) }
            }
            context.processPendingChanges()
            try? context.save()
        }
        AXUtility.dayTypeChanged(with: DayTypus.vacationDay.rawValue, with: dates[0])
        AXUtility.dayTypeChanged(with: DayTypus.holiday.rawValue, with: dates[1])
        AXUtility.dayTypeChanged(with: DayTypus.sickDay.rawValue, with: dates[2])
        AXUtility.dayTypeChanged(with: DayTypus.notAWorkingDay.rawValue, with: dates[3])
        context.processPendingChanges()
        if context.hasChanges { try context.save() }

        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = SelectedDateViewModel(date: dates[0])
        overview.loadViewIfNeeded()
        let content = try XCTUnwrap(overview.value(forKey: "calendarContentView") as? UIView)
        content.setValue(dates[0], forKey: "date")
        for date in dates {
            let dayType = try XCTUnwrap(store.getDayType(forCalendarDay: date))
            let day = AXCalendarDayCell()
            day.owner = overview
            day.date = date
            overview.perform(NSSelectorFromString("prepareDayView:"), with: day)
            XCTAssertFalse(day.squareView.isHidden)
            XCTAssertEqual(day.squareView.backgroundColor, dayType.primaryColor.withAlphaComponent(0.34))
            XCTAssertEqual(day.textLabel.textColor, DetailPalette.ink)
        }
        let colors = try dates.map { try XCTUnwrap(store.getDayType(forCalendarDay: $0)).primaryColor }
        XCTAssertEqual(Set(colors).count, 4)
    }

    func testCalendarRangeSelectionIncludesEveryDayAcrossDaylightSaving() throws {
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = SelectedDateViewModel(date: Date())
        overview.loadViewIfNeeded()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        overview.setValue(calendar as NSCalendar, forKey: "displayCalendar")
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 3, day: 29, hour: 20)))
        let end = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 4, day: 1, hour: 8)))
        let selector = NSSelectorFromString("datesFromDate:throughDate:")
        for (first, last) in [(start, end), (end, start)] {
            let result = try XCTUnwrap(overview.perform(selector, with: first, with: last)?.takeUnretainedValue() as? [Date])
            XCTAssertEqual(result.count, 4)
            XCTAssertEqual(result.map { calendar.component(.day, from: $0) }, [29, 30, 31, 1])
        }
        let sameDay = try XCTUnwrap(overview.perform(selector, with: start, with: start)?.takeUnretainedValue() as? [Date])
        XCTAssertEqual(sameDay.count, 1)
    }

    func testCalendarReloadDoesNotDuplicateRangeSelectionGesture() throws {
        let date = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2157, month: 3, day: 12, hour: 12)))
        let overview = AXOverviewViewController()
        overview.selectedDateViewModel = SelectedDateViewModel(date: date)
        overview.loadViewIfNeeded()
        let day = AXCalendarDayCell()
        day.owner = overview
        day.date = date
        let otherGesture = UITapGestureRecognizer()
        day.addGestureRecognizer(otherGesture)

        for _ in 0..<5 {
            overview.perform(NSSelectorFromString("prepareDayView:"), with: day)
        }
        let rangeGestures = (day.gestureRecognizers ?? []).filter {
            $0.name == "com.aximilate.axtimes.calendar.rangeSelection"
        }
        XCTAssertEqual(rangeGestures.count, 1)
        XCTAssertTrue(rangeGestures.first is UILongPressGestureRecognizer)
        XCTAssertTrue(day.gestureRecognizers?.contains(otherGesture) == true)
    }

    func testSegmentedControlCellLoadsItsSettings() throws {
        XCTAssertTrue(Thread.isMainThread)
        let cell = try XCTUnwrap(UINib(nibName: "SegmentedControlCell", bundle: .main)
            .instantiate(withOwner: nil).first as? SegmentedControlCell)
        XCTAssertEqual(cell.selectionStyle, .none)
        XCTAssertTrue(cell.customTextLabel.adjustsFontForContentSizeCategory)
        XCTAssertNotNil(cell.customTextLabel.font)
        XCTAssertNotNil(cell.segmentedControl)
        NotificationCenter.default.post(name: UIContentSizeCategory.didChangeNotification, object: nil)
        XCTAssertNotNil(cell.customTextLabel.font)
    }

    func testSettingsRetainSupportAndOfferAppStoreReview() throws {
        let controller = AXOverviewSettingsTableViewController(style: .grouped)
        controller.loadViewIfNeeded()
        XCTAssertEqual(controller.numberOfSections(in: controller.tableView), 5)
        XCTAssertEqual(controller.tableView(controller.tableView, numberOfRowsInSection: 4), 3)
        let support = controller.tableView(controller.tableView, cellForRowAt: IndexPath(row: 0, section: 4))
        let review = controller.tableView(controller.tableView, cellForRowAt: IndexPath(row: 2, section: 4))
        XCTAssertFalse((support.textLabel?.text ?? "").isEmpty)
        XCTAssertFalse((review.textLabel?.text ?? "").isEmpty)
        let url = try XCTUnwrap(AXOverviewSettingsTableViewController.appReviewURL())
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "https")
        XCTAssertEqual(components.host, "apps.apple.com")
        XCTAssertEqual(components.path, "/app/id1341474620")
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "action" })?.value, "write-review")
    }

    func testDaylightSavingEntryPauseAndReportTotals() throws {
        let context = try makeContext()
        let codec = BackupCodec(context: context)
        let day = try XCTUnwrap(codec.decode(entry(), entity: "DayEntry") as? DayEntry)
        let project = try XCTUnwrap(day.project)
        project.hourlyWage = NSDecimalNumber(string: "125.75")
        project.timeUnit = 1
        project.roundingBehaviour = 0
        try context.save()

        // The wall clock jumps forward: 00:30–04:30 is three actual hours,
        // and 01:30–03:30 is a one-hour pause.
        XCTAssertEqual(day.minutesWorked.doubleValue, 120, accuracy: 0.001)
        XCTAssertEqual(day.hoursPaused.doubleValue, 1, accuracy: 0.001)
        XCTAssertEqual(day.netHours.doubleValue, 2, accuracy: 0.001)
        XCTAssertEqual(day.income.doubleValue, 251.50, accuracy: 0.001)
        XCTAssertEqual(DayEntry.netTime(forArray: [day]).doubleValue, 2, accuracy: 0.001)
        XCTAssertEqual(DayEntry.pauseTime(forArray: [day]).doubleValue, 1, accuracy: 0.001)
        XCTAssertEqual(DayEntry.income(forArray: [day]).doubleValue, 251.50, accuracy: 0.001)

        var secondData = entry()
        secondData["id"] = "entry-2"
        secondData["checkInTime"] = "2025-03-31T08:00:00+02:00"
        secondData["checkOutTime"] = "2025-03-31T09:00:00+02:00"
        secondData["pauses"] = [[String: Any]]()
        let secondDay = try XCTUnwrap(codec.decode(secondData, entity: "DayEntry") as? DayEntry)
        XCTAssertEqual(secondDay.netHours.doubleValue, 1, accuracy: 0.001)

        let settings = SettingsManager()
        let previousHours = settings.hoursPerDay
        defer { settings.hoursPerDay = previousHours }
        settings.hoursPerDay = 8
        let target = AXDayTypesCalculationResult()
        target.wholeRangeTargetDays = 1
        target.limitedRangeTargetDays = 1
        let report = AXCalculation().calculationResult(forFetchedEntries: [day, secondDay],
            for: target, andProject: project)
        XCTAssertEqual(report?.targetTimeInHours?.doubleValue ?? -1, 8, accuracy: 0.001)
        XCTAssertEqual(report?.netWorkingTimeHours?.doubleValue ?? -1, 3, accuracy: 0.001)
        XCTAssertEqual(report?.pauseTimeHours?.doubleValue ?? -1, 1, accuracy: 0.001)
        XCTAssertEqual(report?.overtimeHours?.doubleValue ?? 0, -5, accuracy: 0.001)
        XCTAssertEqual(report?.income?.doubleValue ?? -1, 377.25, accuracy: 0.001)
    }

    func testTimeFormattingMatchesCountdownAndDecimalRounding() {
        let seconds: [(Double, String)] = [
            (0, "00:00:00"), (1, "00:00:01"), (59.6, "00:00:59"), (59.9, "00:01:00"),
            (3599.9, "01:00:00"), (3661, "01:01:01"), (90061, "25:01:01"), (360000, "100:00:00")
        ]
        for (value, expected) in seconds {
            XCTAssertEqual(NSNumber(value: value).numberAsSecondsToCountdownString(), expected)
        }
        let hours = [("0", "0h 0m"), ("1.5", "1h 30m"), ("-1.25", "-1h 15m"),
                     ("0.0249", "0h 1m"), ("0.025", "0h 2m"), ("1.999", "1h 60m")]
        for (value, expected) in hours {
            XCTAssertEqual(NSDecimalNumber(string: value).numberToTimeString(), expected)
        }
    }

    @MainActor
    func testReportSeparatesFullPeriodTargetsFromElapsedOvertime() throws {
        let context = try makeContext()
        let day = try XCTUnwrap(BackupCodec(context: context).decode(entry(), entity: "DayEntry") as? DayEntry)
        day.project?.roundingBehaviour = 0
        let settings = SettingsManager()
        let previous = settings.hoursPerDay
        defer { settings.hoursPerDay = previous }
        settings.hoursPerDay = 7.5
        let days = AXDayTypesCalculationResult()
        days.wholeRangeTargetDays = 20
        days.limitedRangeTargetDays = 0.5
        let calc = AXCalculation()
        func report(_ rows: [DayEntry]) throws -> AXSummaryCalculationResult {
            try XCTUnwrap(calc.calculationResult(forFetchedEntries: rows, for: days, andProject: day.project))
        }
        let empty = try report([])
        XCTAssertNil(empty.targetTimeInHours)
        XCTAssertNil(empty.income)
        XCTAssertNotNil(empty.displayInfo)
        let result = try report([day])
        XCTAssertEqual(result.targetTimeInHours, 150)
        XCTAssertEqual(result.netWorkingTimeHours, 2)
        XCTAssertEqual(result.netWorkingTimeDays, NSDecimalNumber(string: "0.27"))
        XCTAssertEqual(result.overtimeHours, NSDecimalNumber(string: "-1.75"))
        XCTAssertEqual(result.overtimeDays, NSDecimalNumber(string: "-0.23"))
        XCTAssertEqual(result.averageTimePerDay, 4)
        days.limitedRangeTargetDays = 0
        let noElapsedDays = try report([day])
        XCTAssertNil(noElapsedDays.averageTimePerDay)
        XCTAssertEqual(noElapsedDays.overtimeHours, 2)
        settings.hoursPerDay = 0
        let noDailyHours = try report([day])
        XCTAssertNil(noDailyHours.targetTimeInHours)
        XCTAssertNil(noDailyHours.netWorkingTimeDays)
        XCTAssertNil(noDailyHours.overtimeHours)
        XCTAssertEqual(noDailyHours.netWorkingTimeHours, 2)
        XCTAssertEqual(noDailyHours.pauseTimeHours, 1)
    }

    func testProjectTimeRoundingModes() throws {
        let context = try makeContext()
        let codec = BackupCodec(context: context)
        let day = try XCTUnwrap(codec.decode(entry(), entity: "DayEntry") as? DayEntry)
        let project = try XCTUnwrap(day.project)
        project.timeUnit = 15
        project.roundingBehaviour = 0
        XCTAssertEqual(day.netMinutes(fromGrossMinutes: 67).doubleValue, 60, accuracy: 0.001)
        XCTAssertEqual(day.netMinutes(fromGrossMinutes: 68).doubleValue, 75, accuracy: 0.001)
        project.roundingBehaviour = 1
        XCTAssertEqual(day.netMinutes(fromGrossMinutes: 68).doubleValue, 60, accuracy: 0.001)
        project.roundingBehaviour = 2
        XCTAssertEqual(day.netMinutes(fromGrossMinutes: 61).doubleValue, 75, accuracy: 0.001)
    }

    @MainActor
    func testAttendanceUsesMinuteBoundariesAndParentComment() throws {
        let context = try makeContext()
        let parent = Project(context: context)
        parent.defaultComment = "Parent"
        let child = Project(context: context)
        child.parent = parent
        child.defaultComment = "Child"
        let minute = Date(timeIntervalSince1970: 1_700_000_040)
        let start = minute.addingTimeInterval(31)
        for seconds in [28, 29, 30, 60] {
            let item = DayEntry(context: context)
            AXAttendanceRecorder.performCheckIn(for: item, withTime: start, with: child)
            XCTAssertTrue(item.project === child)
            XCTAssertEqual(item.comment, "Parent")
            XCTAssertEqual(item.checkInTimeZone, NSTimeZone.system.identifier)
            let pause = context.newPauseEntity(withStart: start)
            let end = start.addingTimeInterval(Double(seconds))
            AXAttendanceRecorder.finish(pause, atTime: end)
            AXAttendanceRecorder.performCheckOut(for: item, withTime: end)
            XCTAssertEqual(item.isDeleted, seconds < 29)
            XCTAssertEqual(pause.isDeleted, seconds < 29)
            if seconds >= 29 {
                XCTAssertEqual(item.checkInTime as Date?, minute)
                XCTAssertEqual(item.checkOutTime as Date?, minute.addingTimeInterval(60))
                XCTAssertEqual(item.minutesWorked.doubleValue, 1)
                XCTAssertEqual(pause.endTime as Date?, end)
            }
        }
    }

    @MainActor
    func testAttendancePreservesDefaultPauseOverlapRules() throws {
        let context = try makeContext()
        let settings = SettingsManager()
        let keys = [SettingConstants.defaultPause, SettingConstants.defaultPauseStart, SettingConstants.defaultPauseEnd]
        let previous = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, previous) { UserDefaults.standard.set(value, forKey: key) }
        }
        let calendar = Calendar(identifier: .gregorian)
        let noon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 23, hour: 12)))
        func at(_ minutes: Int) -> Date { noon.addingTimeInterval(Double(minutes * 60)) }
        settings.isDefaultPause = true
        settings.defaultPauseStart = noon
        settings.defaultPauseEnd = at(30)
        // Reference behaviour from build 172, including both touching endpoints.
        for (start, end, expectedCount) in [(-30, 0, 2), (-10, 10, 2), (-5, 35, 1),
                                            (0, 30, 1), (10, 20, 1), (30, 45, 1), (31, 45, 2)] {
            let entry = context.newDayEntryEntity(withStart: at(-240))
            let pause = context.newPauseEntity(withStart: at(start))
            pause.configure(withEnd: at(end))
            entry.addToPauses(pause)
            AXAttendanceRecorder.applyDefaultPauseSettings(to: entry)
            XCTAssertEqual(entry.sortedPauses.count, 1)
            entry.configure(withEnd: at(240))
            AXAttendanceRecorder.applyDefaultPauseSettings(to: entry)
            AXAttendanceRecorder.applyDefaultPauseSettings(to: entry)
            XCTAssertEqual(entry.sortedPauses.count, expectedCount, "Pause: \(start)...\(end)")
            if expectedCount == 2 {
                let added = try XCTUnwrap(entry.sortedPauses.first { $0 !== pause })
                XCTAssertEqual(added.startTime as Date?, noon)
                XCTAssertEqual(added.endTime as Date?, at(30))
            }
        }
    }

    @MainActor
    func testCheckInAndCheckOutPersist() throws {
        let context = try makeContext()
        let codec = BackupCodec(context: context)
        var data = entry()
        data["pauses"] = [[String: Any]]()
        let day = try XCTUnwrap(codec.decode(data, entity: "DayEntry") as? DayEntry)
        let project = try XCTUnwrap(day.project)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(2 * 60 * 60)
        let settings = SettingsManager()
        let previousDefaultPause = settings.isDefaultPause
        defer { settings.isDefaultPause = previousDefaultPause }
        settings.isDefaultPause = false
        AXAttendanceRecorder.performCheckIn(for: day, withTime: start, with: project)
        AXAttendanceRecorder.performCheckOut(for: day, withTime: end)
        XCTAssertEqual(day.netHours.doubleValue, 2, accuracy: 0.001)
        XCTAssertEqual(day.project?.objectID, project.objectID)
        try context.save()
        context.reset()
        let request = NSFetchRequest<DayEntry>(entityName: "DayEntry")
        let restored = try XCTUnwrap(context.fetch(request).first)
        XCTAssertEqual(restored.netHours.doubleValue, 2, accuracy: 0.001)
        XCTAssertEqual(restored.project?.identifier, "project-1")
        XCTAssertNotNil(restored.checkInTime)
        XCTAssertNotNil(restored.checkOutTime)
    }

    @MainActor
    func testFinishingPausePreservesCompletedPauseAndDiscardsShortPause() throws {
        let context = try makeContext()
        let codec = BackupCodec(context: context)
        _ = try codec.decode(entry(), entity: "DayEntry")
        let request = NSFetchRequest<Pause>(entityName: "Pause")
        let completed = try XCTUnwrap(context.fetch(request).first)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        completed.configure(withStart: start, andTimeZone: TimeZone.current.identifier)
        completed.endTime = nil
        let end = start.addingTimeInterval(120)
        AXAttendanceRecorder.finish(completed, atTime: end)
        XCTAssertEqual(completed.endTime as Date?, end)
        XCTAssertEqual(completed.endTimeZone, TimeZone.current.identifier)
        XCTAssertEqual(completed.minutesPaused(), 2, accuracy: 0.001)
        try context.save()
        context.reset()
        let saved = try XCTUnwrap(context.fetch(request).first)
        XCTAssertEqual(saved.endTime as Date?, end)

        var shortData = pause()
        shortData["id"] = "short-pause"
        let short = try XCTUnwrap(codec.decode(shortData, entity: "Pause") as? Pause)
        short.dayentry = saved.dayentry
        short.configure(withStart: start, andTimeZone: TimeZone.current.identifier)
        short.endTime = nil
        AXAttendanceRecorder.finish(short, atTime: start.addingTimeInterval(30))
        try context.save()
        XCTAssertEqual(try context.count(for: request), 1)
    }

    @MainActor
    func testExistingPremiumUnlockRemainsAvailable() throws {
        let suite = "axtimes.tests.purchases." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let product = IAPProducts.projects
        defaults.set(true, forKey: product)
        let helper = IAPHelper(productIds: [product], defaults: defaults, observeUpdates: false)
        XCTAssertEqual(product, "com.aximilate.axtimespro.projects")
        XCTAssertTrue(helper.isProductPurchased(product))
        XCTAssertFalse(helper.isProductPurchased("unrelated.product"))
    }

    @MainActor
    func testOfflineProductCellShowsUnlockAndClearsReusedCheckmark() throws {
        let cell = ProductCell(style: .value1, reuseIdentifier: nil)
        cell.configure(product: nil, unlocked: true, busy: false)
        XCTAssertEqual(cell.accessoryType, .checkmark)
        XCTAssertNil(cell.accessoryView)
        cell.configure(product: nil, unlocked: false, busy: false)
        XCTAssertEqual(cell.accessoryType, .none)
        XCTAssertNil(cell.accessoryView)
    }
}

#if targetEnvironment(simulator)
import StoreKitTest
import StoreKit

// Only the test target uses StoreKit 1 to reproduce a purchase from the old app.
private final class LegacyBuyer: NSObject, SKProductsRequestDelegate, SKPaymentTransactionObserver {
    let finished = XCTestExpectation(description: "Legacy purchase completed")
    let id: String
    init(id: String) { self.id = id }

    func productsRequest(_ request: SKProductsRequest, didReceive response: SKProductsResponse) {
        guard let product = response.products.first(where: { $0.productIdentifier == id }) else {
            XCTFail("Missing legacy test product")
            return
        }
        SKPaymentQueue.default().add(SKPayment(product: product))
    }

    func paymentQueue(_ queue: SKPaymentQueue, updatedTransactions transactions: [SKPaymentTransaction]) {
        for transaction in transactions where transaction.payment.productIdentifier == id {
            if transaction.transactionState == .purchased || transaction.transactionState == .failed {
                XCTAssertEqual(transaction.transactionState, .purchased)
                queue.finishTransaction(transaction)
                finished.fulfill()
            }
        }
    }
}

@MainActor
final class StoreKitIntegrationTest: XCTestCase {
    private let id = "com.aximilate.axtimespro.test.projects"

    private func session() throws -> SKTestSession {
        guard ProcessInfo.processInfo.environment["AXTIMES_STOREKIT_TESTS"] == "1" else {
            throw XCTSkip("Use the dedicated StoreKit test scheme and an isolated simulator")
        }
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let session = try SKTestSession(contentsOf: source.appendingPathComponent("StoreKitTests/PremiumTest.storekit"))
        session.disableDialogs = true
        session.askToBuyEnabled = false
        session.clearTransactions()
        return session
    }

    private func emptyDefaults() throws -> UserDefaults {
        let suite = "axtimes.tests.storekit." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    func testNoPurchaseHasNoModernEntitlement() async throws {
        let session = try session()
        defer { session.clearTransactions() }
        let defaults = try emptyDefaults()
        let helper = IAPHelper(productIds: [id], defaults: defaults, observeUpdates: false)
        let count = try await helper.restorePurchases()
        XCTAssertEqual(count, 0)
        XCTAssertFalse(helper.isProductPurchased(id))
    }

    func testRestoreWithoutTransactionsKeepsExistingUnlock() async throws {
        let session = try session()
        defer { session.clearTransactions() }
        let defaults = try emptyDefaults()
        defaults.set(true, forKey: id)
        let helper = IAPHelper(productIds: [id], defaults: defaults)
        let count = try await helper.restorePurchases()
        XCTAssertEqual(count, 0)
        XCTAssertTrue(helper.isProductPurchased(id))
        let products = try await helper.requestProducts()
        let product = try XCTUnwrap(products.first)
        let result = try await helper.buyProduct(product)
        XCTAssertEqual(result, .unlocked)
        XCTAssertTrue(session.allTransactions().isEmpty)
    }

    func testModernEntitlementRestoresEmptyLocalState() async throws {
        let session = try session()
        defer { session.clearTransactions() }
        let defaults = try emptyDefaults()
        let center = NotificationCenter()
        let notified = expectation(forNotification: Notification.Name(IAPHelper.IAPHelperPurchaseNotification),
                                   object: nil, notificationCenter: center) { [id] in $0.object as? String == id }
        let buyer = IAPHelper(productIds: [id], defaults: defaults, notificationCenter: center)
        let products = try await buyer.requestProducts()
        let product = try XCTUnwrap(products.first)
        let result = try await buyer.buyProduct(product)
        XCTAssertEqual(result, .unlocked)
        await fulfillment(of: [notified], timeout: 5)
        XCTAssertTrue(defaults.bool(forKey: id))
        let coldStart = IAPHelper(productIds: [id], defaults: try emptyDefaults(), observeUpdates: false)
        let found = try await coldStart.refreshEntitlements()
        XCTAssertEqual(found, 1)
        XCTAssertTrue(coldStart.isProductPurchased(id))
        let restoredDefaults = try emptyDefaults()
        let restored = IAPHelper(productIds: [id], defaults: restoredDefaults, observeUpdates: false)
        let count = try await restored.restorePurchases()
        XCTAssertEqual(count, 1)
        XCTAssertTrue(restoredDefaults.bool(forKey: id))
        let other = IAPHelper(productIds: ["other"], defaults: try emptyDefaults(), observeUpdates: false)
        let unrelated = try await other.refreshEntitlements()
        XCTAssertEqual(unrelated, 0)
        XCTAssertFalse(other.isProductPurchased(id))
    }

    func testPendingApprovalUnlocksOnlyAfterVerifiedUpdate() async throws {
        let session = try session()
        session.askToBuyEnabled = true
        defer { session.askToBuyEnabled = false; session.clearTransactions() }
        let center = NotificationCenter()
        let helper = IAPHelper(productIds: [id], defaults: try emptyDefaults(), notificationCenter: center)
        let products = try await helper.requestProducts()
        let product = try XCTUnwrap(products.first)
        let result = try await helper.buyProduct(product)
        XCTAssertEqual(result, .pending)
        XCTAssertFalse(helper.isProductPurchased(id))
        let purchase = try XCTUnwrap(session.allTransactions().first)
        let notification = Notification.Name(IAPHelper.IAPHelperPurchaseNotification)
        let approved = expectation(forNotification: notification, object: nil, notificationCenter: center)
        try session.approveAskToBuyTransaction(identifier: purchase.identifier)
        await fulfillment(of: [approved], timeout: 10)
        XCTAssertTrue(helper.isProductPurchased(id))
    }

    func testRefundOnlyRemovesMatchingStoreKitUnlock() async throws {
        let session = try session()
        defer { session.clearTransactions() }
        let defaults = try emptyDefaults()
        let buyer = IAPHelper(productIds: [id], defaults: defaults, observeUpdates: false)
        let products = try await buyer.requestProducts()
        let product = try XCTUnwrap(products.first)
        let result = try await buyer.buyProduct(product)
        XCTAssertEqual(result, .unlocked)
        let legacy = try emptyDefaults()
        legacy.set(true, forKey: id)
        let existing = IAPHelper(productIds: [id], defaults: legacy, observeUpdates: false)
        _ = try await existing.refreshEntitlements()
        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: transaction.identifier)
        let restarted = IAPHelper(productIds: [id], defaults: defaults, observeUpdates: false)
        let count = try await restarted.restorePurchases()
        XCTAssertEqual(count, 0)
        XCTAssertFalse(restarted.isProductPurchased(id))
        _ = try await existing.refreshEntitlements()
        XCTAssertTrue(existing.isProductPurchased(id))
    }

    func testLegacyPurchaseIsVisibleToModernStoreKit() async throws {
        let session = try session()
        defer { session.clearTransactions() }
        let legacy = LegacyBuyer(id: id)
        let request = SKProductsRequest(productIdentifiers: [id])
        request.delegate = legacy
        SKPaymentQueue.default().add(legacy)
        defer { request.cancel(); SKPaymentQueue.default().remove(legacy) }
        request.start()
        await fulfillment(of: [legacy.finished], timeout: 15)
        let defaults = try emptyDefaults()
        let helper = IAPHelper(productIds: [id], defaults: defaults, observeUpdates: false)
        let count = try await helper.restorePurchases()
        XCTAssertEqual(count, 1)
        XCTAssertTrue(helper.isProductPurchased(id))
        XCTAssertTrue(defaults.bool(forKey: id))
    }
}
#endif
