//
//  ColorProjectListTableViewCell.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 23/09/2016.
//  Copyright © 2016 aXimilate. All rights reserved.
//

import UIKit

class ColorProjectListTableViewCell: AXNibTableCell {

    @IBOutlet weak var customTextLabel: UILabel!
    @IBOutlet weak var customDetailTextLabel: UILabel!
    @IBOutlet weak var customDetailTwoTextLabel: UILabel!
    @IBOutlet weak var customSubtitleTextLabel: UILabel!
    @IBOutlet weak var colorView: UIView!

    override func configureCell() {
        self.selectionStyle = .default
        self.customDetailTextLabel.text = ""
        self.customDetailTwoTextLabel.text = ""
        self.customSubtitleTextLabel.text = ""
        self.contentView.preservesSuperviewLayoutMargins = true
        self.preservesSuperviewLayoutMargins = true

        SettingsStyle.label(customTextLabel)
        SettingsStyle.label(customDetailTextLabel, value: true)
        ReportStyle.style([customSubtitleTextLabel, customDetailTwoTextLabel], size: 14,
                          color: DetailPalette.secondary, style: .footnote)
        for label in [customDetailTextLabel, customDetailTwoTextLabel, customSubtitleTextLabel] {
            label?.adjustsFontSizeToFitWidth = true
            label?.minimumScaleFactor = 0.8
        }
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
