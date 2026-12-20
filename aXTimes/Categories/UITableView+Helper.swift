//
//  UITableView+Helper.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 28/04/2017.
//  Copyright © 2017 aXimilate. All rights reserved.
//

import UIKit

extension UITableView {
    @objc func setupHintView(withText text: String) {
        let label = UILabel(frame: CGRect(x: 0,
                                          y: 0,
                                          width: bounds.size.width,
                                          height: bounds.size.height))
        label.text = text
        label.textColor = UIColor.black
        label.textAlignment = .center
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        backgroundView = label
        separatorStyle = .none
    }

    @objc func resetHintView() {
        backgroundView = nil
        separatorStyle = .singleLine
    }

    @discardableResult
    @objc(toggleCheckmark:)
    func toggleCheckmark(_ indexPath: IndexPath) -> Bool {
        let selected = cellForRow(at: indexPath)
        let changed = selected?.accessoryType != .checkmark
        selected?.setSelected(false, animated: true)
        selected?.accessoryType = .checkmark
        // UIKit can retain prepared cells outside the visible rows.
        for section in 0..<numberOfSections {
            for row in 0..<numberOfRows(inSection: section) {
                let other = IndexPath(row: row, section: section)
                if other != indexPath { cellForRow(at: other)?.accessoryType = .none }
            }
        }
        return changed
    }
}
