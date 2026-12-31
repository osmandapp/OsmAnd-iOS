//
//  DownloadingCell.swift
//  OsmAnd Maps
//
//  Created by Max Kojin on 01/06/24.
//  Copyright © 2024 OsmAnd. All rights reserved.
//

final class DownloadingCell: OARightIconTableViewCell {
    private static let rightIconSize: CGFloat = 30
    private static let rightIconPlateSize: CGFloat = 42
    private static let rightIconPlateCornerRadius: CGFloat = 10

    @IBOutlet weak var rightButton: UIButton!
    @IBOutlet private weak var rightIconWidthConstraint: NSLayoutConstraint!
    @IBOutlet private weak var rightIconHeightConstraint: NSLayoutConstraint!

    override func prepareForReuse() {
        super.prepareForReuse()
        rightIconPlateVisibility(show: false)
    }

    func rightButtonVisibility(show: Bool) {
        rightButton.isHidden = !show
        updateMargins()
    }

    func rightIconPlateVisibility(show: Bool) {
        let size = show ? Self.rightIconPlateSize : Self.rightIconSize
        rightIconWidthConstraint.constant = size
        rightIconHeightConstraint.constant = size
        rightIconView.backgroundColor = show ? .quaternarySystemFill : nil
        rightIconView.layer.cornerRadius = show ? Self.rightIconPlateCornerRadius : 0
        rightIconView.layer.cornerCurve = .continuous
    }
    
    func configurePurchasePlanButton() {
        rightButton.configuration = .purchasePlanButtonConfiguration(title: localizedString("shared_string_get"))
        rightButton.layer.cornerRadius = 6
        rightButton.layer.masksToBounds = true
        rightButton.semanticContentAttribute = .forceLeftToRight
        rightButton.setContentHuggingPriority(.required, for: .horizontal)
        rightButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        // Visual-only button: tap handling is intentionally routed through cell selection.
        rightButton.isUserInteractionEnabled = false
    }
}
