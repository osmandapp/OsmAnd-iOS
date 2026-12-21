//
//  SunDayEventTableViewCell.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

final class SunDayEventTableViewCell: UITableViewCell {

    private static let dotImage = UIImage(systemName: "circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12))

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupCell()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupCell()
    }

    func configure(title: String?, value: String?, phase: SunSkyPhase?, isSelectedTwilight: Bool) {
        let color: UIColor = isSelectedTwilight ? .textColorActive : .textColorPrimary
        let font = isSelectedTwilight
            ? UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold))
            : UIFont.preferredFont(forTextStyle: .body)
        var content = UIListContentConfiguration.valueCell()
        content.text = title
        content.secondaryText = value
        content.image = Self.dotImage
        content.imageProperties.tintColor = phase?.color ?? .clear
        content.textProperties.color = color
        content.textProperties.font = font
        content.secondaryTextProperties.color = color
        content.secondaryTextProperties.font = font
        contentConfiguration = content
    }

    private func setupCell() {
        backgroundColor = .groupBg
        selectionStyle = .none
    }
}
