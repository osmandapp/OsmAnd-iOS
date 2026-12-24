//
//  NewBadge.swift
//  OsmAnd Maps
//
//  Created by Dmitry Svetlichny on 24.12.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

@objcMembers
final class NewBadge: NSObject {
    private static let fontScale: CGFloat = 11 / 17
    private static let backgroundAlpha: CGFloat = 0.15
    
    private override init() {}
    
    static func add(to label: UILabel, lastVersion: String) {
        guard OAAppVersion.getWithSeparator(".").compare(lastVersion, options: .numeric) != .orderedDescending, let title = label.attributedText, let titleFont = label.font else { return }
        let text = localizedString("shared_string_new")
        let image = createImage(text: text.uppercased(), titleFont: titleFont)
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = CGRect(origin: CGPoint(x: 0, y: (titleFont.capHeight - image.size.height) / 2), size: image.size)
        attachment.accessibilityLabel = text
        let result = NSMutableAttributedString(attributedString: title)
        result.append(NSAttributedString(string: "  "))
        result.append(NSAttributedString(attachment: attachment))
        result.addAttribute(.foregroundColor, value: UIColor.textColorActive, range: NSRange(location: result.length - 1, length: 1))
        label.attributedText = result
    }
    
    private static func createImage(text: String, titleFont: UIFont) -> UIImage {
        let font = UIFont.systemFont(ofSize: titleFont.pointSize * fontScale, weight: .semibold)
        let attributedText = NSAttributedString(string: text, attributes: [.font: font])
        let textSize = attributedText.size()
        let bounds = CGRect(x: 0, y: 0, width: ceil(textSize.width + textSize.height), height: titleFont.pointSize)
        return UIGraphicsImageRenderer(bounds: bounds).image { _ in
            UIColor.black.withAlphaComponent(backgroundAlpha).setFill()
            UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2).fill()
            attributedText.draw(at: CGPoint(x: (bounds.width - textSize.width) / 2, y: (bounds.height - textSize.height) / 2))
        }.withRenderingMode(.alwaysTemplate)
    }
}
