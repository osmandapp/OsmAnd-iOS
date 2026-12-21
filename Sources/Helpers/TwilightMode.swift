//
//  TwilightMode.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import Foundation

@objc
enum TwilightMode: Int32, CaseIterable {

    case sunriseSunset
    case civil
    case nautical
    case astronomical

    var zenith: Double {
        switch self {
        case .sunriseSunset: OASunriseSunsetDefaultZenith
        case .civil: 96
        case .nautical: 102
        case .astronomical: 108
        }
    }
}
