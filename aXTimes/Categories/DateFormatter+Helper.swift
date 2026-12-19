//
//  DateFormatter+Helper.swift
//  aXTimes
//
//  Created by Christopher Füseschi on 25/01/2017.
//  Copyright © 2017 aXimilate. All rights reserved.
//

import Foundation

extension DateFormatter {
    private static func make(_ pattern: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = pattern
        return formatter
    }

    private static let HHmmPattern = "HH:mm"
    private static let cachedHHmm = make(HHmmPattern)

    @objc(formatter_HH_mm_Static:)
    static func HHmm(isStatic: Bool) -> DateFormatter {
        isStatic ? cachedHHmm : make(HHmmPattern)
    }

    private static let HHmmdMMMPattern = "HH:mm d. MMM"
    private static let cachedHHmmdMMM = make(HHmmdMMMPattern)

    @objc(formatter_HH_mm_d_M_Static:)
    static func HHmmdMMM(isStatic: Bool) -> DateFormatter {
        isStatic ? cachedHHmmdMMM : make(HHmmdMMMPattern)
    }

    private static let HHmmdMMMyyPattern = "HH:mm d. MMM yy"
    private static let cachedHHmmdMMMyy = make(HHmmdMMMyyPattern)

    @objc(formatter_HH_mm_d_M_yy_Static:)
    static func HHmmdMMMyy(isStatic: Bool) -> DateFormatter {
        isStatic ? cachedHHmmdMMMyy : make(HHmmdMMMyyPattern)
    }

    private static let monthYearPattern = "MMMM yyyy"
    private static let cachedMonthYear = make(monthYearPattern)

    @objc(formatter_Month_Year_Static:)
    static func monthYear(isStatic: Bool) -> DateFormatter {
        isStatic ? cachedMonthYear : make(monthYearPattern)
    }

    private static let dayMonthYearPattern = "dd.MM.yyyy"
    private static let cachedDayMonthYear = make(dayMonthYearPattern)

    @objc(formatter_Day_Month_Year_Static:)
    static func dayMonthYear(isStatic: Bool) -> DateFormatter {
        isStatic ? cachedDayMonthYear : make(dayMonthYearPattern)
    }

    private static let dayAbbreviatedMonthYearPattern = "d. MMM yyyy"
    private static let cachedDayAbbreviatedMonthYear = make(dayAbbreviatedMonthYearPattern)

    @objc(formatter_d_MMM_yyyy_Static:)
    static func dayAbbreviatedMonthYear(isStatic: Bool) -> DateFormatter {
        isStatic ? cachedDayAbbreviatedMonthYear : make(dayAbbreviatedMonthYearPattern)
    }

    private static let fulltimeStampPattern = "yyyy-MM-dd'T'hh:mm:ssZ"
    private static let cachedFulltimeStamp = make(fulltimeStampPattern)

    @objc(formatter_fulltimeStamp:)
    static func fulltimeStamp(isStatic: Bool) -> DateFormatter {
        isStatic ? cachedFulltimeStamp : make(fulltimeStampPattern)
    }
}
