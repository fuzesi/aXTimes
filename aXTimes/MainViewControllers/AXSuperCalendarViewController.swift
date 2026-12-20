import UIKit

@objc(AXSuperCalendarViewController)
class AXSuperCalendarViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        for direction: UISwipeGestureRecognizer.Direction in [.left, .right] {
            let gesture = UISwipeGestureRecognizer(target: self, action: #selector(swipe(_:)))
            gesture.direction = direction
            view.addGestureRecognizer(gesture)
        }
    }

    @objc private func swipe(_ gesture: UISwipeGestureRecognizer) {
        navigateForward(gesture.direction == .left)
    }

    func navigateForward(_ forward: Bool) {}
}
