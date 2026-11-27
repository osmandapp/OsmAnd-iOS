//
//  UnfoldedScreenMode.swift
//  OsmAnd Maps
//
//  Created by Vladyslav Lysenko on 24.11.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

@objc
enum UnfoldedScreenMode: Int32, CaseIterable {
    case never
    case heldUpright
    case heldSideways
    case always

    static let defaultMode: UnfoldedScreenMode = .heldSideways

    var title: String {
        switch self {
        case .never: localizedString("shared_string_never")
        case .heldUpright: localizedString("unfolded_screen_held_upright")
        case .heldSideways: localizedString("unfolded_screen_held_sideways")
        case .always: localizedString("shared_string_always")
        }
    }

    var description: String {
        switch self {
        case .never: localizedString("unfolded_screen_never_descr")
        case .heldUpright: localizedString("unfolded_screen_held_upright_descr")
        case .heldSideways: localizedString("unfolded_screen_held_sideways_descr")
        case .always: localizedString("unfolded_screen_always_descr")
        }
    }

    func layoutMode(isHeldSideways: Bool) -> ScreenLayoutMode {
        switch self {
        case .never: .portrait
        case .heldUpright: isHeldSideways ? .portrait : .landscape
        case .heldSideways: isHeldSideways ? .landscape : .portrait
        case .always: .landscape
        }
    }
}
