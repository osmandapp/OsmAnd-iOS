#import "OADiscountBottomSheetViewController.h"
#import "OAChoosePlanHelper.h"
#import "OAPlanTypeCardRow.h"
#import "OAIAPHelper.h"
#import "OAProducts.h"
#import "OARootViewController.h"
#import "OAUtilities.h"
#import "Localization.h"
#import "GeneratedAssetSymbols.h"
#import "OADiscountHelper.h"

@interface OADiscountBottomSheetViewController () <OAPlanTypeCardRowDelegate>
@end

@implementation OADiscountBottomSheetViewController
{
    NSString *_saleTitle;
    NSString *_message;
    NSString *_discount;
    NSString *_buttonTitle;
    UIImage *_icon;
    OAProduct *_product;
    UIScrollView *_scrollView;
    UIStackView *_content;
    UIView *_pricesContainer;
    UIView *_featuresContainer;
    NSArray<UIStackView *> *_featureChips;
    NSLayoutConstraint *_featuresHeight;
    NSLayoutConstraint *_pricesHeight;
    NSArray<OAPlanTypeCardRow *> *_priceRows;
    OAPlanTypeCardRow *_purchaseRow;
    UILabel *_discountBadge;
    BOOL _isPro;
    BOOL _buttonPressCanceled;
    NSInteger _selectedIndex;
}

- (instancetype)initWithSaleTitle:(NSString *)saleTitle
                     description:(NSString *)description
                        discount:(NSString *)discount
                         product:(OAProduct *)product
                            icon:(UIImage *)icon
                     buttonTitle:(NSString *)buttonTitle
{
    self = [super initWithNibName:nil bundle:nil];
    if (self)
    {
        _saleTitle = [saleTitle copy];
        _message = [description copy];
        _discount = [discount copy];
        _buttonTitle = [buttonTitle copy];
        _isPro = [product isKindOfClass:OASubscription.class] && [OAIAPHelper isOsmAndProSubscription:(OASubscription *)product];
        _selectedIndex = _isPro ? 1 : 0;
        BOOL isMaps = [OAIAPHelper isFullVersion:product]
            || ([product isKindOfClass:OASubscription.class] && [OAIAPHelper isMapsSubscription:(OASubscription *)product]);
        _product = _isPro || isMaps ? product : nil;
        _icon = icon;
        self.modalPresentationStyle = UIModalPresentationPageSheet;
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage imageNamed:ACImageNameIcNavbarClose]
                                                                         style:UIBarButtonItemStylePlain
                                                                        target:self action:@selector(close)];
    self.navigationItem.leftBarButtonItem.accessibilityLabel = OALocalizedString(@"shared_string_close");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:OALocalizedString(@"restore_purchase")
                                                                          style:UIBarButtonItemStylePlain
                                                                         target:self action:@selector(restore)];
    self.navigationController.navigationBar.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];

    UIImageView *background = [[UIImageView alloc] initWithImage:[UIImage imageNamed:ACImageNameImgBannerContours]];
    background.translatesAutoresizingMaskIntoConstraints = NO;
    background.contentMode = UIViewContentModeScaleAspectFill;
    background.clipsToBounds = YES;
    background.alpha = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.6 : 0.2;
    background.tag = 1;
    [self.view addSubview:background];

    _scrollView = [UIScrollView new];
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_scrollView];
    _content = [UIStackView new];
    _content.axis = UILayoutConstraintAxisVertical;
    _content.spacing = 16;
    _content.translatesAutoresizingMaskIntoConstraints = NO;
    [_scrollView addSubview:_content];
    [NSLayoutConstraint activateConstraints:@[
        [background.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [background.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [background.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [background.heightAnchor constraintEqualToConstant:300],
        [_scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [_scrollView.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [_scrollView.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],
        [_scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_content.topAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.topAnchor constant:12],
        [_content.leadingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.leadingAnchor],
        [_content.trailingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.trailingAnchor],
        [_content.bottomAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.bottomAnchor constant:-24],
        [_content.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor]
    ]];

    UIStackView *header = [UIStackView new];
    header.axis = UILayoutConstraintAxisVertical;
    header.alignment = UIStackViewAlignmentCenter;
    header.spacing = 12;
    header.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 20, 0, 20);
    header.layoutMarginsRelativeArrangement = YES;
    UIImage *image = _icon;
    if (_product)
        image = [UIImage imageNamed:_isPro ? ACImageNameIcCustomOsmandProLogoColored : ACImageNameIcCustomOsmandMapsPlus];
    UIImageView *icon = [[UIImageView alloc] initWithImage:image];
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [icon.widthAnchor constraintEqualToConstant:66].active = YES;
    [icon.heightAnchor constraintEqualToConstant:66].active = YES;
    [header addArrangedSubview:icon];
    UILabel *title = [self label:_product.localizedTitle ?: _saleTitle style:UIFontTextStyleLargeTitle];
    title.textAlignment = NSTextAlignmentCenter;
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    [header addArrangedSubview:title];
    if (_product)
    {
        UILabel *subtitle = [self label:_saleTitle style:UIFontTextStyleHeadline];
        subtitle.textAlignment = NSTextAlignmentCenter;
        [header addArrangedSubview:subtitle];
    }
    _discountBadge = [self label:[NSString stringWithFormat:@"  %@  ", _discount] style:UIFontTextStyleHeadline];
    _discountBadge.textColor = [UIColor colorNamed:ACColorNameButtonTextColorPrimary];
    _discountBadge.backgroundColor = [UIColor colorNamed:ACColorNameSaleBadgeColor];
    _discountBadge.layer.cornerRadius = 12;
    _discountBadge.clipsToBounds = YES;
    _discountBadge.accessibilityLabel = _discount;
    _discountBadge.hidden = _discount.length == 0;
    [header addArrangedSubview:_discountBadge];
    [_content addArrangedSubview:header];

    UIStackView *features = [UIStackView new];
    features.axis = UILayoutConstraintAxisVertical;
    features.spacing = 8;
    features.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 20, 0, 20);
    features.layoutMarginsRelativeArrangement = YES;
    if (_product)
    {
        NSArray<OAFeature *> *items;
        if (!_isPro)
            items = @[OAFeature.UNLIMITED_MAP_DOWNLOADS, OAFeature.CARPLAY, OAFeature.OSMAND_CLOUD, OAFeature.TERRAIN];
        else
            items = @[OAFeature.OSMAND_CLOUD, OAFeature.HOURLY_MAP_UPDATES,
                      OAIAPHelper.isMapsPlusAvailable ? OAFeature.RELIEF_3D : OAFeature.UNLIMITED_MAP_DOWNLOADS,
                      OAFeature.VEHICLEMETRICS];
        _featuresContainer = [UIView new];
        _featuresHeight = [_featuresContainer.heightAnchor constraintEqualToConstant:0];
        _featuresHeight.active = YES;
        NSMutableArray<UIStackView *> *chips = [NSMutableArray new];
        for (OAFeature *feature in items)
        {
            UIStackView *row = [UIStackView new];
            row.alignment = UIStackViewAlignmentCenter;
            row.spacing = 8;
            row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(6, 9, 6, 9);
            row.layoutMarginsRelativeArrangement = YES;
            row.backgroundColor = [UIColor colorNamed:ACColorNameButtonBgColorSecondary];
            row.layer.cornerRadius = 8;
            UIImageView *featureIcon = [[UIImageView alloc] initWithImage:feature.getIcon];
            featureIcon.contentMode = UIViewContentModeScaleAspectFit;
            [featureIcon.widthAnchor constraintEqualToConstant:24].active = YES;
            [featureIcon.heightAnchor constraintEqualToConstant:24].active = YES;
            [row addArrangedSubview:featureIcon];
            [row addArrangedSubview:[self label:feature.getListTitle style:UIFontTextStyleBody]];
            [_featuresContainer addSubview:row];
            [chips addObject:row];
        }
        _featureChips = chips;
        [features addArrangedSubview:_featuresContainer];
    }
    else if (_message.length > 0)
    {
        [features addArrangedSubview:[self label:_message style:UIFontTextStyleBody]];
    }
    UIButton *learnMore = [UIButton buttonWithType:UIButtonTypeSystem];
    [learnMore setTitle:_buttonTitle.length > 0 ? _buttonTitle : OALocalizedString(@"shared_string_learn_more") forState:UIControlStateNormal];
    learnMore.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    learnMore.titleLabel.adjustsFontForContentSizeCategory = YES;
    learnMore.titleLabel.numberOfLines = 0;
    [learnMore.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [learnMore addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    [features addArrangedSubview:learnMore];
    [_content addArrangedSubview:features];

    _pricesContainer = [UIView new];
    _pricesHeight = [_pricesContainer.heightAnchor constraintEqualToConstant:0];
    _pricesHeight.active = YES;
    [_content addArrangedSubview:_pricesContainer];
    [self updateProducts];
    if (_product)
    {
        UILabel *cancel = [self label:OALocalizedString(@"subscription_cancel_description") style:UIFontTextStyleFootnote];
        cancel.textAlignment = NSTextAlignmentCenter;
        cancel.textColor = [UIColor colorNamed:ACColorNameTextColorSecondary];
        [_content addArrangedSubview:cancel];
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(productsRequested) name:OAIAPProductsRequestSucceedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(purchasesChanged) name:OAIAPProductPurchasedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(purchasesChanged) name:OAIAPProductsRestoredNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(saleUpdated) name:OADiscountInfoUpdatedNotification object:nil];
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    CGFloat contentWidth = self.view.bounds.size.width - self.view.safeAreaInsets.left - self.view.safeAreaInsets.right;
    CGFloat width = MAX(0, contentWidth - 40);
    CGFloat x = 0;
    CGFloat y = 0;
    CGFloat rowHeight = 0;
    BOOL rtl = self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    for (UIStackView *chip in _featureChips)
    {
        CGSize size = [chip systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
        CGFloat chipWidth = MIN(size.width, width);
        size = [chip systemLayoutSizeFittingSize:CGSizeMake(chipWidth, UILayoutFittingCompressedSize.height)
                  withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        if (x > 0 && x + chipWidth > width)
        {
            y += rowHeight + 8;
            x = 0;
            rowHeight = 0;
        }
        chip.frame = CGRectMake(rtl ? width - x - chipWidth : x, y, chipWidth, MAX(36, size.height));
        rowHeight = MAX(rowHeight, chip.bounds.size.height);
        x += chipWidth + 8;
    }
    if (fabs(_featuresHeight.constant - y - rowHeight) > 0.5)
        _featuresHeight.constant = y + rowHeight;
    y = 0;
    for (OAPlanTypeCardRow *row in _pricesContainer.subviews)
    {
        y += [row updateFrame:y width:contentWidth] + 8;
    }
    if (fabs(_pricesHeight.constant - y) > 0.5)
        _pricesHeight.constant = y;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];
    [self.view viewWithTag:1].alpha = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.6 : 0.2;
    for (OAPlanTypeCardRow *row in _priceRows)
        [row updateSelected:row.tag == _selectedIndex];
}

- (UILabel *)label:(NSString *)text style:(UIFontTextStyle)style
{
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    label.textColor = [UIColor colorNamed:ACColorNameTextColorPrimary];
    return label;
}

- (void)updateProducts
{
    if (!_product)
        return;
    for (UIView *view in _pricesContainer.subviews)
        [view removeFromSuperview];
    OAIAPHelper *helper = OAIAPHelper.sharedInstance;
    NSArray<OAProduct *> *products = _isPro ? @[helper.proMonthly, helper.proAnnually] : @[helper.mapsAnnually, helper.mapsFull];
    NSMutableArray<OAPlanTypeCardRow *> *rows = [NSMutableArray new];
    for (OAProduct *product in products)
    {
        OAPlanTypeCardRow *row = [[OAPlanTypeCardRow alloc] initWithType:EOAPlanTypeChooseSubscription];
        row.tag = rows.count;
        row.delegate = self;
        [row updateInfo:product selectedFeature:nil selected:rows.count == _selectedIndex];
        [_pricesContainer addSubview:row];
        [rows addObject:row];
    }
    _priceRows = rows;
    _purchaseRow = [[OAPlanTypeCardRow alloc] initWithType:EOAPlanTypePurchase];
    _purchaseRow.delegate = self;
    [_purchaseRow updateInfo:products[_selectedIndex] selectedFeature:nil selected:NO];
    [_pricesContainer addSubview:_purchaseRow];
    [self.view setNeedsLayout];
}

- (void)onPlanTypeSelected:(NSInteger)tag type:(OAPlanTypeCardRowType)type state:(UIGestureRecognizerState)state subscription:(OAProduct *)subscription
{
    if (state == UIGestureRecognizerStateBegan || state == UIGestureRecognizerStateCancelled || state == UIGestureRecognizerStateFailed)
        _buttonPressCanceled = NO;
    if (state == UIGestureRecognizerStateChanged)
        _buttonPressCanceled = YES;
    if (state != UIGestureRecognizerStateEnded)
        return;
    if (_buttonPressCanceled)
    {
        _buttonPressCanceled = NO;
        return;
    }
    if (type == EOAPlanTypeChooseSubscription)
    {
        _selectedIndex = tag;
        for (OAPlanTypeCardRow *row in _priceRows)
            [row updateSelected:row.tag == tag];
        [_purchaseRow updateInfo:subscription selectedFeature:nil selected:NO];
        [self.view setNeedsLayout];
    }
    else if (type == EOAPlanTypePurchase)
    {
        [[OARootViewController instance] buyProduct:subscription showProgress:YES];
    }
}

- (void)purchasesChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (OAIAPHelper.isOsmAndProAvailable || (!_isPro && OAIAPHelper.isMapsPlusAvailable))
            [self close];
    });
}

- (void)productsRequested
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateProducts];
    });
}

- (void)saleUpdated
{
    _discount = OADiscountHelper.instance.currentSaleDiscount;
    _discountBadge.text = [NSString stringWithFormat:@"  %@  ", _discount];
    _discountBadge.accessibilityLabel = _discount;
    _discountBadge.hidden = _discount.length == 0;
}

- (void)close
{
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)restore
{
    [[OARootViewController instance] requestProductsWithProgress:YES reload:YES restorePurchases:YES];
}

- (void)open
{
    void (^action)(void) = self.onOpen;
    [self dismissViewControllerAnimated:YES completion:action];
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
