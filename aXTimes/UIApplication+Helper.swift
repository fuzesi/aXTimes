//
//  UIApplication+Helper.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 19/04/2017.
//  Copyright © 2017 aXimilate. All rights reserved.
//

import UIKit
import Foundation

extension UIApplication {
    private static var activeRootViewController: UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive && $0.keyWindow != nil }
        return scene?.keyWindow?.rootViewController ?? UIApplication.shared.delegate?.window??.rootViewController
    }

    @objc class func topViewController(base: UIViewController? = UIApplication.activeRootViewController) -> UIViewController? {

        if let nav = base as? UINavigationController {
            return topViewController(base: nav.visibleViewController)
        }

        if let tab = base as? UITabBarController {
            let moreNavigationController = tab.moreNavigationController

            if let top = moreNavigationController.topViewController, top.view.window != nil {
                return topViewController(base: top)
            } else if let selected = tab.selectedViewController {
                return topViewController(base: selected)
            }
        }

        if let presented = base?.presentedViewController {
            return topViewController(base: presented)
        }

        return base
    }
}
