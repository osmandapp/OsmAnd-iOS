// Copyright © 2026 OsmAnd. All rights reserved.

import SwiftUI

extension Bundle {
    static let containingApp: Bundle = {
        let mainBundle = Bundle.main
        guard mainBundle.bundleURL.pathExtension == "appex" else { return mainBundle }

        // The extension is inside OsmAnd Maps.app/PlugIns.
        let appURL = mainBundle.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        guard appURL.pathExtension == "app" else { return mainBundle }
        return Bundle(url: appURL) ?? mainBundle
    }()
}

enum LiveActivityColors {
    static let accent = Color("iconColorSelected", bundle: .containingApp)
    static let roundabout = Color("navArrowCircleColor", bundle: .containingApp)
    static let exitNumber = Color("widgetValueColor", bundle: .containingApp)

    static let lockScreenBackground: Color = {
        // Resolve the dark variant before the Lock Screen supplies its color scheme.
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)
        guard let color = UIColor(named: "groupBg", in: .containingApp, compatibleWith: darkTraits) else { return .black }
        return Color(uiColor: color.resolvedColor(with: darkTraits))
    }()
}

extension LayoutDirection {
    init?(languageCode: String) {
        switch Locale.Language(identifier: languageCode).characterDirection {
        case .leftToRight:
            self = .leftToRight
        case .rightToLeft:
            self = .rightToLeft
        default:
            return nil
        }
    }
}

extension LiveActivityContent {
    private static let englishBundle = localizationBundle(for: "en")

    var localizedLayoutDirection: LayoutDirection? {
        displayLanguageCode.flatMap(LayoutDirection.init(languageCode:))
    }

    private var displayLanguageCode: String? {
        // Older activity states have no language code. Match preferences against the app's available languages.
        languageCode ?? Bundle.preferredLocalizations(from: Bundle.containingApp.localizations,
                                                     forPreferences: Locale.preferredLanguages + ["en"]).first
    }

    func localizedString(_ key: String) -> String {
        let bundle = displayLanguageCode.flatMap(Self.localizationBundle(for:)) ?? .containingApp
        let translation = bundle.localizedString(forKey: key, value: nil, table: nil)
        if translation != key, !translation.isEmpty { return translation }
        return Self.englishBundle?.localizedString(forKey: key, value: nil, table: nil) ?? key
    }

    func accessibilityTitle(for kind: LiveActivityKind) -> String {
        let activityName = localizedString(kind == .navigation ? "shared_string_navigation" : "record_plugin_name")
        let instruction: String
        if isLocationUnavailable {
            instruction = localizedString("shared_string_location_unknown")
        } else if kind == .navigation, phase == .active, turnType.isRoundAbout() {
            instruction = String(format: localizedString("route_roundabout"), exitNumber)
        } else {
            instruction = title
        }
        return [activityName, instruction == activityName ? "" : instruction]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private static func localizationBundle(for languageCode: String) -> Bundle? {
        Bundle.containingApp.url(forResource: languageCode, withExtension: "lproj").flatMap(Bundle.init(url:))
    }
}
