//
//  OAChoosePlanViewController.mm
//  OsmAnd
//
//  Created by Alexey on 17/12/2018.
//  Copyright © 2018 OsmAnd. All rights reserved.
//

#import "OAChoosePlanViewController.h"
#import "OAChoosePlanHelper.h"
#import "Localization.h"
#import "OAIAPHelper.h"
#import "OAProducts.h"
#import "OAFeatureCardView.h"
#import "OASubscriptionCardView.h"
#import "OsmAnd_Maps-Swift.h"
#import "OAAnalyticsHelper.h"
#import "OADonationSettingsViewController.h"
#import "OARootViewController.h"
#import "OAFeatureCardRow.h"
#import "OALinks.h"
#import <SafariServices/SafariServices.h>
#import "GeneratedAssetSymbols.h"

#define kMargin 16.
#define kNavigationBarHeight 56.

static const CGFloat kDefaultBarButtonWidth = 44.0;
static const CGFloat kDefaultBarButtonHeight = 30.0;

@interface OAChoosePlanViewController () <UIScrollViewDelegate, OAFeatureCardViewDelegate, OAFeatureCardRowDelegate, OAChoosePlanDelegate, SFSafariViewControllerDelegate>

@property (weak, nonatomic) IBOutlet UIView *viewNavigationBar;
@property (weak, nonatomic) IBOutlet UILabel *labelNavigationTitle;
@property (weak, nonatomic) IBOutlet UIButton *buttonNavigationBack;
@property (weak, nonatomic) IBOutlet UIButton *buttonNavigationRestore;
@property (weak, nonatomic) IBOutlet UIView *viewNavigationSeparator;

@property (weak, nonatomic) IBOutlet UIScrollView *scrollView;
@property (weak, nonatomic) IBOutlet UIView *scrollViewContainerView;

@property (weak, nonatomic) IBOutlet UIButton *buttonLater;
@property (weak, nonatomic) IBOutlet UIButton *buttonRestore;

@end

@implementation OAChoosePlanViewController
{
    OAIAPHelper *_iapHelper;

    OAProduct *_product;
    OAChoosePlanViewControllerType _type;

    BOOL _isHeaderBlurred;
    BOOL _buttonPressCanceled;

    UILabel *_subscriptionManagement;
    OAFeatureCardRow *_buttonTermsOfUse;
    OAFeatureCardRow *_buttonPrivacyPolicy;
    UIView *_viewIncludesSeparator;
    UILabel *_labelIncludes;
    UILabel *_labelNotIncluded;
    UIView *_lastIncludedView;
    UIView *_backgroundAboveScrollViewContainer;
    UIView *_rightContentBackgroundView;
    NSArray<OAFeatureCardRow *> *_includedRows;
    NSArray<OAFeatureCardRow *> *_notIncludedRows;
    UIBarButtonItem *_rightNavbarSafeAreaSpacer;
}

- (instancetype) initWithFeature:(OAFeature *)feature;
{
    self = [super init];
    if (self)
    {
        _selectedFeature = feature;
        _type = EOAChoosePlan;
        [self commonInit];
    }
    return self;
}

- (instancetype) initWithProduct:(OAProduct *)product type:(OAChoosePlanViewControllerType)type
{
    self = [super init];
    if (self)
    {
        _product = product;
        _selectedFeature = _product.feature;
        _type = type;
        [self commonInit];
    }
    return self;
}

- (instancetype) initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil
{
    return [super initWithNibName:!nibNameOrNil ? @"OAChoosePlanViewController" : nibNameOrNil bundle:nil];
}

- (void) commonInit
{
    _iapHelper = [OAIAPHelper sharedInstance];
    if (!_product)
        _product = [_selectedFeature isAvailableInMapsPlus] ? _iapHelper.mapsAnnually : _iapHelper.proMonthly;
}

- (void) applyLocalization
{
    if (_type == EOAChoosePlan)
        [self.buttonLater setTitle:OALocalizedString(@"first_time_continue") forState:UIControlStateNormal];
    [self.buttonRestore setTitle:OALocalizedString(@"restore_purchase") forState:UIControlStateNormal];
}

- (void) viewDidLoad
{
    [super viewDidLoad];

    self.scrollView.delegate = self;
    self.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _rightContentBackgroundView = [[UIView alloc] init];
    _rightContentBackgroundView.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
    _rightContentBackgroundView.userInteractionEnabled = NO;
    [self.view insertSubview:_rightContentBackgroundView belowSubview:self.scrollView];

    NSString *title = _type == EOAChoosePlan ? [_selectedFeature getListTitle] : _product.localizedTitle;
    if (@available(iOS 26.0, *))
    {
        [self.viewNavigationBar setHidden:YES];
        if ([self.navigationController isNavigationBarHidden])
            [self.navigationController setNavigationBarHidden:NO animated:YES];
        
        UILabel *titleLabel = [[UILabel alloc] init];
        titleLabel.text = title;
        titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
        titleLabel.textColor = UIColor.labelColor;
        titleLabel.adjustsFontForContentSizeCategory = YES;
        [titleLabel sizeToFit];
        self.navigationItem.titleView = titleLabel;
        [self.navigationItem.titleView setHidden:YES];
        
        [self setupNavbarButtonsForIOS26];
    }
    else
    {
        self.labelNavigationTitle.text = title;
    }
    self.labelNavigationTitle.hidden = YES;
    self.viewNavigationSeparator.hidden = YES;

    [self setupButton:self.buttonRestore];

    if (_type == EOAChoosePlan)
        [self setupButton:self.buttonLater];
    else
        [self.buttonLater removeFromSuperview];

    if (_type == EOAChoosePlan)
    {
        OAFeatureCardView *featureCardView = [[OAFeatureCardView alloc] initWithFeature:_selectedFeature];
        featureCardView.delegate = self;
        [self.scrollViewContainerView addSubview:featureCardView];
    }
    else if (_type == EOAChooseSubscription)
    {
        OASubscriptionCardView *subscriptionCardView = [[OASubscriptionCardView alloc] initWithSubscription:_product];
        subscriptionCardView.delegate = self;
        [self.scrollViewContainerView addSubview:subscriptionCardView];

        _subscriptionManagement = [[UILabel alloc] init];
        _subscriptionManagement.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        _subscriptionManagement.adjustsFontForContentSizeCategory = YES;
        _subscriptionManagement.textColor = [UIColor colorNamed:ACColorNameTextColorPrimary];
        _subscriptionManagement.numberOfLines = 0;

        NSMutableAttributedString *attributedSubscriptionManagement =
                [[NSMutableAttributedString alloc] initWithString:OALocalizedString(@"osm_live_payment_subscription_management_aid")];
        NSMutableParagraphStyle *subscriptionManagementParagraphStyle = [[NSMutableParagraphStyle alloc] init];
        subscriptionManagementParagraphStyle.minimumLineHeight = 21.;
        [attributedSubscriptionManagement addAttribute:NSParagraphStyleAttributeName
                                                 value:subscriptionManagementParagraphStyle
                                                 range:NSMakeRange(0, attributedSubscriptionManagement.length)];
        [attributedSubscriptionManagement addAttribute:NSFontAttributeName
                                                 value:[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]
                                                 range:NSMakeRange(0, attributedSubscriptionManagement.length)];
        _subscriptionManagement.attributedText = attributedSubscriptionManagement;

        [self.scrollView insertSubview:_subscriptionManagement aboveSubview:self.buttonRestore];

        _buttonTermsOfUse = [self addSimpleRow:OALocalizedString(@"terms_of_use")
                                   showDivider:YES
                                          icon:ACImageNameIcCustomOnline
                                  aboveSubview:self.buttonRestore];
        _buttonPrivacyPolicy = [self addSimpleRow:OALocalizedString(@"privacy_policy")
                                      showDivider:NO
                                             icon:ACImageNameIcCustomOnline
                                     aboveSubview:self.buttonRestore];

        _viewIncludesSeparator = [[SeparatorView alloc] init];
        [self.scrollView insertSubview:_viewIncludesSeparator belowSubview:self.buttonRestore];

        _labelIncludes = [[UILabel alloc] init];
        _labelIncludes.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        _labelIncludes.adjustsFontForContentSizeCategory = YES;
        _labelIncludes.textColor = [UIColor colorNamed:ACColorNameTextColorPrimary];
        _labelIncludes.numberOfLines = 0;
        _labelIncludes.text = [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_colon"),
                OALocalizedString(@"shared_string_includes"), @""];
        [self.scrollView insertSubview:_labelIncludes belowSubview:_viewIncludesSeparator];

        NSMutableArray<OAFeatureCardRow *> *includedRows = [NSMutableArray array];
        UIView *prevView = _labelIncludes;
        BOOL isMaps = [OAIAPHelper isFullVersion:_product] || ([_product isKindOfClass:OASubscription.class] && [OAIAPHelper isMapsSubscription:(OASubscription *) _product]);
        for (OAFeature *feature in isMaps ? OAFeature.MAPS_PLUS_FEATURES : OAFeature.OSMAND_PRO_FEATURES)
        {
            if (feature != OAFeature.COMBINED_WIKI)
            {
                OAFeatureCardRow *row = [[OAFeatureCardRow alloc] initWithType:EOAFeatureCardRowInclude];
                [row updateIncludeInfo:feature];
                [self.scrollView addSubview:row];
                prevView = row;
                [includedRows addObject:row];
            }
        }
        _includedRows = includedRows;

        if (isMaps)
        {
            _labelNotIncluded = [[UILabel alloc] init];
            _labelNotIncluded.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
            _labelNotIncluded.adjustsFontForContentSizeCategory = YES;
            _labelNotIncluded.textColor = [UIColor colorNamed:ACColorNameTextColorPrimary];
            _labelNotIncluded.numberOfLines = 0;
            _labelNotIncluded.text = [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_colon"),
                                                                OALocalizedString(@"shared_string_not_included"), @""];
            [self.scrollView insertSubview:_labelNotIncluded belowSubview:prevView];

            NSMutableArray<OAFeatureCardRow *> *notIncludedRows = [NSMutableArray array];
            prevView = _labelNotIncluded;
            for (OAFeature *feature in OAFeature.OSMAND_PRO_FEATURES)
            {
                if (feature != OAFeature.COMBINED_WIKI && ![feature isAvailableInMapsPlus])
                {
                    OAFeatureCardRow *row = [[OAFeatureCardRow alloc] initWithType:EOAFeatureCardRowInclude];
                    [row updateIncludeInfo:feature];
                    [self.scrollView addSubview:row];
                    prevView = row;
                    [notIncludedRows addObject:row];
                }
            }
            _notIncludedRows = notIncludedRows;
        }
        _lastIncludedView = prevView;
    }

    _backgroundAboveScrollViewContainer = [[UIView alloc] initWithFrame:CGRectMake(0., -self.scrollView.contentInset.top, DeviceScreenWidth, self.scrollView.contentInset.top)];
    _backgroundAboveScrollViewContainer.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
    [self.scrollView insertSubview:_backgroundAboveScrollViewContainer aboveSubview:self.scrollViewContainerView];

    NSInteger index1 = [self.scrollView.subviews indexOfObject:_buttonTermsOfUse];
    _buttonTermsOfUse.tag = index1;
    _buttonTermsOfUse.labelTitle.font = [UIFont scaledSystemFontOfSize:15. weight:UIFontWeightSemibold];
    NSInteger index2 = [self.scrollView.subviews indexOfObject:_buttonPrivacyPolicy];
    _buttonPrivacyPolicy.tag = index2;
    _buttonPrivacyPolicy.labelTitle.font = [UIFont scaledSystemFontOfSize:15. weight:UIFontWeightSemibold];

    [self.buttonNavigationBack setTintColor:[UIColor colorNamed:ACColorNameIconColorActive]];
    [self.buttonNavigationBack setImage:[UIImage imageNamed:self.showsCloseButton ? ACImageNameIcNavbarClose : ACImageNameIcNavbarChevron] forState:UIControlStateNormal];
    self.buttonNavigationBack.accessibilityLabel = OALocalizedString(self.showsCloseButton ? @"shared_string_close" : @"shared_string_back");
    [self.buttonNavigationRestore setTintColor:[UIColor colorNamed:ACColorNameIconColorActive]];
    UIImage *image = [UIImage templateImageNamed:_type == EOAChoosePlan ? ACImageNameIcCustomReset : ACImageNameIcNavbarHelp];
    [self.buttonNavigationRestore setImage:image
                                  forState:UIControlStateNormal];
}

- (void) viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(productPurchased:) name:OAIAPProductPurchasedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(productPurchaseFailed:) name:OAIAPProductPurchaseFailedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(productsRequested:) name:OAIAPProductsRequestSucceedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(productRestored:) name:OAIAPProductsRestoredNotification object:nil];

    [[OARootViewController instance] requestProductsWithProgress:YES reload:NO];
    [self updateAppearance];
}

- (void) viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];

    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIStatusBarStyle) preferredStatusBarStyle
{
    return _type == EOAChoosePlan ? UIStatusBarStyleDefault : [ThemeManager shared].isLightTheme ? UIStatusBarStyleDarkContent : UIStatusBarStyleLightContent;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];
    
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection] && _isHeaderBlurred)
        [self.viewNavigationBar addBlurEffect:[ThemeManager shared].isLightTheme cornerRadius:0. padding:0.];
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext>  _Nonnull context) {
        CGRect backgroundFrame = _backgroundAboveScrollViewContainer.frame;
        backgroundFrame.size.width = DeviceScreenWidth;
        _backgroundAboveScrollViewContainer.frame = backgroundFrame;
    } completion:nil];
}

- (void) viewWillLayoutSubviews
{
    if ([self.scrollView isDirectionRTL])
    {
        self.scrollView.transform = CGAffineTransformMakeScale(-1.0, 1.0);
        self.viewNavigationBar.transform = CGAffineTransformMakeScale(-1.0, 1.0);
        self.labelNavigationTitle.transform = CGAffineTransformMakeScale(-1.0, 1.0);
        self.buttonNavigationRestore.transform = CGAffineTransformMakeScale(-1.0, 1.0);
    }
    
    CGFloat navigationBarHeight;
    CGFloat extraNavigationBarHeight = 0.;
    if (_type == EOAChooseSubscription)
        extraNavigationBarHeight = [OAUtilities getTopMargin];

    navigationBarHeight = kNavigationBarHeight + extraNavigationBarHeight;
    if (@available(iOS 26.0, *))
    {
        UINavigationBar *navigationBar = self.navigationController.navigationBar;
        if (navigationBar && !navigationBar.hidden && navigationBar.window)
        {
            CGRect navigationBarFrame = [navigationBar convertRect:navigationBar.bounds toView:self.view];
            navigationBarHeight = MAX(navigationBarHeight, CGRectGetMaxY(navigationBarFrame));
        }
    }
    CGFloat separatorHeight = [SeparatorAppearance thicknessForView:self.viewNavigationSeparator];
    CGFloat rightSafeInset = MAX(self.view.safeAreaInsets.right, self.view.window.safeAreaInsets.right);
    if (@available(iOS 26.0, *))
        _rightNavbarSafeAreaSpacer.width = rightSafeInset > 0. ? kMargin : 0.;

    self.viewNavigationBar.frame = CGRectMake(0., 0., self.view.frame.size.width, navigationBarHeight);
    [self.view bringSubviewToFront:self.viewNavigationBar];

    CGFloat previousTopInset = self.scrollView.contentInset.top;
    BOOL wasAtTop = self.scrollView.contentOffset.y <= -previousTopInset + 1.;
    self.scrollView.contentInset = UIEdgeInsetsMake(
            navigationBarHeight,
            0.,
            [OAUtilities getBottomMargin] + 52.,
            0.
    );
    if (wasAtTop && fabs(previousTopInset - navigationBarHeight) > 0.5)
        self.scrollView.contentOffset = CGPointMake(self.scrollView.contentOffset.x, -navigationBarHeight);
    // Keep the scrolling cards clear of the side system UI on devices with
    // an asymmetric safe area (for example iPhone Duo in landscape).
    self.scrollView.frame = CGRectMake(0., 0.,
            self.view.bounds.size.width - rightSafeInset,
            self.view.bounds.size.height);
    // The system navbar button slightly overlaps the content edge. Extend only
    // its white background; keep the scrollable controls inside the safe area.
    _rightContentBackgroundView.frame = CGRectMake(CGRectGetMaxX(self.scrollView.frame),
            0., MIN(12., rightSafeInset), self.view.bounds.size.height);
    CGRect backgroundFrame = _backgroundAboveScrollViewContainer.frame;
    backgroundFrame.origin.y = -self.scrollView.contentInset.top;
    backgroundFrame.size.height = self.scrollView.contentInset.top;
    _backgroundAboveScrollViewContainer.frame = backgroundFrame;

    CGRect frame = self.buttonNavigationBack.frame;
    frame.origin.x = [OAUtilities getLeftMargin] + 10.;
    frame.origin.y = navigationBarHeight - navigationBarHeight / 2 - self.buttonNavigationBack.frame.size.height / 2;
    if (_type == EOAChooseSubscription)
        frame.origin.y += [OAUtilities getTopMargin] / 2;
    self.buttonNavigationBack.frame = frame;

    frame = self.buttonNavigationRestore.frame;
    frame.origin.x = self.viewNavigationBar.frame.size.width - self.buttonNavigationRestore.frame.size.width - 10. - rightSafeInset;
    frame.origin.y = navigationBarHeight - navigationBarHeight / 2 - self.buttonNavigationRestore.frame.size.height / 2;
    if (_type == EOAChooseSubscription)
        frame.origin.y += [OAUtilities getTopMargin] / 2;
    self.buttonNavigationRestore.frame = frame;

    CGFloat iconOffset = 10. + 28. + 16.;
    frame = self.labelNavigationTitle.frame;
    frame.origin.x = iconOffset;
    frame.origin.y = navigationBarHeight - navigationBarHeight / 2 - self.labelNavigationTitle.frame.size.height / 2;
    if (_type == EOAChooseSubscription)
        frame.origin.y += [OAUtilities getTopMargin] / 2;
    frame.size.width = self.view.frame.size.width - iconOffset * 2;
    self.labelNavigationTitle.frame = frame;

    self.viewNavigationSeparator.frame = CGRectMake(
            0,
            navigationBarHeight - separatorHeight,
            self.view.frame.size.width,
            separatorHeight
    );

    [self updateScrollViewContainerSize];
}

- (void)updateScrollViewContainerSize
{
    CGFloat contentWidth = self.scrollView.bounds.size.width;
    if ([self.scrollView isDirectionRTL])
    {
        _labelIncludes.transform = CGAffineTransformMakeScale(-1.0, 1.0);
        _labelIncludes.textAlignment = NSTextAlignmentRight;
        _labelNotIncluded.transform = CGAffineTransformMakeScale(-1.0, 1.0);
        _labelNotIncluded.textAlignment = NSTextAlignmentRight;
        _subscriptionManagement.transform = CGAffineTransformMakeScale(-1.0, 1.0);
        _subscriptionManagement.textAlignment = NSTextAlignmentRight;
    }
    
    CGFloat y = 0;
    for (UIView *view in self.scrollViewContainerView.subviews)
    {
        if ([view isKindOfClass:[OABaseFeatureCardView class]])
        {
            OABaseFeatureCardView *card = (OABaseFeatureCardView *) view;
            y += [card updateFrame:y width:contentWidth];
        }
    }
    self.scrollViewContainerView.frame = CGRectMake(
            0.,
            0.,
            contentWidth,
            CGRectGetMaxY(self.scrollViewContainerView.subviews.lastObject.frame)
    );

    if (_type == EOAChooseSubscription)
    {
        CGSize subscriptionManagementSize = [OAUtilities calculateTextBounds:_subscriptionManagement.text
                                                                       width:contentWidth - (20. + [OAUtilities getLeftMargin]) * 2
                                                                        font:_subscriptionManagement.font];
        _subscriptionManagement.frame = CGRectMake(
                20. + [OAUtilities getLeftMargin],
                self.scrollViewContainerView.frame.size.height + 20.,
                contentWidth - 20. * 2 - [OAUtilities getLeftMargin] * 2,
                subscriptionManagementSize.height
        );

        [_buttonTermsOfUse updateFrame:_subscriptionManagement.frame.origin.y + _subscriptionManagement.frame.size.height
                                 width:contentWidth];
        [_buttonPrivacyPolicy updateFrame:_buttonTermsOfUse.frame.origin.y + _buttonTermsOfUse.frame.size.height
                                    width:contentWidth];
    }

    self.buttonRestore.frame = CGRectMake(
            kMargin + [OAUtilities getLeftMargin],
            _type == EOAChooseSubscription
                    ? _buttonPrivacyPolicy.frame.origin.y + _buttonPrivacyPolicy.frame.size.height + 5.
                    : self.scrollViewContainerView.frame.size.height + 20.,
            contentWidth - kMargin * 2 - [OAUtilities getLeftMargin] * 2,
            self.buttonRestore.frame.size.height
    );

    if (_type == EOAChoosePlan)
    {
        self.buttonLater.frame = CGRectMake(
                kMargin + [OAUtilities getLeftMargin],
                CGRectGetMaxY(self.buttonRestore.frame) + kMargin,
                contentWidth - kMargin * 2 - [OAUtilities getLeftMargin] * 2,
                self.buttonLater.frame.size.height
        );
    }
    else if (_type == EOAChooseSubscription)
    {
        CGFloat separatorHeight = [SeparatorAppearance thicknessForView:_viewIncludesSeparator];
        _viewIncludesSeparator.frame = CGRectMake(
                0.,
                self.buttonRestore.frame.origin.y + self.buttonRestore.frame.size.height + 20.,
                contentWidth,
                separatorHeight
        );

        CGSize includesSize = [OAUtilities calculateTextBounds:_labelIncludes.text
                                                         width:contentWidth - (20. + [OAUtilities getLeftMargin]) * 2
                                                          font:_labelIncludes.font];
        CGFloat includesVerticalOffset = includesSize.height > kMinRowHeight ? 9. : (kMinRowHeight - includesSize.height) / 2;
        _labelIncludes.frame = CGRectMake(
                20. + [OAUtilities getLeftMargin],
                _viewIncludesSeparator.frame.origin.y + separatorHeight,
                contentWidth - (20. + [OAUtilities getLeftMargin]) * 2,
                includesSize.height + includesVerticalOffset * 2
        );

        y = _labelIncludes.frame.origin.y + _labelIncludes.frame.size.height;
        for (OAFeatureCardRow *cardRow in _includedRows)
        {
            y += [cardRow updateFrame:y width:contentWidth] + 36.;
        }

        BOOL isMaps = [OAIAPHelper isFullVersion:_product] || ([_product isKindOfClass:OASubscription.class] && [OAIAPHelper isMapsSubscription:(OASubscription *) _product]);
        if (isMaps)
        {
            CGSize notIncludedSize = [OAUtilities calculateTextBounds:_labelNotIncluded.text
                                                                width:contentWidth - (20. + [OAUtilities getLeftMargin]) * 2
                                                                 font:_labelNotIncluded.font];
            CGFloat notIncludedVerticalOffset = notIncludedSize.height > kMinRowHeight ? 9. : (kMinRowHeight - notIncludedSize.height) / 2;
            _labelNotIncluded.frame = CGRectMake(
                    20. + [OAUtilities getLeftMargin],
                    _includedRows.lastObject.frame.origin.y + _includedRows.lastObject.frame.size.height + 32.,
                    contentWidth - (20. + [OAUtilities getLeftMargin]) * 2,
                    notIncludedSize.height + notIncludedVerticalOffset * 2
            );

            y = _labelNotIncluded.frame.origin.y + _labelNotIncluded.frame.size.height;
            for (OAFeatureCardRow *cardRow in _notIncludedRows)
            {
                y += [cardRow updateFrame:y width:contentWidth] + 36.;
            }
        }
    }

    self.scrollView.contentSize = CGSizeMake(
            contentWidth,
            CGRectGetMaxY(_type == EOAChoosePlan ? self.buttonLater.frame : _lastIncludedView.frame) + kMargin
    );
}

- (void)setupNavbarButtonsForIOS26
{
    UIButton *leftButton = [[UIButton alloc] initWithFrame:CGRectMake(0., 0., kDefaultBarButtonWidth, kDefaultBarButtonHeight)];
    leftButton.contentHorizontalAlignment = self.showsCloseButton ? UIControlContentHorizontalAlignmentCenter : UIControlContentHorizontalAlignmentTrailing;
    [leftButton setTintColor:[UIColor colorNamed:ACColorNameIconColorActive]];
    [leftButton setImage:[UIImage imageNamed:self.showsCloseButton ? ACImageNameIcNavbarClose : ACImageNameIcNavbarChevron] forState:UIControlStateNormal];
    [leftButton removeTarget:nil action:nil forControlEvents:UIControlEventAllEvents];
    [leftButton addTarget:self action:@selector(onLeftNavbarButtonPressed) forControlEvents:UIControlEventTouchUpInside];
    
    UIBarButtonItem *leftNavbarButton = [[UIBarButtonItem alloc] initWithCustomView:leftButton];
    leftNavbarButton.accessibilityLabel = OALocalizedString(self.showsCloseButton ? @"shared_string_close" : @"shared_string_back");
    leftButton.accessibilityLabel = leftNavbarButton.accessibilityLabel;
    [self.navigationItem setLeftBarButtonItem:leftNavbarButton animated:YES];
    
    UIImage *rightNavbarButtonCustomIcon = [UIImage templateImageNamed:_type == EOAChoosePlan ? ACImageNameIcCustomReset : ACImageNameIcNavbarHelp];
    UIButton *rightButton = [[UIButton alloc] initWithFrame:CGRectMake(0., 0., kDefaultBarButtonWidth, kDefaultBarButtonHeight)];
    [rightButton setTintColor:[UIColor colorNamed:ACColorNameIconColorActive]];
    [rightButton setImage:rightNavbarButtonCustomIcon forState:UIControlStateNormal];
    [rightButton removeTarget:nil action:nil forControlEvents:UIControlEventAllEvents];
    [rightButton addTarget:self action:@selector(helpButtonClicked:) forControlEvents:UIControlEventTouchUpInside];
    
    UIBarButtonItem *rightNavbarButton = [[UIBarButtonItem alloc] initWithCustomView:rightButton];
    _rightNavbarSafeAreaSpacer = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFixedSpace target:nil action:nil];
    _rightNavbarSafeAreaSpacer.width = 0.;
    [self.navigationItem setRightBarButtonItems:@[_rightNavbarSafeAreaSpacer, rightNavbarButton] animated:YES];
}

- (void)updateAppearance
{
    if (@available(iOS 26.0, *))
    {
        if (_isHeaderBlurred)
        {
            UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
            [appearance configureWithOpaqueBackground];
            appearance.backgroundColor = [UIColor colorNamed:ACColorNameViewBg];
            appearance.titleTextAttributes = @{
                NSFontAttributeName : [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline],
                NSForegroundColorAttributeName : [UIColor colorNamed:ACColorNameTextColorPrimary]
            };
            self.navigationController.navigationBar.scrollEdgeAppearance = appearance;
            self.navigationController.navigationBar.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
        }
        else
        {
            self.navigationController.navigationBar.scrollEdgeAppearance = nil;
            self.navigationController.navigationBar.tintColor = UIColor.clearColor;
        }
    }
}

- (void)setupButton:(UIButton *)button
{
    if ([self.scrollView isDirectionRTL])
    {
        self.buttonLater.transform = CGAffineTransformMakeScale(-1.0, 1.0);
        self.buttonRestore.transform = CGAffineTransformMakeScale(-1.0, 1.0);
    }
    
    [button setTitleColor:[UIColor colorNamed:ACColorNameButtonTextColorSecondary] forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont scaledSystemFontOfSize:15. weight:UIFontWeightSemibold];
}

- (OAFeatureCardRow *)addSimpleRow:(NSString *)title
                       showDivider:(BOOL)showDivider
                              icon:(NSString *)icon
                      aboveSubview:(UIView *)aboveSubview
{
    OAFeatureCardRow *row = [[OAFeatureCardRow alloc] initWithType:EOAFeatureCardRowSimple];
    [row updateSimpleRowInfo:title
                 showDivider:showDivider
           dividerLeftMargin:20.
                        icon:icon];
    row.delegate = self;
    [self.scrollView insertSubview:row aboveSubview:aboveSubview];
    row.backgroundColor = self.scrollView.backgroundColor;
    return row;
}

- (void)openSafariWithURL:(NSString *)url
{
    SFSafariViewController *safariViewController = [[SFSafariViewController alloc] initWithURL:[NSURL URLWithString:url]];
    [self presentViewController:safariViewController animated:YES completion:nil];
}

- (IBAction) helpButtonClicked:(id)sender
{
    if (_type == EOAChoosePlan)
        [[OARootViewController instance] requestProductsWithProgress:YES reload:YES restorePurchases:YES];
    else if (_type == EOAChooseSubscription)
        [self openSafariWithURL:[kDocsPurchasesIOS localizedURLIfAvailable]];
}

- (IBAction) onButtonRestorePressed:(id)sender
{
    [[OARootViewController instance] requestProductsWithProgress:YES reload:YES restorePurchases:YES];
}

- (void) productPurchased:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self dismissViewController];
        if (self.delegate)
            [self.delegate onProductNotification];
    });
}

- (void) productPurchaseFailed:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [OAUtilities showToast:[NSString stringWithFormat:OALocalizedString(@"prch_failed"), _product.localizedTitle]
                       details:nil
                      duration:4
                        inView:self.view];
    });
}

- (void) productsRequested:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (_type == EOAChoosePlan)
        {
            OAFeatureCardView *featureCardView = self.scrollViewContainerView.subviews.lastObject;
            [featureCardView updateInfo:_selectedFeature replaceFeatureRows:YES];
        }
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
    });
}

- (void) productRestored:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self dismissViewController];
        if (self.delegate)
            [self.delegate onProductNotification];
    });
}

#pragma mark - SFSafariViewControllerDelegate

- (void)safariViewControllerDidFinish:(SFSafariViewController *)controller
{
    [controller dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - UIScrollViewDelegate

- (void)scrollViewDidScroll:(UIScrollView *)scrollView
{
    CGFloat y = scrollView.contentOffset.y;
    if (_type == EOAChooseSubscription)
        y += [OAUtilities getTopMargin];
    
    if (@available(iOS 26.0, *))
    {
    }
    else
    {
        CGRect backgroundFrame = _backgroundAboveScrollViewContainer.frame;
        backgroundFrame.origin.y = y < 0. ? y : -y;
        backgroundFrame.size.height = y < 0. ? ABS(y) : 0.;
        _backgroundAboveScrollViewContainer.frame = backgroundFrame;
    }

    if (!_isHeaderBlurred && y > 0.)
    {
        [self.viewNavigationBar addBlurEffect:[ThemeManager shared].isLightTheme cornerRadius:0. padding:0.];
        if (@available(iOS 26.0, *))
        {
            [self.navigationItem.titleView setHidden:NO];
        }
        else
        {
            self.labelNavigationTitle.hidden = NO;
            self.viewNavigationSeparator.hidden = NO;
        }
        _isHeaderBlurred = YES;
    }
    else if (_isHeaderBlurred && y <= 0.)
    {
        [self.viewNavigationBar removeBlurEffect];
        self.viewNavigationBar.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
        if (@available(iOS 26.0, *))
        {
            [self.navigationItem.titleView setHidden:YES];
        }
        else
        {
            self.labelNavigationTitle.hidden = YES;
            self.viewNavigationSeparator.hidden = YES;
        }
        _isHeaderBlurred = NO;
    }
    [self updateAppearance];
}

#pragma mark - OAFeatureCardRowDelegate

- (void)onFeatureSelected:(NSInteger)tag state:(UIGestureRecognizerState)state
{
    UIView *targetView = nil;
    for (UIView *subview in self.scrollView.subviews)
    {
        if (subview.tag == tag)
        {
            targetView = subview;
            break;
        }
    }
    
    if (![targetView isKindOfClass:[OAFeatureCardRow class]])
        return;
    
    OAFeatureCardRow *row = (OAFeatureCardRow *)targetView;
    UIColor *baseColor = self.scrollView.backgroundColor;
    UIColor *highlightColor = [UIColor colorNamed:ACColorNameButtonBgColorTertiary];

    if (state == UIGestureRecognizerStateBegan)
    {
        _buttonPressCanceled = NO;
        [UIView animateWithDuration:0.2 animations:^{
            row.backgroundColor = highlightColor;
        }];
    }
    else if (state == UIGestureRecognizerStateChanged)
    {
        _buttonPressCanceled = YES;
        [UIView animateWithDuration:0.2 animations:^{
            row.backgroundColor = baseColor;
        }];
    }
    else if (state == UIGestureRecognizerStateEnded)
    {
        if (_buttonPressCanceled)
        {
            _buttonPressCanceled = NO;
            return;
        }

        [UIView animateWithDuration:0.2 animations:^{
            row.backgroundColor = highlightColor;
        } completion:^(BOOL finished) {
            [UIView animateWithDuration:0.2 animations:^{
                row.backgroundColor = baseColor;
            } completion:^(BOOL finished) {
                if (tag == _buttonTermsOfUse.tag)
                    [self openSafariWithURL:[kOsmAndTermsOfUse localizedURLIfAvailable]];
                else if (tag == _buttonPrivacyPolicy.tag)
                    [self openSafariWithURL:[kOsmAndPrivacyPolicy localizedURLIfAvailable]];
            }];
        }];
    }
    else if (state == UIGestureRecognizerStateCancelled || state == UIGestureRecognizerStateFailed)
    {
        [UIView animateWithDuration:0.2 animations:^{
            row.backgroundColor = baseColor;
        }];
    }
}

#pragma mark - OAFeatureCardViewDelegate

- (void)onFeatureSelected:(OAFeature *)feature
{
    _selectedFeature = feature;
    NSString *title = [_selectedFeature getListTitle];
    if (@available(iOS 26.0, *))
    {
        UILabel *titleLabel = (UILabel *)self.navigationItem.titleView;
        titleLabel.text = title;
        [titleLabel sizeToFit];
    }
    else
    {
        self.labelNavigationTitle.text = title;
    }
    [self updateScrollViewContainerSize];
}

- (void)onPlanTypeSelected:(OAProduct *)subscription
{
    if (_type == EOAChoosePlan)
    {
        OAChoosePlanViewController *chooseSubscriptionViewController =
                [[OAChoosePlanViewController alloc] initWithProduct:subscription
                                                               type:EOAChooseSubscription];
        chooseSubscriptionViewController.delegate = self;

        UINavigationController *navController = [[UINavigationController alloc] initWithRootViewController:chooseSubscriptionViewController];
        navController.modalPresentationStyle = UIModalPresentationFullScreen;
        navController.navigationBarHidden = YES;
        [self presentViewController:navController animated:YES completion:nil];
    }
    else if (_type == EOAChooseSubscription)
    {
        [OAAnalyticsHelper logEvent:@"in_app_purchase_redirect_from_choose_plan"];
        [[OARootViewController instance] buyProduct:subscription showProgress:YES];
    }
}

- (void)onLearnMoreButtonSelected
{
    [self.scrollView setContentOffset:CGPointMake(0.,_labelIncludes.frame.origin.y - self.viewNavigationBar.frame.size.height)
                             animated:YES];
}

#pragma mark - OAChoosePlanDelegate

- (void)onProductNotification
{
    [self dismissViewController];
}

@end
