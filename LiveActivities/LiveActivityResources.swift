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

extension Locale.Language {
    var layoutDirection: LayoutDirection? {
        switch characterDirection {
        case .leftToRight: .leftToRight
        case .rightToLeft: .rightToLeft
        default: nil
        }
    }
}

extension LiveActivityContent {
    // Use the English string when a key has no translation in the selected language.
    private static let englishFallbackBundle = localizationBundle(for: "en")

    var localizedLayoutDirection: LayoutDirection? {
        localizationCode.map(Locale.Language.init(identifier:))?.layoutDirection
    }

    private var localizationCode: String? {
        if let languageCode { return languageCode }

        // Recover the language for older activities without a saved code.
        // Try full identifiers first because preferredLanguageCodes only contains base language codes.
        let preferences = Locale.preferredLanguages + Locale.preferredLanguageCodes + ["en"]
        return Bundle.preferredLocalizations(from: Bundle.containingApp.localizations, forPreferences: preferences).first
    }

    private static func localizationBundle(for languageCode: String) -> Bundle? {
        Bundle.containingApp.url(forResource: languageCode, withExtension: "lproj").flatMap(Bundle.init(url:))
    }

    func localizedText(_ key: String) -> Text {
        guard let bundle = localization(for: key).bundle else { return Text(verbatim: key) }
        return Text(LocalizedStringKey(key), bundle: bundle)
    }

    func localizedString(_ key: String) -> String {
        localization(for: key).translation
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

    private func localization(for key: String) -> (bundle: Bundle?, translation: String) {
        let bundle = localizationCode.flatMap(Self.localizationBundle(for:)) ?? .containingApp
        let translation = bundle.localizedString(forKey: key, value: nil, table: nil)
        if translation != key, !translation.isEmpty { return (bundle, translation) }

        let fallback = Self.englishFallbackBundle?.localizedString(forKey: key, value: nil, table: nil)
        return (Self.englishFallbackBundle, fallback ?? key)
    }
}
