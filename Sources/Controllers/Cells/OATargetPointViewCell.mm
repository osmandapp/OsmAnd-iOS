//
//  OATargetPointViewCell.m
//  OsmAnd
//
//  Created by Alexey Kulish on 12/12/2016.
//  Copyright © 2016 OsmAnd. All rights reserved.
//

#import "OATargetPointViewCell.h"
#import "OATargetPoint.h"
#import "OADestination.h"
#import "OADestinationCell.h"
#import "OAUtilities.h"
#import "OsmAndApp.h"
#import "Localization.h"
#import "OAFavoriteItem.h"
#import "OATransportStop.h"
#import "OAPlugin.h"
#import "OAParkingPositionPlugin.h"
#import "OAPOI.h"
#import "OAAddress.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"
#import "OAPluginsHelper.h"

@implementation OATargetPointViewCell

- (void)awakeFromNib
{
    [super awakeFromNib];
    // Initialization code
    self.descriptionView.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated
{
    [super setSelected:selected animated:animated];

    // Configure the view for the selected state
}

- (void)setTargetPoint:(OATargetPoint *)targetPoint
{
    _targetPoint = targetPoint;
    [self applyTargetPoint];
}

- (void)applyTargetPoint
{
    if (_targetPoint.type == OATargetParking)
    {
        _iconView.image = [UIImage imageNamed:ACImageNameMapParkingPin];
        [self setTitleText:OALocalizedString(@"map_widget_parking")];
        [self updateDescriptionView];
        OAParkingPositionPlugin *plugin = (OAParkingPositionPlugin *)[OAPluginsHelper getPlugin:OAParkingPositionPlugin.class];
        if (plugin && plugin.getParkingType)
            [OADestinationCell setParkingTimerStr:[NSDate dateWithTimeIntervalSince1970:plugin.getParkingTime / 1000] creationDate:[NSDate dateWithTimeIntervalSince1970:plugin.getStartParkingTime / 1000] label:self.descriptionView shortText:NO];
        [self updateDescriptionSpacing];
    }
    else
    {
        UIImage *image;
        if ([_targetPoint.targetObj isKindOfClass:OAFavoriteItem.class])
            image = [((OAFavoriteItem *)_targetPoint.targetObj) getCompositeIcon];
        else if ([_targetPoint.targetObj isKindOfClass:OATransportStop.class])
            image = ((OATransportStop *)_targetPoint.targetObj).poi.icon;
        else
            image = _targetPoint.icon;
        
        _iconView.image = image;
        
        if ([_targetPoint.targetObj isKindOfClass:OAMapObject.class] || [_targetPoint.targetObj isKindOfClass:OAAddress.class])
            _iconView.tintColor = [UIColor colorNamed:ACColorNameIconColorSelected];
        
        // The cell sizes to its content, so the full title wraps instead of being dropped.
        NSString *title = _targetPoint.titleSecond
            ? [NSString stringWithFormat:@"%@ - %@", _targetPoint.title, _targetPoint.titleSecond]
            : _targetPoint.title;

        [self setTitleText:title];
        [self updateDescriptionView];
        [self updateDescriptionSpacing];
    }
}

- (void)setTitleText:(NSString *)title
{
    // Long words break with a hyphen at large text sizes, as in system lists.
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    style.hyphenationFactor = 1.0;
    style.lineBreakMode = NSLineBreakByWordWrapping;
    _titleView.attributedText = [[NSAttributedString alloc] initWithString:title ?: @""
                                                                 attributes:@{ NSParagraphStyleAttributeName : style,
                                                                               NSFontAttributeName : [UIFont preferredFontForTextStyle:UIFontTextStyleBody],
                                                                               NSForegroundColorAttributeName : [UIColor colorNamed:ACColorNameTextColorPrimary] }];
}

- (void)updateDescriptionView
{
    OATargetPoint *targetPoint = self.targetPoint;
    if (!targetPoint)
    {
        self.descriptionView.text = @"";
        return;
    }

    self.descriptionView.textColor = [UIColor colorNamed:ACColorNameTextColorSecondary];

    if (targetPoint.ctrlAttrTypeStr)
    {
        self.descriptionView.attributedText = targetPoint.ctrlAttrTypeStr;
        return;
    }

    if (targetPoint.ctrlTypeStr)
    {
        NSString *baseType = targetPoint.ctrlTypeStr;
        // Fill the row at once, so its height is not measured on stale text.
        self.descriptionView.text = [self buildTypeDescriptionWithTarget:targetPoint baseType:baseType];
        __weak __typeof(self) weakSelf = self;

        [targetPoint resolveAddressWithCompletion:^{
            __strong __typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.targetPoint != targetPoint)
                return;

            NSString *description = [strongSelf buildTypeDescriptionWithTarget:targetPoint baseType:baseType];
            if ([description isEqualToString:strongSelf.descriptionView.text ?: @""])
                return;

            strongSelf.descriptionView.text = description;
            [strongSelf updateDescriptionSpacing];
            [strongSelf updateRowHeight];
        }];
        return;
    }

    if (targetPoint.type == OATargetGPX && [targetPoint.targetObj isKindOfClass:OASGpxDataItem.class])
    {
        self.descriptionView.attributedText = [TracksSortModeHelper getTrackDescriptionWithTrack:(OASGpxDataItem *)targetPoint.targetObj sortMode:TracksSortModeNameAZ includeFolderInfo:YES];
        return;
    }

    self.descriptionView.text = targetPoint.titleAddress ?: @"";
}

- (void)updateDescriptionSpacing
{
    // Without a subtitle the title sits in the middle of the row.
    _descriptionTopConstraint.constant = _descriptionView.text.length > 0 ? 3.0 : 0.0;
}

- (void)updateRowHeight
{
    // The address arrives after the row was laid out: let a self-sizing table measure it again.
    UIView *view = self.superview;
    while (view && ![view isKindOfClass:UITableView.class])
        view = view.superview;
    UITableView *tableView = (UITableView *)view;
    if (!tableView || tableView.rowHeight != UITableViewAutomaticDimension)
        return;

    [UIView performWithoutAnimation:^{
        [tableView performBatchUpdates:nil completion:nil];
    }];
}

- (NSString *)buildTypeDescriptionWithTarget:(OATargetPoint *)targetPoint
                                    baseType:(NSString *)baseType
{
    // An object without a name already shows its type as the title.
    NSString *typeStr = [targetPoint.title caseInsensitiveCompare:baseType] == NSOrderedSame ? @"" : baseType;

    if (targetPoint.titleAddress.length > 0 && ![targetPoint.title hasPrefix:targetPoint.titleAddress])
    {
        if (typeStr.length > 0)
            typeStr = [NSString stringWithFormat:@"%@ • %@", typeStr, targetPoint.titleAddress];
        else
            typeStr = targetPoint.titleAddress;
    }

    return typeStr;
}

@end
