//
//  OASubscriptionBannerCardView.mm
//  OsmAnd
//
//  Created by Skalii on 13.06.2022.
//  Copyright (c) 2022 OsmAnd. All rights reserved.
//

#import "OASubscriptionBannerCardView.h"
#import "OASizes.h"
#import "OAColors.h"
#import "Localization.h"
#import "GeneratedAssetSymbols.h"
#import "OsmAnd_Maps-Swift.h"
#import "OADiscountHelper.h"

#define kButtonIconSideSize 30.
#define kIconSideSize 48.
#define kSeparatorHeight .5
#define kButtonPrimaryHeight 44.
#define kButtonSecondaryHeight 36.

@implementation OASubscriptionBannerCardView
{
    SaleBadgeLabel *_saleBadge;
    NSString *_saleDiscount;
}

- (instancetype)initWithType:(EOASubscriptionBannerType)type
{
    self = [super init];
    if (self)
    {
        _type = type;
        [self commonInit];
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder
{
    self = [super initWithCoder:coder];
    if (self)
    {
        [self commonInit];
    }
    return self;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self)
    {
        [self commonInit];
    }
    return self;
}

- (void)commonInit
{
    [NSBundle.mainBundle loadNibNamed:@"OASubscriptionBannerCardView" owner:self options:nil];
    [self addSubview:self.contentView];
    self.contentView.frame = self.bounds;

    self.backgroundColor = UIColorFromRGB(color_banner_background);

    self.separatorView.backgroundColor = [UIColor colorWithWhite:1. alpha:0.1];
    self.iconView.tintColor = UIColorFromRGB(color_primary_table_background);

    _saleBadge = [SaleBadgeLabel new];
    _saleBadge.hidden = YES;
    [self.buttonView addSubview:_saleBadge];
}

- (void)updateView
{
    _saleDiscount = _type == EOASubscriptionBannerFree ? OADiscountHelper.instance.currentUnlimitedMapDownloadsDiscount : @"";
    BOOL hasSale = _saleDiscount.length > 0;
    _saleBadge.text = _saleDiscount;
    _saleBadge.hidden = !hasSale;
    self.titleLabel.attributedText = [self getAttributedTitleText:_type];
    [self.buttonView setAttributedTitle:[self getAttributedButtonText:_type] forState:UIControlStateNormal];

    switch(_type)
    {
        case EOASubscriptionBannerFree:
        {
            self.separatorView.hidden = hasSale;
            self.descriptionLabel.hidden = NO;
            self.descriptionLabel.attributedText = [self getAttributedDescriptionText];

            self.iconView.image = [UIImage templateImageNamed:ACImageNameIcCustomFiveDownloadsBig];
            self.iconView.tintColor = UIColor.whiteColor;

            UIColor *buttonTitleColor = hasSale ? UIColorFromRGB(color_primary_purple) : UIColorFromRGB(color_banner_button);
            self.buttonView.backgroundColor = hasSale ? UIColorFromRGB(color_banner_button) : UIColor.clearColor;
            self.buttonView.layer.cornerRadius = hasSale ? 9. : 0.;
            self.buttonView.tintColor = buttonTitleColor;
            [self.buttonView setTitleColor:buttonTitleColor forState:UIControlStateNormal];
            [self.buttonView setImage:nil forState:UIControlStateNormal];
            break;
        }
        case EOASubscriptionBannerUpdates:
        {
            self.separatorView.hidden = YES;
            self.descriptionLabel.hidden = YES;

            self.iconView.image = [UIImage imageNamed:ACImageNameIcCustomOsmandProLogoMonotoneBig];
            self.iconView.tintColor = UIColorFromRGB(color_banner_button);

            self.buttonView.backgroundColor = UIColorFromRGB(color_banner_button);
            self.buttonView.tintColor = UIColorFromRGB(color_primary_purple);
            [self.buttonView setTitleColor:UIColorFromRGB(color_primary_purple) forState:UIControlStateNormal];
            [self.buttonView setImage:[UIImage templateImageNamed:ACImageNameIcCustomArrowForward].imageFlippedForRightToLeftLayoutDirection
                             forState:UIControlStateNormal];
            break;
        }
    }
    
    [self updateFrame];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    [self updateFrame];
    self.contentView.frame = self.bounds;
}

- (void)updateFrame
{
    CGFloat viewWidth = self.bounds.size.width > 0. ? self.bounds.size.width : DeviceScreenWidth;
    CGFloat leftInset = self.safeAreaInsets.left;
    CGFloat availableWidth = viewWidth - leftInset - self.safeAreaInsets.right;
    BOOL isFree = _type == EOASubscriptionBannerFree;
    BOOL hasSale = isFree && _saleDiscount.length > 0;
    CGSize saleBadgeSize = hasSale ? _saleBadge.intrinsicContentSize : CGSizeZero;
    CGFloat saleBadgeWidth = saleBadgeSize.width;
    CGFloat saleInsets = hasSale ? 12. * 2 + saleBadgeWidth + 8. : 0.;

    CGSize titleSize = [OAUtilities calculateTextBounds:self.titleLabel.attributedText
                                                  width:availableWidth - kPaddingOnSideOfContent - 16. - kIconSideSize];
    self.titleLabel.frame = CGRectMake(leftInset + 20., 16., titleSize.width, titleSize.height);

    CGSize buttonSize = [OAUtilities calculateTextBounds:[self.buttonView attributedTitleForState:UIControlStateNormal]
                                                   width:availableWidth - (kPaddingOnSideOfContent + 12.) * 2 - kButtonIconSideSize - 16. - saleInsets];

    if (isFree && buttonSize.height < kButtonPrimaryHeight)
        buttonSize.height = kButtonPrimaryHeight;
    else if (isFree && buttonSize.height > kButtonPrimaryHeight)
        buttonSize.height += (11. * 2);
    else if (!isFree && buttonSize.height < kButtonSecondaryHeight)
        buttonSize.height = kButtonSecondaryHeight;
    else if (!isFree && buttonSize.height > kButtonSecondaryHeight)
        buttonSize.height += (9. * 2);

    CGFloat height = 0;

    if (isFree)
    {
        self.iconView.frame = CGRectMake(leftInset + availableWidth - 10. - kIconSideSize, 16., kIconSideSize, kIconSideSize);
        CGFloat imageBlockHeight = self.iconView.frame.origin.y + kIconSideSize + 12.;
        CGFloat textBlockHeight = self.titleLabel.frame.origin.y + titleSize.height + 3.;
        CGSize descriptionSize = [OAUtilities calculateTextBounds:self.descriptionLabel.attributedText
                                                            width:availableWidth - kPaddingOnSideOfContent - 16. - kIconSideSize];
        self.descriptionLabel.frame = CGRectMake(leftInset + kPaddingOnSideOfContent, textBlockHeight, descriptionSize.width, descriptionSize.height);
        textBlockHeight += descriptionSize.height;
        textBlockHeight += 12.;

        height = textBlockHeight > imageBlockHeight ? textBlockHeight : imageBlockHeight;

        self.separatorView.frame = CGRectMake(leftInset + kPaddingOnSideOfContent,
                                              height,
                                              availableWidth - kPaddingOnSideOfContent,
                                              kSeparatorHeight);
        if (!hasSale)
            height += kSeparatorHeight;

        self.buttonView.frame = CGRectMake(leftInset + kPaddingOnSideOfContent,
                                           height,
                                           availableWidth - (kPaddingOnSideOfContent) * 2,
                                           buttonSize.height);
        height += buttonSize.height;

        height += hasSale ? 16. : 3.;
        if (hasSale)
        {
            CGFloat badgeX = self.buttonView.bounds.size.width - 12. - saleBadgeWidth;
            if (self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
                badgeX = 12.;
            _saleBadge.frame = CGRectMake(badgeX, (buttonSize.height - saleBadgeSize.height) / 2, saleBadgeWidth, saleBadgeSize.height);
        }
    }
    else if (_type == EOASubscriptionBannerUpdates)
    {
        self.iconView.frame = CGRectMake(leftInset + availableWidth - 10. - kIconSideSize, 10., kIconSideSize, kIconSideSize);
        CGFloat imageBlockHeight = self.iconView.frame.origin.y + kIconSideSize + 10.;
        CGFloat textBlockHeight = self.titleLabel.frame.origin.y + titleSize.height + 10.;

        height = textBlockHeight > imageBlockHeight ? textBlockHeight : imageBlockHeight;

        self.buttonView.frame = CGRectMake(leftInset + kPaddingOnSideOfContent,
                                           height,
                                           availableWidth - (kPaddingOnSideOfContent) * 2,
                                           buttonSize.height);
        height += buttonSize.height;
        height += 16.;
    }

    CGRect bannerFrame = self.frame;
    bannerFrame.size.height = height;
    self.frame = bannerFrame;

    CGFloat contentHorizontalInset = isFree && !hasSale ? 0. : 12.;
    CGFloat iconWidth = isFree ? 0. : kButtonIconSideSize;
    CGFloat trailingInset = hasSale ? 12. + saleBadgeWidth + 8. : contentHorizontalInset;
    
    CGFloat buttonTitleWidth = [OAUtilities calculateTextBounds:self.buttonView.titleLabel.attributedText
                                                          width:availableWidth - (kPaddingOnSideOfContent + contentHorizontalInset) * 2 - iconWidth - saleInsets].width;
    CGFloat imagePadding = availableWidth - ((kPaddingOnSideOfContent + contentHorizontalInset) * 2 + buttonTitleWidth + iconWidth);
    
    UIButtonConfiguration *configuration = UIButtonConfiguration.plainButtonConfiguration;
    configuration.titleAlignment = UIButtonConfigurationTitleAlignmentLeading;
    configuration.imagePlacement = NSDirectionalRectEdgeTrailing;
    configuration.contentInsets = NSDirectionalEdgeInsetsMake(0., contentHorizontalInset, 0., trailingInset);
    configuration.imagePadding = imagePadding;
    
    self.buttonView.configuration = configuration;
    [self.buttonView setNeedsUpdateConfiguration];
}

- (NSAttributedString *)getAttributedTitleText:(EOASubscriptionBannerType)type
{
    BOOL isUpdates = type == EOASubscriptionBannerUpdates;
    NSString *text = OALocalizedString(isUpdates ? @"subscription_banner_osmand_pro_title" : @"free_version_title");
    NSMutableParagraphStyle *paragraphStyle = [[NSMutableParagraphStyle alloc] init];
    paragraphStyle.minimumLineHeight = isUpdates ? 23.8 : 20.4;
    return [[NSAttributedString alloc] initWithString:text
                                           attributes:@{
        NSParagraphStyleAttributeName: paragraphStyle,
        NSFontAttributeName: [UIFont scaledSystemFontOfSize:17. weight:isUpdates ? UIFontWeightRegular : UIFontWeightSemibold],
        NSForegroundColorAttributeName: UIColor.whiteColor }];
}

- (NSAttributedString *)getAttributedDescriptionText
{
    OAWorldRegion *freeRegion = FreeVersionMapDownloads.shared.freeRegion;
    NSString *text = OALocalizedString(freeRegion ? @"free_region_banner_descr" : @"free_region_not_chosen_descr");
    if (freeRegion)
        text = [NSString stringWithFormat:text, freeRegion.name];

    NSMutableParagraphStyle *paragraphStyle = [[NSMutableParagraphStyle alloc] init];
    paragraphStyle.minimumLineHeight = 18.;
    return [[NSAttributedString alloc] initWithString:text
                                           attributes:@{
        NSParagraphStyleAttributeName: paragraphStyle,
        NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline],
        NSForegroundColorAttributeName: [UIColor colorWithWhite:1. alpha:.5] }];
}

- (NSAttributedString *)getAttributedButtonText:(EOASubscriptionBannerType)type
{
    NSString *text = OALocalizedString(type == EOASubscriptionBannerUpdates ? @"shared_string_get" : @"get_unlimited_downloads");
    BOOL isFree = type == EOASubscriptionBannerFree;
    NSMutableParagraphStyle *paragraphStyle = [[NSMutableParagraphStyle alloc] init];
    paragraphStyle.minimumLineHeight = isFree ? 22. : 18.;
    return [[NSAttributedString alloc] initWithString:text
                                           attributes:@{
        NSParagraphStyleAttributeName: paragraphStyle,
        NSFontAttributeName: [UIFont scaledSystemFontOfSize:isFree ? 17. : 15. weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: isFree && _saleDiscount.length == 0 ? UIColorFromRGB(color_banner_button) : UIColorFromRGB(color_primary_purple) }];
}

- (IBAction)onButtonPressed
{
    if (self.delegate)
        [self.delegate onButtonPressed];
}

@end
