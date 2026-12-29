//
//  OAColorsCollectionViewCell.m
//  OsmAnd
//
//  Created by igor on 06.03.2020.
//  Copyright © 2020 OsmAnd. All rights reserved.
//

#import "OAColorsCollectionViewCell.h"

@implementation OAColorsCollectionViewCell

@synthesize accessibilityCustomContent = _accessibilityCustomContent;

- (void)awakeFromNib
{
    [super awakeFromNib];

    self.selectionView.layer.cornerRadius = self.selectionView.frame.size.height/2;
    self.backgroundImageView.layer.cornerRadius = self.backgroundImageView.frame.size.height/2;
    self.colorView.layer.cornerRadius = self.colorView.frame.size.height/2;
}

- (void)prepareForReuse
{
    [super prepareForReuse];

    self.isAccessibilityElement = NO;
    self.accessibilityLabel = nil;
    self.accessibilityTraits = UIAccessibilityTraitNone;
    self.accessibilityCustomActions = nil;
    self.accessibilityCustomContent = nil;
}

- (NSArray<AXCustomContent *> *)accessibilityCustomContent
{
    return _accessibilityCustomContent ?: @[];
}

@end
