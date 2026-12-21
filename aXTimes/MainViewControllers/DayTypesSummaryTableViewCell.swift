//
//  DayTypesSummaryTableViewCell.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 02/09/16.
//  Copyright © 2016 aXimilate. All rights reserved.
//

import UIKit

class DayTypesSummaryTableViewCell: AXNibTableCell {

    @IBOutlet weak var workDayImageView: UIImageView!
    @IBOutlet weak var dayOffImageView: UIImageView!
    @IBOutlet weak var publicHolidayImageView: UIImageView!
    @IBOutlet weak var vacationImageView: UIImageView!
    @IBOutlet weak var sicknessImageView: UIImageView!

    @IBOutlet weak var workDayLabel: UILabel!
    @IBOutlet weak var dayOffLabel: UILabel!
    @IBOutlet weak var publicHolidayLabel: UILabel!
    @IBOutlet weak var vacationLabel: UILabel!
    @IBOutlet weak var sicknessLabel: UILabel!

    override func configureCell() {
        self.selectionStyle = .none
        self.contentView.preservesSuperviewLayoutMargins = true
        self.preservesSuperviewLayoutMargins = true

        workDayImageView.image = DayType.workImage
        dayOffImageView.image = DayType.offImage
        publicHolidayImageView.image = DayType.holidayImage
        vacationImageView.image = DayType.vacationImage
        sicknessImageView.image = DayType.sicknessImage

        ReportStyle.style([workDayLabel, dayOffLabel, publicHolidayLabel, vacationLabel, sicknessLabel],
                          size: 19, color: DetailPalette.ink)
    }
}
