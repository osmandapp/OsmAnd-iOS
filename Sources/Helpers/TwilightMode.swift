//
//  TwilightMode.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import Foundation
import OsmAndShared

@objc enum TwilightMode: Int32, CaseIterable {

    case sunriseSunset
    case civil
    case nautical
    case astronomical

    var sunTwilight: SunTwilight {
        switch self {
        case .sunriseSunset: .sunriseSunset
        case .civil: .civil
        case .nautical: .nautical
        case .astronomical: .astronomical
        }
    }

    var title: String {
        switch self {
        case .sunriseSunset: localizedString("map_widget_twilight_sunrise_sunset")
        case .civil: localizedString("map_widget_twilight_civil")
        case .nautical: localizedString("map_widget_twilight_nautical")
        case .astronomical: localizedString("map_widget_twilight_astronomical")
        }
    }

    var skyPhase: SunSkyPhase {
        switch self {
        case .sunriseSunset: .day
        case .civil: .civilTwilight
        case .nautical: .nauticalTwilight
        case .astronomical: .astronomicalTwilight
        }
    }

    var dawnTitle: String {
        switch self {
        case .sunriseSunset: localizedString("map_widget_sunrise")
        case .civil: localizedString("map_widget_civil_dawn")
        case .nautical: localizedString("map_widget_nautical_dawn")
        case .astronomical: localizedString("map_widget_astro_dawn")
        }
    }

    var duskTitle: String {
        switch self {
        case .sunriseSunset: localizedString("map_widget_sunset")
        case .civil: localizedString("map_widget_civil_dusk")
        case .nautical: localizedString("map_widget_nautical_dusk")
        case .astronomical: localizedString("map_widget_astro_dusk")
        }
    }

    var nextDawnTitle: String {
        switch self {
        case .sunriseSunset: localizedString("map_widget_next_sunrise")
        case .civil: localizedString("map_widget_next_civil_dawn")
        case .nautical: localizedString("map_widget_next_nautical_dawn")
        case .astronomical: localizedString("map_widget_next_astro_dawn")
        }
    }

    var nextDuskTitle: String {
        switch self {
        case .sunriseSunset: localizedString("map_widget_next_sunset")
        case .civil: localizedString("map_widget_next_civil_dusk")
        case .nautical: localizedString("map_widget_next_nautical_dusk")
        case .astronomical: localizedString("map_widget_next_astro_dusk")
        }
    }
}

@objcMembers
final class TwilightModeWrapper: NSObject {

    static func allValues() -> [NSNumber] {
        TwilightMode.allCases.map { NSNumber(value: $0.rawValue) }
    }

    static func title(forValue value: Int32) -> String {
        mode(forValue: value).title
    }

    static func sunTwilight(forValue value: Int32) -> SunTwilight {
        mode(forValue: value).sunTwilight
    }

    static func dawnTitle(forValue value: Int32) -> String {
        mode(forValue: value).dawnTitle
    }

    static func duskTitle(forValue value: Int32) -> String {
        mode(forValue: value).duskTitle
    }

    static func nextDawnTitle(forValue value: Int32) -> String {
        mode(forValue: value).nextDawnTitle
    }

    static func nextDuskTitle(forValue value: Int32) -> String {
        mode(forValue: value).nextDuskTitle
    }

    private static func mode(forValue value: Int32) -> TwilightMode {
        TwilightMode(rawValue: value) ?? .sunriseSunset
    }
}
