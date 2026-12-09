//
//  FreeBackupBannerCell.swift
//  OsmAnd Maps
//
//  Created by Oleksandr Panchenko on 20.07.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

import UIKit

final class FreeBackupBannerCell: UITableViewCell {
    private(set) lazy var tracksBanner: FreeBackupBanner? = {
        guard let banner = Bundle.main.loadNibNamed(FreeBackupBanner.reuseIdentifier, owner: nil)?.first as? FreeBackupBanner else { return nil }
        selectionStyle = .none
        banner.configure(bannerType: .tracks)
        banner.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            banner.topAnchor.constraint(equalTo: contentView.topAnchor),
            banner.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])
        return banner
    }()
}
