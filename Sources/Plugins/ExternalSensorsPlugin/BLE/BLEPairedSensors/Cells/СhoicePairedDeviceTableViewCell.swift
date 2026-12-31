//
//  СhoicePairedDeviceTableViewCell.swift
//  OsmAnd Maps
//
//  Created by Oleksandr Panchenko on 09.11.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//


final class СhoicePairedDeviceTableViewCell: SearchDeviceTableViewCell {
    @IBOutlet private weak var checkmarkImageView: UIImageView!
    @IBOutlet private weak var bottomSeparatorView: UIView!

    override func awakeFromNib() {
        super.awakeFromNib()
        bottomSeparatorView.backgroundColor = .separator
    }
    
    override func configure(item: Device) {
        super.configure(item: item)
        checkmarkImageView.image =  item.isSelected ? .icCheckmarkDefault : nil
    }
}
