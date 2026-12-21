import UIKit
import CoreData

@main
@MainActor
@objc(AXAppDelegate)
final class AXAppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    var project: Project?
    private(set) var dataReady = false
    private var readWarningPending = false
    private var warningScheduled = false
    private weak var storeWarning: UIAlertController?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        application.applicationSupportsShakeToEdit = true
        guard let store = AXDataStore.sharedInstance(), let context = store.managedObjectContext,
              Self.setupBasicProject(in: store) else {
            // Let the scene show the recovery screen without creating an empty workspace.
            return true
        }
        dataReady = true
        for name in [Notification.Name("AXStoreReadFailed"), Notification.Name("AXStoreSaveFailed")] {
            NotificationCenter.default.addObserver(self, selector: #selector(storeFailed(_:)), name: name, object: store)
        }
        let settings = SettingsManager()
        settings.setupInitial()
        configureAppearance()
        settings.defaultProjectCheck()
        _ = IAPProducts.store
        NotificationCenter.default.addObserver(self, selector: #selector(contextDidSave(_:)),
                                               name: .NSManagedObjectContextDidSave, object: context)
        WatchCommunication.shared.appDelegate = self
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default Configuration", sessionRole: session.role)
        config.delegateClass = AXTimesSceneDelegate.self
        return config
    }

    static func setupBasicProject(in store: AXDataStore) -> Bool {
        guard let context = store.managedObjectContext,
              let request = context.persistentStoreCoordinator?.managedObjectModel
                .fetchRequestTemplate(forName: "BasicProject_Request"),
              let existing = try? context.fetch(request) else { return false }
        if !existing.isEmpty { return true }
        guard let draft = store.editingContext() else { return false }
        let basic = Project(context: draft)
        basic.name = GlobalConstants.basicGlobalProjectName
        basic.projectDescription = ""
        basic.hourlyWage = .zero
        basic.defaultComment = ""
        basic.colourAsHex = "#359BA5"
        basic.roundingBehaviour = 0
        basic.timeUnit = 1
        basic.position = -1
        basic.defaultProject = true
        basic.basicProject = true
        basic.budget = nil
        basic.active = true
        basic.code = ""
        basic.useSubProjectsBudget = false
        basic.filterActive = true
        basic.partialFilterActive = true
        let now = NSDate()
        basic.creationDate = now
        basic.lastModifiedDate = now
        basic.identifier = UUID().uuidString
        return store.commitEdit(draft, afterSave: nil) == .saved
    }

    @objc private nonisolated func storeFailed(_ notification: Notification) {
        let readFailed = notification.name == Notification.Name("AXStoreReadFailed")
        DispatchQueue.main.async { [weak self] in
            if readFailed { self?.readWarningPending = true }
            self?.presentStoreWarning()
        }
    }

    private func presentStoreWarning() {
        guard let store = AXDataStore.sharedInstance(), store.hasPendingSaveFailure || readWarningPending,
              !warningScheduled, window?.windowScene?.activationState == .foregroundActive,
              var host = window?.rootViewController else { return }
        while let child = host.presentedViewController { host = child }
        if host === storeWarning && !host.isBeingDismissed { return }
        if host.viewIfLoaded?.window == nil || host.isBeingPresented || host.isBeingDismissed || host is UIAlertController {
            warningScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.warningScheduled = false
                self?.presentStoreWarning()
            }
            return
        }
        let saveFailed = store.hasPendingSaveFailure
        let alert = UIAlertController(title: (saveFailed ? "StoreSaveTitle" : "StoreReadTitle").localized,
                                      message: (saveFailed ? "StoreSaveMessage" : "StoreReadMessage").localized,
                                      preferredStyle: .alert)
        storeWarning = alert
        readWarningPending = false
        if saveFailed {
            alert.addAction(UIAlertAction(title: "StoreRetry".localized, style: .default) { [weak self] _ in
                self?.storeWarning = nil
                _ = store.savePendingChanges()
            })
        }
        alert.addAction(UIAlertAction(title: "OK", style: .cancel) { [weak self] _ in
            self?.storeWarning = nil
            if !saveFailed && store.hasPendingSaveFailure { self?.presentStoreWarning() }
        })
        host.present(alert, animated: true)
    }

    func resume() {
        guard dataReady, let store = AXDataStore.sharedInstance() else { return }
        if store.hasPendingSaveFailure { _ = store.savePendingChanges() }
        presentStoreWarning()
    }

    func applicationWillResignActive(_ application: UIApplication) {
        guard dataReady, let store = AXDataStore.sharedInstance(), store.savePendingChanges() else { return }
        writeToSharedSpace()
    }

    @objc private func contextDidSave(_ notification: Notification) {
        // Only registered for the store's main-queue context.
        for key in [NSInsertedObjectsKey, NSUpdatedObjectsKey, NSDeletedObjectsKey] {
            if let objects = notification.userInfo?[key] as? Set<NSManagedObject>,
               objects.contains(where: { $0 is DayEntry || $0 is Pause }) {
                writeToSharedSpace()
                return
            }
        }
    }

    private func configureAppearance() {
        let accent = ColorPalette.signature
        UITableView.appearance(whenContainedInInstancesOf: [UIPickerView.self]).backgroundColor = .clear
        UIPickerView.appearance().backgroundColor = .white
        UITabBar.appearance().tintColor = accent
        UITabBar.appearance().barTintColor = .white
        UIBarButtonItem.appearance().tintColor = .white
        let bar = UINavigationBar.appearance()
        bar.barTintColor = accent
        bar.titleTextAttributes = [.foregroundColor: UIColor.white]
        bar.tintColor = .white
        UIButton.appearance(whenContainedInInstancesOf: [UINavigationBar.self]).tintColor = .white
        bar.isTranslucent = false
        let style = UINavigationBarAppearance()
        style.configureWithOpaqueBackground()
        style.backgroundColor = accent
        style.titleTextAttributes = [.foregroundColor: UIColor.white]
        style.largeTitleTextAttributes = style.titleTextAttributes
        bar.standardAppearance = style
        bar.scrollEdgeAppearance = style
        bar.compactAppearance = style
        UITableView.appearance().backgroundColor = UIColor(white: 240/255, alpha: 1)
        UITextField.appearance().textColor = .black
        UITextView.appearance().backgroundColor = .white
        UITableViewCell.appearance().backgroundColor = .white
        UITableViewCell.appearance().tintColor = accent
        UILabel.appearance().highlightedTextColor = .black
        UISegmentedControl.appearance().tintColor = accent
    }

    @discardableResult
    func open(_ url: URL, source: String?) -> Bool {
        guard dataReady, UIApplication.topViewController() != nil else { return false }
        // Shared JSON files from the companion app use the confirmed restore flow.
        let isBackupFile = url.isFileURL && url.pathExtension.lowercased() == "json"
        if !isBackupFile && source?.hasPrefix("com.aximilate") == true {
            guard url.query == "readPasteboardData" else { return false }
            handleImportOldData(url)
        } else {
            handleRestoreBackup(url)
        }
        return true
    }

    func application(_ app: UIApplication, open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        open(url, source: options[.sourceApplication] as? String)
    }
}

@MainActor
@objc(AXTimesSceneDelegate)
final class AXTimesSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var delegate: AXAppDelegate? { UIApplication.shared.delegate as? AXAppDelegate }
    private var pendingURL: UIOpenURLContext?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene, let delegate else { return }
        let window = UIWindow(windowScene: scene)
        self.window = window
        window.rootViewController = delegate.dataReady
            ? UIStoryboard(name: "MainStoryboard", bundle: nil).instantiateInitialViewController()
            : Self.recoveryController()
        delegate.window = window
        if delegate.dataReady { pendingURL = options.urlContexts.first }
        window.makeKeyAndVisible()
    }

    static func recoveryController() -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .systemBackground
        let label = UILabel()
        label.numberOfLines = 0
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.text = "database_open_failed".localized
        label.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(label)
        let guide = controller.view.layoutMarginsGuide
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            label.centerYAnchor.constraint(equalTo: guide.centerYAnchor)
        ])
        return controller
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        delegate?.resume()
        if let pendingURL {
            self.pendingURL = nil
            delegate?.open(pendingURL.url, source: pendingURL.options.sourceApplication)
        }
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        guard let item = contexts.first else { return }
        delegate?.open(item.url, source: item.options.sourceApplication)
    }

    func sceneWillResignActive(_ scene: UIScene) {
        delegate?.applicationWillResignActive(.shared)
    }
}
