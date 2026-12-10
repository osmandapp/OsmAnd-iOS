//
//  ScreenLayoutMode.swift
//  OsmAnd Maps
//
//  Created by Vladyslav Lysenko on 10.08.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

@objc
enum ScreenLayoutMode: Int32, CaseIterable {
    case portrait
    case landscape

    var title: String {
        switch self {
        case .portrait:
            localizedString("map_orientation_portrait")
        case .landscape:
            localizedString("map_orientation_landscape")
        }
    }

    var isPortrait: Bool {
        self == .portrait
    }

    var key: String {
        switch self {
        case .portrait: "portrait"
        case .landscape: "landscape"
        }
    }
    
    static func `default`(forAppMode appMode: OAApplicationMode) -> ScreenLayoutMode {
        // Shared widgets use the base preferences regardless of the current map layout.
        OAAppSettings.sharedManager().useSeparateLayouts.get(appMode) ? current(forAppMode: appMode) : .portrait
    }

    static func current(forAppMode appMode: OAApplicationMode) -> ScreenLayoutMode {
        let orientationHelper = ScreenOrientationHelper.sharedInstance
        if orientationHelper.isUnfoldedScreen() {
            let mode = UnfoldedScreenMode(rawValue: OAAppSettings.sharedManager().unfoldedScreenMode.get(appMode)) ?? .defaultMode
            return mode.layoutMode(isHeldSideways: orientationHelper.isUnfoldedScreenHeldSideways())
        }
        return orientationHelper.isLandscapeForWidgetLayout() ? .landscape : .portrait
    }
}

@objcMembers
final class ScreenLayoutModeWrapper: NSObject {
    static func `default`(forAppMode appMode: OAApplicationMode) -> ScreenLayoutMode {
        ScreenLayoutMode.default(forAppMode: appMode)
    }

    static func current(forAppMode appMode: OAApplicationMode) -> ScreenLayoutMode {
        ScreenLayoutMode.current(forAppMode: appMode)
    }

    static func key(for mode: ScreenLayoutMode) -> String {
        mode.key
    }

    static func key(forNumber number: Int32) -> String {
        ScreenLayoutMode(rawValue: number)?.key ?? ""
    }

    static func allValues() -> [NSNumber] {
        ScreenLayoutMode.allCases.map { NSNumber(value: $0.rawValue) }
    }
}
