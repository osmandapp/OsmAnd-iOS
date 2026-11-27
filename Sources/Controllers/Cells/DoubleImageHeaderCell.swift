//
//  DoubleImageHeaderCell.swift
//  OsmAnd Maps
//
//  Created by Vladyslav Lysenko on 13.08.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

final class DoubleImageHeaderCell: UITableViewCell {
    @IBOutlet private weak var leftBackgroundImageView: UIImageView!
    @IBOutlet private weak var rightBackgroundImageView: UIImageView!
    @IBOutlet private weak var secondBackgroundImageView: UIImageView!
    @IBOutlet private weak var firstBackgroundView: UIView!
    @IBOutlet private weak var secondBackgroundView: UIView!
    @IBOutlet private weak var leftCaptionLabel: UILabel!
    @IBOutlet private weak var rightCaptionLabel: UILabel!
    @IBOutlet private weak var leftBadgeView: UIView!
    @IBOutlet private weak var rightBadgeView: UIView!
    @IBOutlet private weak var leftBadgeLabel: UILabel!
    @IBOutlet private weak var rightBadgeLabel: UILabel!
    @IBOutlet private var captionLayoutConstraints: [NSLayoutConstraint]!

    private let badgeCornerRadius: CGFloat = 11
    private let badgeFontSize: CGFloat = 12

    override func awakeFromNib() {
        super.awakeFromNib()
        let badgeFont = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .systemFont(ofSize: badgeFontSize, weight: .semibold))
        [leftBadgeLabel, rightBadgeLabel].forEach { $0?.font = badgeFont }
        [leftBadgeView, rightBadgeView].forEach {
            $0?.layer.cornerRadius = badgeCornerRadius
            $0?.clipsToBounds = true
        }
    }

    func configure(leftImage: UIImage,
                   rightImage: UIImage,
                   secondImage: UIImage,
                   isSingleView: Bool,
                   cornerRadius: CGFloat,
                   leftTitle: String? = nil,
                   leftBadgeTitle: String? = nil,
                   rightTitle: String? = nil,
                   rightBadgeTitle: String? = nil) {
        leftBackgroundImageView.image = leftImage
        rightBackgroundImageView.image = rightImage
        secondBackgroundImageView.image = secondImage

        configureCaption(title: leftTitle, badgeTitle: leftBadgeTitle, titleLabel: leftCaptionLabel, badgeView: leftBadgeView, badgeLabel: leftBadgeLabel)
        configureCaption(title: rightTitle, badgeTitle: rightBadgeTitle, titleLabel: rightCaptionLabel, badgeView: rightBadgeView, badgeLabel: rightBadgeLabel)
        let showsCaptions = leftTitle != nil || leftBadgeTitle != nil || rightTitle != nil || rightBadgeTitle != nil
        captionLayoutConstraints.forEach { $0.isActive = showsCaptions }

        rightBackgroundImageView.isHidden = !isSingleView
        secondBackgroundView.isHidden = isSingleView

        contentView.backgroundColor = showsCaptions ? .groupBg : .clear
        contentView.layer.cornerRadius = showsCaptions ? cornerRadius : .zero
        firstBackgroundView.backgroundColor = showsCaptions ? .clear : .groupBg
        secondBackgroundView.backgroundColor = showsCaptions ? .clear : .groupBg
        firstBackgroundView.layer.cornerRadius = cornerRadius
        firstBackgroundView.clipsToBounds = true
        secondBackgroundView.layer.cornerRadius = cornerRadius
        secondBackgroundView.clipsToBounds = true
    }

    private func configureCaption(title: String?, badgeTitle: String?, titleLabel: UILabel, badgeView: UIView, badgeLabel: UILabel) {
        titleLabel.text = title
        titleLabel.isHidden = title == nil
        badgeLabel.text = badgeTitle
        badgeView.isHidden = badgeTitle == nil
        badgeView.backgroundColor = .buttonBgColorSecondary
        badgeLabel.textColor = .textColorPrimary
    }
}
