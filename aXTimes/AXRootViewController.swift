import UIKit

@objc(AXRootViewController)
final class AXRootViewController: UIViewController, UIGestureRecognizerDelegate {
    @objc var contentViewController: UIViewController!
    @objc var leftMenuViewController: UIViewController!
    @objc private let contentViewContainer = UIView()
    private let overlay = UIButton(type: .custom)
    private var visible = false
    private var moving = false
    private var panStart: CGFloat = 0
    private var width: CGFloat { view.bounds.width / 2 + 115 }

    override func awakeFromNib() {
        super.awakeFromNib()
        MainActor.assumeIsolated { configureTabs() }
    }

    private func configureTabs() {
        guard let storyboard,
              let tabs = storyboard.instantiateViewController(withIdentifier: "contentViewController") as? UITabBarController,
              let report = storyboard.instantiateViewController(withIdentifier: "AXSummaryCalendarViewController") as? AXSummaryCalendarViewController else { return }
        let live = storyboard.instantiateViewController(withIdentifier: "AXMainViewController")
        let detail = AXOverviewViewController()
        let date = SelectedDateViewModel(date: Date())
        detail.selectedDateViewModel = date
        report.selectedDateViewModel = date
        report.title = "Report_tab_title".localized
        func tab(_ controller: UIViewController, _ title: String, _ icon: String) -> UINavigationController {
            let navigation = UINavigationController(rootViewController: controller)
            navigation.title = title.localized
            navigation.tabBarItem.image = UIImage(systemName: icon)
            navigation.tabBarItem.selectedImage = UIImage(systemName: icon + ".fill") ?? navigation.tabBarItem.image
            return navigation
        }
        tabs.tabBar.tintColor = DetailPalette.teal
        tabs.tabBar.unselectedItemTintColor = DetailPalette.ink
        tabs.viewControllers = [tab(live, "Live", "clock"), tab(detail, "Detail", "circle.grid.3x3"),
                                tab(report, "Report_tab_title", "list.bullet.rectangle"),
                                tab(AXOverviewSettingsTableViewController(), "Settings", "gearshape")]
        if !UserDefaults.standard.bool(forKey: "TABBAR_FIRST_START") {
            tabs.selectedIndex = 3
            UserDefaults.standard.set(true, forKey: "TABBAR_FIRST_START")
        }
        contentViewController = tabs
        leftMenuViewController = UINavigationController(rootViewController: AXLeftMenuViewController())
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let leftMenuViewController, let contentViewController else { return }
        for (child, container) in [(leftMenuViewController, UIView()), (contentViewController, contentViewContainer)] {
            container.frame = view.bounds
            container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(container)
            addChild(child)
            container.addSubview(child.view)
            child.didMove(toParent: self)
        }
        let layer = contentViewContainer.layer
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = .zero
        layer.shadowOpacity = 0.6
        layer.shadowRadius = 12
        contentViewController.view.frame = contentViewContainer.bounds
        contentViewController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.frame = contentViewContainer.bounds
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.addTarget(self, action: #selector(hideMenuViewController), for: .touchUpInside)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        pan.delegate = self
        view.addGestureRecognizer(pan)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        leftMenuViewController?.view.frame = CGRect(x: 0, y: 0, width: width, height: view.bounds.height)
        if !moving { contentViewContainer.frame = view.bounds.offsetBy(dx: visible ? width : 0, dy: 0) }
        contentViewContainer.layer.shadowPath = UIBezierPath(rect: contentViewContainer.bounds).cgPath
    }

    private var allowsMenu: Bool {
        guard let tabs = contentViewController as? UITabBarController else { return false }
        return [1, 2].contains(tabs.selectedIndex)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let x = touch.location(in: view).x
        return allowsMenu && (visible || x < 20 || x > view.bounds.width - 20)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let speed = pan.velocity(in: view)
        return allowsMenu && abs(speed.x) > abs(speed.y)
    }

    // The legacy side-menu category also exposes a right menu, which this app never uses.
    @objc func presentRightMenuViewController() {}
    @objc func presentLeftMenuViewController() { setMenu(true) }
    @objc func hideMenuViewController() { setMenu(false) }

    private func setMenu(_ open: Bool) {
        view.window?.endEditing(true)
        if open { contentViewContainer.addSubview(overlay) }
        visible = open
        moving = true
        UIView.animate(withDuration: 0.35) {
            self.contentViewContainer.frame.origin.x = open ? self.width : 0
        } completion: { _ in
            self.moving = false
            if !self.visible { self.overlay.removeFromSuperview() }
            self.view.setNeedsLayout()
        }
    }

    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            moving = true
            panStart = contentViewContainer.frame.minX
            contentViewContainer.addSubview(overlay)
            view.window?.endEditing(true)
        case .changed:
            contentViewContainer.frame.origin.x = min(width, max(0, panStart + pan.translation(in: view).x))
        case .ended:
            let velocity = pan.velocity(in: view).x
            let x = contentViewContainer.frame.minX
            setMenu(velocity > 0 ? x >= 60 : velocity == 0 && x >= width / 2)
        case .cancelled, .failed: setMenu(false)
        default: break
        }
    }

    override var childForStatusBarStyle: UIViewController? { contentViewController }
    override var childForStatusBarHidden: UIViewController? { contentViewController }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { contentViewController?.preferredStatusBarUpdateAnimation ?? .fade }
}

extension UIViewController {
    var menuRoot: AXRootViewController? {
        var current: UIViewController? = self
        while let controller = current {
            if let root = controller as? AXRootViewController { return root }
            current = controller.parent
        }
        return nil
    }
}
