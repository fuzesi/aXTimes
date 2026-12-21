//
//  ColorLeftSideTableViewCell.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 23/09/2016.
//  Copyright © 2016 aXimilate. All rights reserved.
//

import UIKit

class ColorLeftSideTableViewCell: AXNibTableCell {

    @IBOutlet weak var customTextLabel: UILabel!
    @IBOutlet weak var customDetailTextLabel: UILabel!
    @IBOutlet weak var colorView: UIView!

    override func configureCell() {
        self.selectionStyle = .default
        self.customDetailTextLabel.text = ""
        self.contentView.preservesSuperviewLayoutMargins = true
        self.preservesSuperviewLayoutMargins = true

        SettingsStyle.label(customTextLabel)
        SettingsStyle.label(customDetailTextLabel, value: true)
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        let color = colorView.backgroundColor
        super.setSelected(selected, animated: animated)

        if selected {
            colorView.backgroundColor = color
        }
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        let color = colorView.backgroundColor
        super.setHighlighted(highlighted, animated: animated)

        if highlighted {
            colorView.backgroundColor = color
        }
    }
}
