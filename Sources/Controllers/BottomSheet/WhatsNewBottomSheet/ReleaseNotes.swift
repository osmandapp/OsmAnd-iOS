//
//  ReleaseNotes.swift
//  OsmAnd Maps
//
//  Created by Dmitry Svetlichny on 07.12.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import Foundation

@objcMembers
final class ReleaseNotes: NSObject {
    static var currentText: String? {
        let key = "ios_release_" + OAAppVersion.getWithSeparator("_")
        let text = localizedString(key)
        guard text != key, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }
    
    static func hasUnseenReleaseNotes() -> Bool {
        guard let text = currentText else { return false }
        return HashHelper.md5Hex(text) != OAAppSettings.sharedManager().lastShownReleaseNotes
    }
    
    static func markAsShown(_ text: String) {
        OAAppSettings.sharedManager().lastShownReleaseNotes = HashHelper.md5Hex(text)
    }
}
