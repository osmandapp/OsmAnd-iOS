#import "OADiscountBottomSheetViewController.h"
#import "OAChoosePlanHelper.h"
#import "OAChoosePlanViewController.h"
#import "OAPlanTypeCardRow.h"
#import "OAIAPHelper.h"
#import "OAProducts.h"
#import "OARootViewController.h"
#import "OAUtilities.h"
#import "Localization.h"
#import "GeneratedAssetSymbols.h"
#import "OADiscountHelper.h"
#import "OsmAnd_Maps-Swift.h"

static NSString * const OADiscountContentDetentIdentifier = @"discountContent";

@interface OADiscountBottomSheetViewController () <OAPlanTypeCardRowDelegate>
@end

@implementation OADiscountBottomSheetViewController
{
    NSString *_saleTitle;
    NSString *_message;
    NSString *_discount;
    NSString *_buttonTitle;
    UIColor *_titleColor;
    UIColor *_descriptionColor;
    UIColor *_buttonTitleColor;
    UIImage *_icon;
    OAProduct *_product;
    UIScrollView *_scrollView;
    UIScrollView *_purchaseScrollView;
    UIStackView *_body;
    UIStackView *_content;
    UIStackView *_header;
    UIStackView *_productHeader;
    UIStackView *_purchaseContent;
    UILabel *_productTitle;
    UILabel *_cancellationLabel;
    UIButton *_learnMore;
    NSArray<OAFeature *> *_features;
    NSLayoutConstraint *_iconWidth;
    NSLayoutConstraint *_iconHeight;
    NSLayoutConstraint *_marketingHeight;
    NSLayoutConstraint *_marketingContentHeight;
    NSLayoutConstraint *_bodyBottom;
    NSLayoutConstraint *_purchaseHeight;
    UIView *_pricesContainer;
    UIView *_featuresContainer;
    NSArray<UIStackView *> *_featureChips;
    NSArray<UILabel *> *_featureLabels;
    NSLayoutConstraint *_featuresHeight;
    NSLayoutConstraint *_pricesHeight;
    NSArray<OAPlanTypeCardRow *> *_priceRows;
    OAPlanTypeCardRow *_purchaseRow;
    SaleBadgeLabel *_discountBadge;
    BOOL _isPro;
    BOOL _buttonPressCanceled;
    NSInteger _selectedIndex;
    CGFloat _contentSheetHeight;
}

#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 270100
- (UIVerticalBarBehavior)preferredVerticalBarBehavior API_AVAILABLE(ios(27.1))
{
    return UIVerticalBarBehaviorDisabled;
}
#endif

- (BOOL)prefersStatusBarHidden
{
    if (@available(iOS 27.1, *))
        return self.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone;
    return [super prefersStatusBarHidden];
}

- (instancetype)initWithSaleTitle:(NSString *)saleTitle
                     description:(NSString *)description
                        discount:(NSString *)discount
                         product:(OAProduct *)product
                            icon:(UIImage *)icon
                     buttonTitle:(NSString *)buttonTitle
                      titleColor:(UIColor *)titleColor
                descriptionColor:(UIColor *)descriptionColor
                buttonTitleColor:(UIColor *)buttonTitleColor
{
    self = [super initWithNibName:nil bundle:nil];
    if (self)
    {
        _saleTitle = [saleTitle copy];
        _message = [description copy];
        _discount = [discount copy];
        _buttonTitle = [buttonTitle copy];
        _titleColor = titleColor;
        _descriptionColor = descriptionColor;
        _buttonTitleColor = buttonTitleColor;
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
    _purchaseContent = [UIStackView new];
    _purchaseContent.axis = UILayoutConstraintAxisVertical;
    _purchaseContent.spacing = 8;
    _purchaseContent.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 0, 12, 0);
    _purchaseContent.layoutMarginsRelativeArrangement = YES;
    _purchaseContent.insetsLayoutMarginsFromSafeArea = NO;
    [_purchaseContent setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    [_purchaseContent setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    _purchaseScrollView = [UIScrollView new];
    _purchaseContent.translatesAutoresizingMaskIntoConstraints = NO;
    [_purchaseScrollView addSubview:_purchaseContent];
    _purchaseHeight = [_purchaseScrollView.heightAnchor constraintEqualToConstant:0];
    _purchaseHeight.active = YES;
    _body = [[UIStackView alloc] initWithArrangedSubviews:@[_scrollView, _purchaseScrollView]];
    _body.axis = UILayoutConstraintAxisVertical;
    _body.spacing = 8;
    _body.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_body];
    _marketingHeight = [_scrollView.heightAnchor constraintEqualToAnchor:_body.heightAnchor];
    _marketingContentHeight = [_scrollView.heightAnchor constraintEqualToConstant:0];
    _marketingContentHeight.active = YES;
    _bodyBottom = [_body.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor];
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
        [_body.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [_body.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [_body.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],
        [_body.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [_purchaseContent.topAnchor constraintEqualToAnchor:_purchaseScrollView.contentLayoutGuide.topAnchor],
        [_purchaseContent.leadingAnchor constraintEqualToAnchor:_purchaseScrollView.contentLayoutGuide.leadingAnchor],
        [_purchaseContent.trailingAnchor constraintEqualToAnchor:_purchaseScrollView.contentLayoutGuide.trailingAnchor],
        [_purchaseContent.bottomAnchor constraintEqualToAnchor:_purchaseScrollView.contentLayoutGuide.bottomAnchor],
        [_purchaseContent.widthAnchor constraintEqualToAnchor:_purchaseScrollView.frameLayoutGuide.widthAnchor],
        [_content.topAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.topAnchor constant:12],
        [_content.leadingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.leadingAnchor],
        [_content.trailingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.trailingAnchor],
        [_content.bottomAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.bottomAnchor constant:-12],
        [_content.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor]
    ]];

    _header = [UIStackView new];
    _header.axis = UILayoutConstraintAxisVertical;
    _header.alignment = UIStackViewAlignmentCenter;
    _header.spacing = 12;
    _header.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 20, 0, 20);
    _header.layoutMarginsRelativeArrangement = YES;
    _header.insetsLayoutMarginsFromSafeArea = NO;
    _productHeader = [UIStackView new];
    _productHeader.axis = UILayoutConstraintAxisVertical;
    _productHeader.alignment = UIStackViewAlignmentCenter;
    _productHeader.spacing = 12;
    UIImage *image = _icon;
    if (_product)
        image = [UIImage imageNamed:_isPro ? ACImageNameIcCustomOsmandProLogoColored : ACImageNameIcCustomOsmandMapsPlus];
    UIImageView *icon = [[UIImageView alloc] initWithImage:image];
    icon.contentMode = UIViewContentModeScaleAspectFit;
    _iconWidth = [icon.widthAnchor constraintEqualToConstant:66];
    _iconHeight = [icon.heightAnchor constraintEqualToConstant:66];
    _iconWidth.active = YES;
    _iconHeight.active = YES;
    [_productHeader addArrangedSubview:icon];
    _productTitle = [self label:_product.localizedTitle ?: _saleTitle style:UIFontTextStyleLargeTitle];
    if (!_product && _titleColor)
        _productTitle.textColor = _titleColor;
    _productTitle.textAlignment = NSTextAlignmentCenter;
    _productTitle.accessibilityTraits = UIAccessibilityTraitHeader;
    if (_product)
        [_productHeader addArrangedSubview:_productTitle];
    [_header addArrangedSubview:_productHeader];
    [_productHeader.widthAnchor constraintLessThanOrEqualToAnchor:_header.layoutMarginsGuide.widthAnchor].active = YES;
    UILabel *saleTitle = _product ? [self label:_saleTitle style:UIFontTextStyleHeadline] : _productTitle;
    saleTitle.textAlignment = NSTextAlignmentCenter;
    _discountBadge = [SaleBadgeLabel new];
    _discountBadge.text = _discount;
    _discountBadge.hidden = _discount.length == 0;
    UIStackView *campaignHeader = [[UIStackView alloc] initWithArrangedSubviews:@[saleTitle, _discountBadge]];
    campaignHeader.alignment = UIStackViewAlignmentCenter;
    campaignHeader.spacing = 6;
    [_header addArrangedSubview:campaignHeader];
    [campaignHeader.widthAnchor constraintLessThanOrEqualToAnchor:_header.layoutMarginsGuide.widthAnchor].active = YES;
    [_content addArrangedSubview:_header];

    UIStackView *features = [UIStackView new];
    features.axis = UILayoutConstraintAxisVertical;
    features.spacing = 8;
    features.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 20, 0, 20);
    features.layoutMarginsRelativeArrangement = YES;
    features.insetsLayoutMarginsFromSafeArea = NO;
    if (_product)
    {
        NSArray<OAFeature *> *items;
        if (!_isPro)
            items = @[OAFeature.UNLIMITED_MAP_DOWNLOADS, OAFeature.CARPLAY, OAFeature.OSMAND_CLOUD, OAFeature.TERRAIN];
        else
            items = @[OAFeature.OSMAND_CLOUD, OAFeature.HOURLY_MAP_UPDATES,
                      OAIAPHelper.isMapsPlusAvailable ? OAFeature.RELIEF_3D : OAFeature.UNLIMITED_MAP_DOWNLOADS,
                      OAFeature.VEHICLEMETRICS];
        _features = items;
        _featuresContainer = [UIView new];
        _featuresHeight = [_featuresContainer.heightAnchor constraintEqualToConstant:0];
        _featuresHeight.active = YES;
        NSMutableArray<UIStackView *> *chips = [NSMutableArray new];
        NSMutableArray<UILabel *> *labels = [NSMutableArray new];
        for (OAFeature *feature in items)
        {
            NSString *title = feature.getListTitle;
            if (!_isPro && feature == OAFeature.OSMAND_CLOUD)
                title = OALocalizedString(@"sale_feature_settings_favorites_sync");
            else if (!_isPro && feature == OAFeature.TERRAIN)
                title = OALocalizedString(@"sale_feature_hillshade_contour_lines");
            UIStackView *row = [UIStackView new];
            row.alignment = UIStackViewAlignmentCenter;
            row.spacing = 8;
            row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(6, 9, 6, 9);
            row.layoutMarginsRelativeArrangement = YES;
            row.insetsLayoutMarginsFromSafeArea = NO;
            row.backgroundColor = [UIColor colorNamed:ACColorNameButtonBgColorSecondary];
            row.layer.cornerRadius = 8;
            row.tag = chips.count;
            row.isAccessibilityElement = YES;
            row.accessibilityLabel = title;
            row.accessibilityTraits = UIAccessibilityTraitButton;
            [row addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openFeature:)]];
            UIImageView *featureIcon = [[UIImageView alloc] initWithImage:feature.getIcon];
            featureIcon.contentMode = UIViewContentModeScaleAspectFit;
            [featureIcon.widthAnchor constraintEqualToConstant:24].active = YES;
            [featureIcon.heightAnchor constraintEqualToConstant:24].active = YES;
            [row addArrangedSubview:featureIcon];
            UILabel *label = [self label:title style:UIFontTextStyleBody];
            [row addArrangedSubview:label];
            [labels addObject:label];
            [_featuresContainer addSubview:row];
            [chips addObject:row];
        }
        _featureChips = chips;
        _featureLabels = labels;
        [features addArrangedSubview:_featuresContainer];
    }
    else if (_message.length > 0)
    {
        UILabel *description = [self label:_message style:UIFontTextStyleBody];
        if (_descriptionColor)
            description.textColor = _descriptionColor;
        [features addArrangedSubview:description];
    }
    _learnMore = [UIButton buttonWithType:UIButtonTypeSystem];
    if (!_product && _buttonTitleColor)
        [_learnMore setTitleColor:_buttonTitleColor forState:UIControlStateNormal];
    [_learnMore setTitle:_buttonTitle.length > 0 ? _buttonTitle : OALocalizedString(@"shared_string_learn_more") forState:UIControlStateNormal];
    _learnMore.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _learnMore.titleLabel.adjustsFontForContentSizeCategory = YES;
    _learnMore.titleLabel.numberOfLines = 0;
    [_learnMore.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [_learnMore addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    if (_product)
    {
        UIStackView *learnMoreChip = [[UIStackView alloc] initWithArrangedSubviews:@[_learnMore]];
        [_featuresContainer addSubview:learnMoreChip];
        _featureChips = [_featureChips arrayByAddingObject:learnMoreChip];
    }
    else
    {
        [features addArrangedSubview:_learnMore];
    }
    [_content addArrangedSubview:features];

    _pricesContainer = [UIView new];
    _pricesHeight = [_pricesContainer.heightAnchor constraintEqualToConstant:0];
    _pricesHeight.active = YES;
    [_purchaseContent addArrangedSubview:_pricesContainer];
    _purchaseScrollView.hidden = !_product;
    if (_product)
    {
        _cancellationLabel = [self label:OALocalizedString(@"subscription_cancel_description") style:UIFontTextStyleFootnote];
        _cancellationLabel.textAlignment = NSTextAlignmentCenter;
        _cancellationLabel.textColor = [UIColor colorNamed:ACColorNameTextColorSecondary];
        [_purchaseContent addArrangedSubview:_cancellationLabel];
        [self updateProducts];
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(productsRequested) name:OAIAPProductsRequestSucceedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(purchasesChanged) name:OAIAPProductPurchasedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(purchasesChanged) name:OAIAPProductsRestoredNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(saleUpdated) name:OADiscountInfoUpdatedNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    if (@available(iOS 16.0, *))
    {
        UISheetPresentationController *sheet = self.navigationController.sheetPresentationController;
        sheet.prefersScrollingExpandsWhenScrolledToEdge = NO;
        if ([sheet.detents.firstObject.identifier isEqualToString:OADiscountContentDetentIdentifier])
            return;
        __weak __typeof(self) weakSelf = self;
        UISheetPresentationControllerDetent *contentDetent = [UISheetPresentationControllerDetent customDetentWithIdentifier:OADiscountContentDetentIdentifier
            resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
                __strong __typeof(weakSelf) self = weakSelf;
                if (!self)
                    return context.maximumDetentValue;
                return self->_contentSheetHeight > 0 ? MIN(self->_contentSheetHeight, context.maximumDetentValue) : context.maximumDetentValue;
            }];
        sheet.detents = @[contentDetent, UISheetPresentationControllerDetent.largeDetent];
        sheet.selectedDetentIdentifier = OADiscountContentDetentIdentifier;
    }
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    CGFloat layoutHeight = self.view.window ? self.view.window.bounds.size.height : self.view.bounds.size.height;
    BOOL compact = layoutHeight < 750;
    BOOL columns = _product && self.view.bounds.size.width >= 600 && layoutHeight < 500;
    UILayoutConstraintAxis axis = columns ? UILayoutConstraintAxisHorizontal : UILayoutConstraintAxisVertical;
    if (_body.axis != axis)
    {
        _body.axis = axis;
        _body.distribution = columns ? UIStackViewDistributionFillEqually : UIStackViewDistributionFill;
        _body.alignment = columns ? UIStackViewAlignmentCenter : UIStackViewAlignmentFill;
        _marketingHeight.active = columns;
        _marketingContentHeight.active = !columns;
        _bodyBottom.active = columns;
        [_scrollView setContentOffset:CGPointZero animated:NO];
    }
    _productHeader.axis = compact ? UILayoutConstraintAxisHorizontal : UILayoutConstraintAxisVertical;
    _productHeader.spacing = compact ? 8 : 12;
    _header.spacing = compact ? 4 : 12;
    _content.spacing = compact ? 8 : 16;
    _iconWidth.constant = compact ? 40 : 66;
    _iconHeight.constant = _iconWidth.constant;
    _productTitle.font = [UIFont preferredFontForTextStyle:compact ? UIFontTextStyleTitle2 : UIFontTextStyleLargeTitle];
    UIFont *featureFont = [UIFont preferredFontForTextStyle:compact ? UIFontTextStyleSubheadline : UIFontTextStyleBody];
    for (UILabel *label in _featureLabels)
        label.font = featureFont;
    _learnMore.titleLabel.font = featureFont;
    [_body layoutIfNeeded];
    CGFloat contentWidth = _scrollView.bounds.size.width;
    CGFloat width = MAX(0, contentWidth - 40);
    CGFloat x = 0;
    CGFloat y = 0;
    CGFloat rowHeight = 0;
    BOOL rtl = self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    for (UIStackView *chip in _featureChips)
    {
        if (chip.hidden)
            continue;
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
        chip.frame = CGRectMake(rtl ? width - x - chipWidth : x, y, chipWidth, MAX(44, size.height));
        rowHeight = MAX(rowHeight, chip.bounds.size.height);
        x += chipWidth + 8;
    }
    if (fabs(_featuresHeight.constant - y - rowHeight) > 0.5)
        _featuresHeight.constant = y + rowHeight;
    _pricesContainer.transform = rtl ? CGAffineTransformMakeScale(-1.0, 1.0) : CGAffineTransformIdentity;
    y = 0;
    for (OAPlanTypeCardRow *row in _pricesContainer.subviews)
    {
        row.compact = compact;
        y += [row updateFrame:y width:_purchaseScrollView.bounds.size.width] + 8;
    }
    if (fabs(_pricesHeight.constant - y) > 0.5)
        _pricesHeight.constant = y;
    [_content layoutIfNeeded];
    [_purchaseContent layoutIfNeeded];
    CGFloat purchaseContentHeight = _product ? [_purchaseContent systemLayoutSizeFittingSize:CGSizeMake(_purchaseScrollView.bounds.size.width, UILayoutFittingCompressedSize.height)
                                          withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height : 0;
    CGFloat purchaseHeight = purchaseContentHeight;
    CGFloat marketingContentHeight = [_content systemLayoutSizeFittingSize:CGSizeMake(contentWidth, UILayoutFittingCompressedSize.height)
                                          withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height;
    marketingContentHeight += 24;
    CGFloat availableHeight = self.view.bounds.size.height - self.view.safeAreaInsets.top - self.view.safeAreaInsets.bottom;
    if (!columns)
        availableHeight -= MIN(140, availableHeight * 0.35);
    purchaseHeight = MIN(purchaseHeight, MAX(0, availableHeight));
    if (fabs(_purchaseHeight.constant - purchaseHeight) > 0.5)
        _purchaseHeight.constant = purchaseHeight;
    if (!columns)
    {
        CGFloat bodyHeight = self.view.bounds.size.height - self.view.safeAreaInsets.top - self.view.safeAreaInsets.bottom;
        CGFloat marketingHeight = MIN(marketingContentHeight, MAX(0, bodyHeight - purchaseHeight - _body.spacing));
        if (fabs(_marketingContentHeight.constant - marketingHeight) > 0.5)
            _marketingContentHeight.constant = marketingHeight;
    }
    CGFloat bodyHeight = columns ? MAX(marketingContentHeight, purchaseContentHeight) : marketingContentHeight + purchaseContentHeight;
    if (!columns && _product)
        bodyHeight += _body.spacing;
    CGFloat sheetHeight = ceil(bodyHeight + self.view.safeAreaInsets.top);
    if (fabs(_contentSheetHeight - sheetHeight) > 0.5)
    {
        _contentSheetHeight = sheetHeight;
        if (@available(iOS 16.0, *))
            [self.navigationController.sheetPresentationController invalidateDetents];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];
    [self setNeedsStatusBarAppearanceUpdate];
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
    [_pricesContainer addSubview:_purchaseRow];
    [self updatePurchaseProduct:products[_selectedIndex]];
}

- (void)updatePurchaseProduct:(OAProduct *)product
{
    [_purchaseRow updateInfo:product selectedFeature:nil selected:NO];
    _cancellationLabel.hidden = ![product isKindOfClass:OASubscription.class];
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
        [self updatePurchaseProduct:subscription];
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
    _discountBadge.text = _discount;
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
    if (_product)
    {
        OAChoosePlanViewController *controller = [[OAChoosePlanViewController alloc] initWithProduct:_product type:EOAChooseSubscription];
        [self presentPlanController:controller];
        return;
    }
    void (^action)(void) = self.onOpen;
    [self dismissViewControllerAnimated:YES completion:action];
}

- (void)openFeature:(UITapGestureRecognizer *)recognizer
{
    NSUInteger index = recognizer.view.tag;
    if (index >= _features.count)
        return;
    OAChoosePlanViewController *controller = [[OAChoosePlanViewController alloc] initWithFeature:_features[index]];
    [self presentPlanController:controller];
}

- (void)presentPlanController:(OAChoosePlanViewController *)controller
{
    controller.showsCloseButton = YES;
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:controller];
    navigation.navigationBarHidden = YES;
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
