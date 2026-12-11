//
//  ColorCollectionHandlerAccessibility.swift
//  OsmAnd Maps
//
//  Created by Vitaliy Sova on 09.12.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit
import Accessibility

@objcMembers
final class ColorCollectionHandlerAccessibility: NSObject {
    private static let predefinedColorNameKeys: [Int: String] = [
        0xEECC22: "rendering_value_darkyellow_name",
        0xD00D0D: "rendering_value_red_name",
        0xFF5020: "rendering_value_orange_name",
        0xEEEE10: "rendering_value_yellow_name",
        0x88E030: "rendering_value_lightgreen_name",
        0x00842B: "rendering_value_green_name",
        0x10C0F0: "rendering_value_lightblue_name",
        0x1010A0: "rendering_value_blue_name",
        0xA71DE1: "rendering_value_purple_name",
        0xE044BB: "rendering_value_pink_name",
        0x8E2512: "rendering_value_brown_name",
        0x000001: "rendering_value_black_name"
    ]

    static func label(forColorInt colorInt: Int) -> String {
        let rgb = colorInt & 0xFFFFFF
        let name = predefinedColorNameKeys[rgb].map { localizedString($0) } ?? OAUtilities.capitalizeFirstLetter(UIColor(rgb: rgb).accessibilityName) ?? ""
        let alpha = alpha(ofColorInt: colorInt)
        guard alpha != 0xFF else { return name }

        let transparency = max(1, Int((Double(0xFF - alpha) * 100 / 0xFF).rounded()))
        let transparencyValue = NumberFormatter.localizedString(from: NSNumber(value: Double(transparency) / 100), number: .percent)
        let transparencyDescription = String(format: localizedString("ltr_or_rtl_combine_via_space"), localizedString("shared_string_transparency"), transparencyValue)
        return String(format: localizedString("ltr_or_rtl_combine_via_comma"), name, transparencyDescription)
    }

    static func traits(forSelected selected: Bool) -> UIAccessibilityTraits {
        selected ? [.button, .selected] : .button
    }

    static func configure(_ cell: OAColorsCollectionViewCell, colorInt: Int, selected: Bool, customActions: [UIAccessibilityCustomAction]) {
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = label(forColorInt: colorInt)
        cell.accessibilityTraits = traits(forSelected: selected)
        cell.accessibilityCustomContent = [AXCustomContent(label: "HEX", value: hexString(forColorInt: colorInt))]
        cell.accessibilityCustomActions = customActions
    }

    private static func hexString(forColorInt colorInt: Int) -> String {
        alpha(ofColorInt: colorInt) == 0xFF
            ? String(format: "#%06lX", colorInt & 0xFFFFFF)
            : String(format: "#%08lX", colorInt & 0xFFFFFFFF)
    }

    private static func alpha(ofColorInt colorInt: Int) -> Int {
        (colorInt >> 24) & 0xFF
    }
}
