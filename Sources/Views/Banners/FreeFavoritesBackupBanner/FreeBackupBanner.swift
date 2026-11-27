//
//  FreeFavoritesBackupBanner.swift
//  OsmAnd Maps
//
//  Created by Oleksandr Panchenko on 18.07.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

import UIKit

@objcMembers
final class FreeBackupBanner: UIView {
    @objc enum BannerType: Int {
        case favorite
        case settings
        case mapSettingsTopography
        case tracks
    }
    @IBOutlet weak var titleLabel: UILabel!
    @IBOutlet weak var descriptionLabel: UILabel! {
        didSet {
            descriptionLabel.text = localizedString("free_favorites_backup_description")
        }
    }
    
    @IBOutlet weak var leadingSubviewConstraint: NSLayoutConstraint!
    @IBOutlet weak var trailingSubviewConstraint: NSLayoutConstraint!
    
    @IBOutlet private weak var imageView: UIImageView!
    @IBOutlet private weak var closeButton: UIButton!
    @IBOutlet private weak var osmAndCloudButton: UIButton! {
        didSet {
            osmAndCloudButton.setTitle(localizedString("get_osmand_cloud"), for: .normal)
        }
    }
    
    var didCloseButtonAction: (() -> Void)?
    var didOsmAndCloudButtonAction: (() -> Void)?
    var defaultFrameHeight = 100
    var leadingTrailingOffset = 137

    func configure(bannerType: BannerType) {
        switch bannerType {
        case .favorite:
            titleLabel.text = localizedString("free_favorites_backup")
            imageView.image = .icCustomFolderCloudColored
        case .settings:
            titleLabel.text = localizedString("banner_payment_free_backup_settings_title")
            imageView.image = .icCustomSettingsCloudColored
        case .mapSettingsTopography:
            titleLabel.text = localizedString("srtm_plugin_name")
            descriptionLabel.text = localizedString("purchases_feature_desc_terrain")
            imageView.image = .icCustomTerrain
            imageView.tintColor = UIColor.iconColorActive
            closeButton.isHidden = true
            osmAndCloudButton.setTitle(localizedString("shared_string_get"), for: .normal)
        case .tracks:
            titleLabel.text = localizedString("tracks_backup_promo_title")
            descriptionLabel.text = localizedString("tracks_backup_promo_description")
            imageView.image = .icCustomCloudUploadColored
            closeButton.accessibilityLabel = localizedString("shared_string_close")
            osmAndCloudButton.setTitle(localizedString("tracks_backup_promo_button"), for: .normal)
            osmAndCloudButton.constraints.filter { $0.firstAttribute == .height }.forEach { $0.isActive = false }
            NSLayoutConstraint.activate([
                osmAndCloudButton.topAnchor.constraint(greaterThanOrEqualTo: descriptionLabel.bottomAnchor, constant: 12),
                osmAndCloudButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 48)
            ])
            let discount = OADiscountHelper.instance().currentProSaleDiscount ?? ""
            if !discount.isEmpty {
                let badge = UILabel()
                badge.text = "  \(discount)  "
                badge.accessibilityLabel = discount
                badge.font = .preferredFont(forTextStyle: .subheadline)
                badge.adjustsFontForContentSizeCategory = true
                badge.textColor = .buttonTextColorPrimary
                badge.backgroundColor = .saleBadge
                badge.layer.cornerRadius = 12
                badge.clipsToBounds = true
                badge.translatesAutoresizingMaskIntoConstraints = false
                osmAndCloudButton.addSubview(badge)
                NSLayoutConstraint.activate([
                    badge.trailingAnchor.constraint(equalTo: osmAndCloudButton.trailingAnchor),
                    badge.centerYAnchor.constraint(equalTo: osmAndCloudButton.centerYAnchor),
                    badge.heightAnchor.constraint(greaterThanOrEqualToConstant: 24)
                ])
                var configuration = UIButton.Configuration.plain()
                configuration.title = localizedString("tracks_backup_promo_button")
                configuration.baseForegroundColor = .textColorActive
                configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 0, bottom: 8, trailing: badge.intrinsicContentSize.width + 8)
                osmAndCloudButton.configuration = configuration
                osmAndCloudButton.titleLabel?.numberOfLines = 0
            }
        }
    }
    
    // MARK: - @IBActions
    @IBAction private func onOsmAndCloudButtonAction(_ sender: UIButton) {
        didOsmAndCloudButtonAction?()
    }
    
    @IBAction private func onCloseButtonAction(_ sender: UIButton) {
        didCloseButtonAction?()
    }
}
