//
//  UIViewController+Container.m
//  UIViewController+Container
//
//  Created by Peter Paulis on 20.4.2013.
//  Copyright (c) 2013 Peter Paulis. All rights reserved.
//  min:60 - Building perfect apps - https://min60.com

import UIKit

extension UIViewController {
    @objc(containerAddChildViewController:toContainerView:useAutolayout:)
    func embed(_ child: UIViewController, in container: UIView, useAutoLayout: Bool) {
        child.view.frame = CGRect(origin: .zero, size: container.bounds.size)
        addChild(child)
        container.addSubview(child.view)
        child.didMove(toParent: self)
        container.bringSubviewToFront(child.view)
        guard useAutoLayout else { return }
        child.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            child.view.topAnchor.constraint(equalTo: container.topAnchor),
            child.view.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        container.layoutIfNeeded()
    }

    @objc(containerAddChildViewController:toContainerView:)
    func embed(_ child: UIViewController, in container: UIView) {
        embed(child, in: container, useAutoLayout: false)
    }

    @objc(containerAddChildViewController:parentView:)
    private func embed(_ child: UIViewController, parentView: UIView) {
        embed(child, in: parentView)
    }

    @objc(containerAddChildViewController:)
    func embed(_ child: UIViewController) {
        embed(child, in: view)
    }

    @objc(containerRemoveChildViewController:)
    func detach(_ child: UIViewController) {
        child.willMove(toParent: nil)
        child.view.removeFromSuperview()
        child.removeFromParent()
    }
}
