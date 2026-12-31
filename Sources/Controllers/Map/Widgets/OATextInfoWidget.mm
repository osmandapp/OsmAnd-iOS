//
//  OATextInfoWidget.m
//  OsmAnd
//
//  Created by Alexey Kulish on 30/09/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OATextInfoWidget.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAUtilities.h"
#import "OAColors.h"
#import "OAAppSettings.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"
#import "OASegmentTableViewCell.h"

static const CGFloat imageSide = 30.0;
static const CGFloat minTextWidth = 64.0;
static const CGFloat fullTextWidth = 90.0;
static const CGFloat minWidgetHeight = 34.0;
static const CGFloat unitOrEmptyLabelSmallModeWidth = 130;
static const CGFloat simpleLayoutNameUnitHeight = 13;
static const CGFloat simpleLayoutHorizontalPadding = 16;
static const CGFloat simpleLayoutValueUnitSpacing = 3;
static const UILayoutPriority preferredContentWidthPriority = UILayoutPriorityRequired - 1;
static const UILayoutPriority preferredSpacingPriority = UILayoutPriorityRequired - 2;
static const UILayoutPriority contentSpacingPriority = UILayoutPriorityDefaultHigh - 1;

static NSString * _Nonnull const kShowIconPref = @"simple_widget_show_icon";
NSString * const kSizeStylePref = @"simple_widget_size";

@implementation OATextInfoWidget
{
    NSString *_contentTitle;
    UIColor *_contentTitleColor;
    NSString *_text;
    NSString *_subtext;
    BOOL _explicitlyVisible;
    
    NSString *_icon;
    BOOL _isNight;
    
    UIButton *_shadowButton;
    
    UIFont *_largeFont;
    UIFont *_largeBoldFont;
    UIFont *_smallFont;
    UIFont *_smallBoldFont;

    BOOL _metricSystemDepended;
    BOOL _altitudeMetricDepended;
    BOOL _angularUnitsDepended;
    int _cachedMetricSystem;
    int _cachedAltitudeMetric;
    int _cachedAngularUnits;
    NSLayoutConstraint *_leadingTextAnchor;
    NSString *_customId;
    OACommonBoolean *_showIconPref;
    OAApplicationMode *_appMode;
    NSLayoutConstraint *_unitOrEmptyLabelWidthConstraint;
    NSLayoutConstraint *_unitOrEmptyLabelWidthSmallModeConstraint;
    UIStackView *_contentStackViewSimpleWidget;
    UIStackView *_contentUnitStackViewSimpleWidget;
    UIView *_iconValueSpacingView;
    UIView *_valuePlaceholderSpacingView;
    NSLayoutConstraint *_iconValueSpacingConstraint;
    NSLayoutConstraint *_valuePlaceholderSpacingConstraint;
    NSLayoutConstraint *_placeholderWidthConstraint;
    NSLayoutConstraint *_verticalStackViewSimpleWidgetLeadingConstraint;
    NSLayoutConstraint *_verticalStackViewSimpleWidgetTopConstraint;
    NSLayoutConstraint *_verticalStackViewSimpleWidgetBottomConstraint;
    UIColor *_iconColor;
}

- (instancetype) init
{
    self = [super init];

    if (self)
    {
        self.frame = CGRectMake(0, 0, kTextInfoWidgetWidth, kTextInfoWidgetHeight);
        [self initSeparatorsView];
    }
    return self;
}

- (instancetype) initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self)
    {
        self.frame = CGRectMake(0, 0, kTextInfoWidgetWidth, kTextInfoWidgetHeight);
        [self initSeparatorsView];
        [self commonInit];
    }
    
    return self;
}

- (NSDictionary<NSAttributedStringKey, id> *)getAttributes:(CGFloat)lineHeight
                                                      label:(UILabel *)label
                                           fontMetrics:(UIFontMetrics *)fontMetrics
{
    NSMutableParagraphStyle *paragraphStyle = [NSMutableParagraphStyle new];
    
    CGFloat scaledLineHeight = fontMetrics ? [fontMetrics scaledValueForValue:lineHeight] : lineHeight;
    if (scaledLineHeight < lineHeight)
    {
        scaledLineHeight = lineHeight;
    }
    paragraphStyle.minimumLineHeight = scaledLineHeight;
    paragraphStyle.maximumLineHeight = scaledLineHeight;
    
    CGFloat baselineOffset = (scaledLineHeight - label.font.lineHeight) / 4;
    
    if (label.minimumScaleFactor < 1)
    {
        CGFloat actualScaleFactor = [label actualScaleFactor];
        if (actualScaleFactor < 1)
        {
            CGFloat fontLineHeight = label.font.lineHeight * actualScaleFactor;
            baselineOffset = (scaledLineHeight - fontLineHeight) / 2;
        }
    }

    NSMutableDictionary<NSAttributedStringKey, id> *dic = [NSMutableDictionary dictionary];
    dic[NSParagraphStyleAttributeName] = paragraphStyle;
    dic[NSKernAttributeName] = @0;
    dic[NSBaselineOffsetAttributeName] = @(baselineOffset);
    if (label.font)
        dic[NSFontAttributeName] = label.font;
    return dic;
}

- (void)updateVerticalStackImageTitleSubtitleLayout
{
    NSArray *viewsToRemove = [self subviews];
    for (UIView *v in viewsToRemove) {
        [v removeFromSuperview];
    }
    [self initSeparatorsView];
    [self showBottomSeparator:NO];
    [self updatesSeparatorsColor:[SeparatorAppearance mapOverlaySeparatorColor]];

    UIStackView *verticalStackView = [UIStackView new];
    verticalStackView.translatesAutoresizingMaskIntoConstraints = NO;
    verticalStackView.axis = UILayoutConstraintAxisVertical;
    verticalStackView.alignment = UIStackViewAlignmentFill;
    verticalStackView.spacing = 7;
    verticalStackView.distribution = UIStackViewDistributionEqualSpacing;
    [self addSubview:verticalStackView];
    
    [NSLayoutConstraint activateConstraints:@[
        [verticalStackView.topAnchor constraintEqualToAnchor:self.topAnchor constant:9],
        [verticalStackView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:3],
        [verticalStackView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-3],
    ]];
    _imageView = [UIImageView new];
    _imageView.contentMode = UIViewContentModeScaleAspectFit;
    UIImage *image = [UIImage imageNamed:_icon];
    [self setImage:image];
    _imageView.translatesAutoresizingMaskIntoConstraints = NO;
    [verticalStackView addArrangedSubview:_imageView];
    
    UIStackView *verticalNameUnitStackView = [UIStackView new];
    verticalNameUnitStackView.translatesAutoresizingMaskIntoConstraints = NO;
    verticalNameUnitStackView.axis = UILayoutConstraintAxisVertical;
    verticalNameUnitStackView.alignment = UIStackViewAlignmentFill;
    verticalNameUnitStackView.spacing = 7;
    verticalNameUnitStackView.distribution = UIStackViewDistributionEqualSpacing;
    [verticalStackView addArrangedSubview:verticalNameUnitStackView];
    
    self.valueLabel = [[OutlineLabel alloc] init];
    self.valueLabel.text = @"-";
    self.valueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.valueLabel.textAlignment = NSTextAlignmentCenter;
    self.valueLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle3];
    self.valueLabel.textColor = [UIColor colorNamed:ACColorNameTextColorPrimary];
    [verticalNameUnitStackView addArrangedSubview:self.valueLabel];
    
    [NSLayoutConstraint activateConstraints:@[
        [self.valueLabel.heightAnchor constraintEqualToConstant:24],
    ]];
    
    self.unitLabel = [[OutlineLabel alloc] init];
    self.unitLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.unitLabel.textAlignment = NSTextAlignmentCenter;
    self.unitLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption2];
    self.unitLabel.textColor = [UIColor colorNamed:ACColorNameTextColorSecondary];
    [verticalNameUnitStackView addArrangedSubview:self.unitLabel];
    
    [NSLayoutConstraint activateConstraints:@[
        [self.unitLabel.heightAnchor constraintEqualToConstant:13]
    ]];
    
    [NSLayoutConstraint activateConstraints:@[
        [_imageView.heightAnchor constraintEqualToConstant:imageSide]
    ]];
}

- (void)updateSimpleLayout
{
    if (![self isEnabledTextInfoComponents])
        return;
    
    NSArray *viewsToRemove = [self subviews];
    for (UIView *v in viewsToRemove)
    {
        [v removeFromSuperview];
    }
    [self initSeparatorsView];
    
    UIStackView *verticalStackView = [UIStackView new];
    verticalStackView.translatesAutoresizingMaskIntoConstraints = NO;
    verticalStackView.axis = UILayoutConstraintAxisVertical;
    verticalStackView.alignment = UIStackViewAlignmentFill;
    switch (self.widgetSizeStyle)
    {
        case EOAWidgetSizeStyleLarge:
            verticalStackView.spacing = 4;
            break;
        case EOAWidgetSizeStyleMedium:
            verticalStackView.spacing = 2;
            break;
        default:
            break;
    }
   
    verticalStackView.distribution = UIStackViewDistributionEqualSpacing;
    [self addSubview:verticalStackView];
    
    // Keep the usual padding when possible, but never force content outside a narrow widget.
    _verticalStackViewSimpleWidgetLeadingConstraint = [verticalStackView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:simpleLayoutHorizontalPadding];
    _verticalStackViewSimpleWidgetLeadingConstraint.priority = preferredSpacingPriority;
    [NSLayoutConstraint activateConstraints:@[
        _verticalStackViewSimpleWidgetLeadingConstraint,
        [verticalStackView.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [verticalStackView.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor],
        [verticalStackView.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor]
    ]];
    _verticalStackViewSimpleWidgetTopConstraint = [verticalStackView.topAnchor constraintEqualToAnchor:self.topAnchor constant:0];
    _verticalStackViewSimpleWidgetTopConstraint.active = YES;
    
    _verticalStackViewSimpleWidgetBottomConstraint = [verticalStackView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:0];
    _verticalStackViewSimpleWidgetBottomConstraint.active = YES;
    
    // Create the topNameUnitStackView
    self.topNameUnitStackView = [UIStackView new];
    self.topNameUnitStackView.translatesAutoresizingMaskIntoConstraints = NO;
    self.topNameUnitStackView.axis = UILayoutConstraintAxisHorizontal;
    self.topNameUnitStackView.alignment = UIStackViewAlignmentFill;
    self.topNameUnitStackView.distribution = UIStackViewDistributionEqualSpacing;
    [verticalStackView addArrangedSubview:self.topNameUnitStackView];

    self.topNameUnitStackView.hidden = self.widgetSizeStyle == EOAWidgetSizeStyleSmall;
    
    auto nameView = [UIView new];
    nameView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.topNameUnitStackView addArrangedSubview:nameView];
    [NSLayoutConstraint activateConstraints:@[
        [nameView.heightAnchor constraintEqualToConstant:simpleLayoutNameUnitHeight],
        [nameView.widthAnchor constraintGreaterThanOrEqualToConstant:0]
    ]];
    
    // Create the name label ("SPEED")
    self.nameLabel = [[OutlineLabel alloc] init];
    self.nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.nameLabel.allowsDefaultTighteningForTruncation = YES;
    self.nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.nameLabel.font = [UIFont scaledSystemFontOfSize:[OAWidgetSizeStyleObjWrapper
                                                          getLabelFontSizeForType:self.widgetSizeStyle] weight:UIFontWeightMedium];
    [nameView addSubview:self.nameLabel];
    
    [NSLayoutConstraint activateConstraints:@[
        [self.nameLabel.topAnchor constraintEqualToAnchor:nameView.topAnchor],
        [self.nameLabel.leadingAnchor constraintEqualToAnchor:nameView.leadingAnchor],
        [self.nameLabel.trailingAnchor constraintEqualToAnchor:nameView.trailingAnchor],
        [self.nameLabel.bottomAnchor constraintEqualToAnchor:nameView.bottomAnchor]
    ]];
    
    self.unitView = [UIView new];
    self.unitView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.topNameUnitStackView addArrangedSubview:self.unitView];
    NSLayoutConstraint *preferredUnitWidthConstraint = [self.unitView.widthAnchor constraintGreaterThanOrEqualToConstant:15];
    preferredUnitWidthConstraint.priority = preferredContentWidthPriority;
    [NSLayoutConstraint activateConstraints:@[
        preferredUnitWidthConstraint,
        [self.unitView.heightAnchor constraintGreaterThanOrEqualToConstant:simpleLayoutNameUnitHeight],
        [self.unitView.widthAnchor constraintGreaterThanOrEqualToConstant:0]
    ]];
    self.unitView.hidden = _subtext.length == 0;
    
    // Create the unit label ("KM/H")
    self.unitLabel = [[OutlineLabel alloc] init];
    self.unitLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.unitLabel.font = [UIFont scaledSystemFontOfSize:[OAWidgetSizeStyleObjWrapper getUnitsFontSizeForType:self.widgetSizeStyle] weight:UIFontWeightMedium];
    [self.unitLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
    self.unitLabel.textColor = [UIColor colorNamed:ACColorNameWidgetUnitsColor];
    [self.unitView addSubview:self.unitLabel];
    
    [NSLayoutConstraint activateConstraints:@[
        [self.unitLabel.topAnchor constraintEqualToAnchor:self.unitView.topAnchor],
        [self.unitLabel.leadingAnchor constraintEqualToAnchor:self.unitView.leadingAnchor],
        [self.unitLabel.trailingAnchor constraintEqualToAnchor:self.unitView.trailingAnchor],
        [self.unitLabel.bottomAnchor constraintEqualToAnchor:self.unitView.bottomAnchor],
    ]];
    
    // Create the _contentStackViewSimpleWidget
    _contentStackViewSimpleWidget = [UIStackView new];
    _contentStackViewSimpleWidget.translatesAutoresizingMaskIntoConstraints = NO;
    _contentStackViewSimpleWidget.axis = UILayoutConstraintAxisHorizontal;
    _contentStackViewSimpleWidget.alignment = UIStackViewAlignmentFill;
    _contentStackViewSimpleWidget.distribution = UIStackViewDistributionFill;
    [verticalStackView addArrangedSubview:_contentStackViewSimpleWidget];
    
    self.iconWidgetView = [UIView new];
    self.iconWidgetView.translatesAutoresizingMaskIntoConstraints = NO;
    [_contentStackViewSimpleWidget addArrangedSubview:self.iconWidgetView];
    NSLayoutConstraint *preferredIconWidthConstraint = [self.iconWidgetView.widthAnchor constraintEqualToConstant:imageSide];
    preferredIconWidthConstraint.priority = preferredContentWidthPriority;
    [NSLayoutConstraint activateConstraints:@[
        preferredIconWidthConstraint,
        [self.iconWidgetView.heightAnchor constraintGreaterThanOrEqualToConstant:imageSide],
        [self.iconWidgetView.widthAnchor constraintLessThanOrEqualToConstant:imageSide],
        [self.iconWidgetView.widthAnchor constraintGreaterThanOrEqualToConstant:0]
    ]];

    // UIStackView.spacing is required. Spacer views let these gaps shrink before the text or icon.
    _iconValueSpacingView = [UIView new];
    _iconValueSpacingView.translatesAutoresizingMaskIntoConstraints = NO;
    [_contentStackViewSimpleWidget addArrangedSubview:_iconValueSpacingView];
    _iconValueSpacingConstraint = [_iconValueSpacingView.widthAnchor constraintEqualToConstant:0];
    _iconValueSpacingConstraint.priority = contentSpacingPriority;
    [NSLayoutConstraint activateConstraints:@[
        _iconValueSpacingConstraint,
        [_iconValueSpacingView.widthAnchor constraintGreaterThanOrEqualToConstant:0]
    ]];
    
    _imageView = [UIImageView new];
    _imageView.overrideUserInterfaceStyle = _isNight ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    UIImage *image = [UIImage imageNamed:_icon];
    if (_iconColor) {
        [self setImage:[image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        [_imageView setTintColor:_iconColor];
        _iconColor = nil;
    } else {
        [self setImage:image];
    }
    _imageView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.iconWidgetView addSubview:_imageView];
    [NSLayoutConstraint activateConstraints:@[
        [_imageView.heightAnchor constraintEqualToAnchor:_imageView.widthAnchor],
        [_imageView.widthAnchor constraintEqualToAnchor:self.iconWidgetView.widthAnchor],
        [_imageView.centerXAnchor constraintEqualToAnchor:self.iconWidgetView.centerXAnchor],
        [_imageView.centerYAnchor constraintEqualToAnchor:self.iconWidgetView.centerYAnchor]
    ]];
    
    auto valueUnitOrEmptyView = [UIView new];
    valueUnitOrEmptyView.translatesAutoresizingMaskIntoConstraints = NO;
    [_contentStackViewSimpleWidget addArrangedSubview:valueUnitOrEmptyView];
    
    // Create the unit label ("150")
    self.valueLabel = [[OutlineLabel alloc] init];
    self.valueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.valueLabel.adjustsFontSizeToFitWidth = YES;
    self.valueLabel.minimumScaleFactor = 0.3;
    self.valueLabel.textColor = [UIColor colorNamed:ACColorNameWidgetValueColor];
    [valueUnitOrEmptyView addSubview:self.valueLabel];
    
    _contentUnitStackViewSimpleWidget = [UIStackView new];
    _contentUnitStackViewSimpleWidget.translatesAutoresizingMaskIntoConstraints = NO;
    _contentUnitStackViewSimpleWidget.axis = UILayoutConstraintAxisVertical;
    _contentUnitStackViewSimpleWidget.alignment = UIStackViewAlignmentFill;
    _contentUnitStackViewSimpleWidget.spacing = 2;
    _contentUnitStackViewSimpleWidget.distribution = UIStackViewDistributionEqualSpacing;
    [valueUnitOrEmptyView addSubview:_contentUnitStackViewSimpleWidget];
    
    self.titleOrEmptyLabel = [[OutlineLabel alloc] init];
    self.titleOrEmptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.titleOrEmptyLabel.allowsDefaultTighteningForTruncation = YES;
    self.titleOrEmptyLabel.textColor = [UIColor colorNamed:ACColorNameWidgetUnitsColor];
    self.titleOrEmptyLabel.textAlignment = NSTextAlignmentRight;
    [_contentUnitStackViewSimpleWidget addArrangedSubview:self.titleOrEmptyLabel];
    
    // Create the unitOrEmptyLabel ("KM/H")
    self.unitOrEmptyLabel = [[OutlineLabel alloc] init];
    self.unitOrEmptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.unitOrEmptyLabel.allowsDefaultTighteningForTruncation = YES;
    self.unitOrEmptyLabel.textColor = [UIColor colorNamed:ACColorNameWidgetUnitsColor];
    self.unitOrEmptyLabel.textAlignment = NSTextAlignmentRight;
    [_contentUnitStackViewSimpleWidget addArrangedSubview:self.unitOrEmptyLabel];
    
    [NSLayoutConstraint activateConstraints:@[
        [valueUnitOrEmptyView.widthAnchor constraintGreaterThanOrEqualToConstant:0],
        [self.valueLabel.topAnchor constraintEqualToAnchor:valueUnitOrEmptyView.topAnchor],
        [self.valueLabel.leadingAnchor constraintEqualToAnchor:valueUnitOrEmptyView.leadingAnchor],
        [self.valueLabel.bottomAnchor constraintEqualToAnchor:valueUnitOrEmptyView.bottomAnchor],
        [self.valueLabel.widthAnchor constraintGreaterThanOrEqualToConstant:0],
        [self.valueLabel.heightAnchor constraintGreaterThanOrEqualToConstant:26]
    ]];

    NSLayoutConstraint *preferredUnitSpacingConstraint = [_contentUnitStackViewSimpleWidget.leadingAnchor constraintEqualToAnchor:self.valueLabel.trailingAnchor constant:simpleLayoutValueUnitSpacing];
    preferredUnitSpacingConstraint.priority = contentSpacingPriority;
    
    [NSLayoutConstraint activateConstraints:@[
        preferredUnitSpacingConstraint,
        [_contentUnitStackViewSimpleWidget.centerYAnchor constraintEqualToAnchor:valueUnitOrEmptyView.centerYAnchor],
        [_contentUnitStackViewSimpleWidget.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.valueLabel.trailingAnchor],
        [_contentUnitStackViewSimpleWidget.trailingAnchor constraintEqualToAnchor:valueUnitOrEmptyView.trailingAnchor],
        [_contentUnitStackViewSimpleWidget.widthAnchor constraintGreaterThanOrEqualToConstant:0]
    ]];
    _unitOrEmptyLabelWidthConstraint = [_contentUnitStackViewSimpleWidget.widthAnchor constraintGreaterThanOrEqualToConstant:15];
    _unitOrEmptyLabelWidthConstraint.priority = preferredContentWidthPriority;
    _unitOrEmptyLabelWidthConstraint.active = YES;
    
    _unitOrEmptyLabelWidthSmallModeConstraint = [_contentUnitStackViewSimpleWidget.widthAnchor constraintEqualToConstant:unitOrEmptyLabelSmallModeWidth];
    // In narrow full rows, shrink the title/unit column before changing the usual insets.
    _unitOrEmptyLabelWidthSmallModeConstraint.priority = preferredSpacingPriority - 1;
    _unitOrEmptyLabelWidthSmallModeConstraint.active = NO;

    _valuePlaceholderSpacingView = [UIView new];
    _valuePlaceholderSpacingView.translatesAutoresizingMaskIntoConstraints = NO;
    [_contentStackViewSimpleWidget addArrangedSubview:_valuePlaceholderSpacingView];
    _valuePlaceholderSpacingConstraint = [_valuePlaceholderSpacingView.widthAnchor constraintEqualToConstant:0];
    _valuePlaceholderSpacingConstraint.priority = contentSpacingPriority;
    [NSLayoutConstraint activateConstraints:@[
        _valuePlaceholderSpacingConstraint,
        [_valuePlaceholderSpacingView.widthAnchor constraintGreaterThanOrEqualToConstant:0]
    ]];
    
    self.emptyViewRightPlaceholderFullRow = [UIView new];
    self.emptyViewRightPlaceholderFullRow.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyViewRightPlaceholderFullRow.hidden = YES;
    [_contentStackViewSimpleWidget addArrangedSubview:self.emptyViewRightPlaceholderFullRow];
    
    _placeholderWidthConstraint = [self.emptyViewRightPlaceholderFullRow.widthAnchor constraintEqualToAnchor:_imageView.widthAnchor];
    [NSLayoutConstraint activateConstraints:@[
        [self.emptyViewRightPlaceholderFullRow.widthAnchor constraintGreaterThanOrEqualToConstant:0],
        [self.emptyViewRightPlaceholderFullRow.heightAnchor constraintGreaterThanOrEqualToConstant:imageSide]
    ]];

    _shadowButton = [[UIButton alloc] initWithFrame:CGRectZero];
    _shadowButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_shadowButton addTarget:self action:@selector(onWidgetClicked:) forControlEvents:UIControlEventTouchUpInside];
    [self configureShadowButtonMenu];
    [self addSubview:_shadowButton];
    
    [NSLayoutConstraint activateConstraints:@[
        [_shadowButton.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_shadowButton.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_shadowButton.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_shadowButton.bottomAnchor constraintEqualToAnchor:self.bottomAnchor]
    ]];
    
    _metricSystemDepended = NO;
    _altitudeMetricDepended = NO;
    _angularUnitsDepended = NO;
    _cachedAltitudeMetric = -1;
    _cachedMetricSystem = -1;
    _cachedAngularUnits = -1;
    
    [self refreshLabel];
}

- (void)commonLayout
{
    [NSLayoutConstraint activateConstraints:@[
        [_imageView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:3],
        [_imageView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_imageView.heightAnchor constraintEqualToConstant:imageSide],
        [_imageView.widthAnchor constraintEqualToConstant:imageSide]
    ]];

    [NSLayoutConstraint activateConstraints:@[
        [_textView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-6],
        [_textView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-10]
    ]];
    self.topTextAnchor = [_textView.topAnchor constraintEqualToAnchor:self.topAnchor constant:5];
    self.topTextAnchor.active = YES;
    
    _leadingTextAnchor = [_textView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:3];
    _leadingTextAnchor.active = YES;
    
    _largeFont = [UIFont scaledSystemFontOfSize:21 weight:UIFontWeightSemibold];
    _largeBoldFont = [UIFont scaledSystemFontOfSize:21 weight:UIFontWeightBold];
    _primaryFont = _largeFont;
    _primaryColor = [UIColor blackColor];
    _smallFont = [UIFont scaledSystemFontOfSize:14 weight:UIFontWeightSemibold];
    _smallBoldFont = [UIFont scaledSystemFontOfSize:14 weight:UIFontWeightBold];
    _unitsFont = _smallFont;
    _unitsColor = [UIColor grayColor];
    _primaryOutlineColor = nil;
    _unitsShadowColor = nil;
    _textOutlineWidth = 0;
    
    _text = @"";
    _subtext = @"";
    _textView.textAlignment = NSTextAlignmentNatural;
}

- (void)commonInit
{
    if (![self isEnabledTextInfoComponents])
        return;
    
    _textView = [[OutlineLabel alloc] init];
    _textView.adjustsFontForContentSizeCategory = YES;
    _textView.translatesAutoresizingMaskIntoConstraints = NO;
    _imageView = [UIImageView new];
    _imageView.translatesAutoresizingMaskIntoConstraints = NO;
    
    [self addSubview:_textView];
    [self addSubview:_imageView];
    
    [self commonLayout];
    _shadowButton = [[UIButton alloc] initWithFrame:self.frame];
    _shadowButton.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_shadowButton addTarget:self action:@selector(onWidgetClicked:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_shadowButton];
    
    _metricSystemDepended = NO;
    _altitudeMetricDepended = NO;
    _angularUnitsDepended = NO;
    _cachedMetricSystem = -1;
    _cachedAltitudeMetric = -1;
    _cachedAngularUnits = -1;
}

- (BOOL)isTextInfo
{
    return YES;
}

- (void)onWidgetClicked:(id)sender
{
    if (self.onClickFunction)
        self.onClickFunction(self);
    
    if (self.delegate)
        [self.delegate widgetClicked:self];
}

- (void)setImage:(UIImage *)image
{
    [_imageView setImage:image];
}

- (void)setImage:(UIImage *)image withColor:(UIColor *)color
{
    [self setImage:image];
    _imageView.tintColor = color;
}

- (void)setImage:(UIImage *)image withColor:(UIColor *)color iconName:(NSString *)iconName
{
    _icon = iconName;
    _iconColor = color;
    [self setImage:image withColor:color];
}

- (void)setImageHidden:(BOOL)hidden
{
    _imageView.hidden = _panelIconVisibilityOverride
        ? !_panelIconVisibilityOverride.boolValue
        : hidden;
}

- (void)setPanelIconVisibilityOverride:(NSNumber *)panelIconVisibilityOverride
{
    _panelIconVisibilityOverride = panelIconVisibilityOverride;
    if (!_imageView)
        return;

    if (panelIconVisibilityOverride)
        _imageView.hidden = !panelIconVisibilityOverride.boolValue;
    else if (_appMode && _showIconPref)
        _imageView.hidden = ![_showIconPref get:_appMode];
}

- (BOOL)setIconForWidgetType:(OAWidgetType *)widgetType
{
    return [self setIcon:widgetType.iconName];
}

- (BOOL)setIcon:(NSString *)widgetIcon
{
    if (![_icon isEqualToString:widgetIcon])
    {
        _icon = widgetIcon;
        [self setImage:[UIImage imageNamed:_icon]];
        return YES;
    }
    else
    {
        return NO;
    }
}

- (BOOL) isNight
{
    return _isNight;
}

- (NSString *) getIconName
{
    return _icon;
}

- (NSString *) combine:(NSString *)text subtext:(NSString *)subtext
{
    if (text.length == 0)
        return subtext;
    else if (subtext.length == 0)
        return text;
    
    return [NSString stringWithFormat:@"%@ %@", text, subtext];
}

- (void) setContentDescription:(NSString *)text
{
    //view.setContentDescription(combine(contentTitle, text));
}

- (void) setContentTitle:(NSString *)text
{
    _contentTitle = text;
    [self setContentDescription:_textView.text];
    _shadowButton.accessibilityLabel = _contentTitle;
    _shadowButton.accessibilityValue = [self combine:_text subtext:_subtext];
}

- (void) setText:(NSString *)text subtext:(NSString *)subtext
{
    [self setTextNoUpdateVisibility:text subtext:subtext];
    [self updateVisibility:text != nil];
}

- (void) setTextNoUpdateVisibility:(NSString *)text subtext:(NSString *)subtext
{
    if (NSStringsEqual(_text, text) && NSStringsEqual(_subtext, subtext))
        return;
    if (text.length == 0 && subtext.length == 0)
    {
        if (self.isSimpleLayout) {
            self.valueLabel.text = nil;
        }
        else
        {
            _textView.text = @"";
        }
       
        _text = @"";
        _subtext = @"";
        _shadowButton.accessibilityValue = nil;
    }
    else
    {
        _text = text;
        _subtext = subtext;
        [self refreshLabel];
    }
}

- (void)configureVerticalStackImageTitleSubtitleLayout
{
    self.valueLabel.text = _text;
    [self resetOutlineForLabel:self.valueLabel];
    self.unitLabel.text = _subtext;
    [self resetOutlineForLabel:self.unitLabel];
    [self updatesSeparatorsColor:[SeparatorAppearance mapOverlaySeparatorColor]];
}

- (BOOL)shouldCenterValueInFullRow
{
    if (!self.isFullRow || self.widgetSizeStyle != EOAWidgetSizeStyleSmall)
        return self.isFullRow;

    // Small full rows reserve matching columns on either side of the value, even without an icon.
    // Use a stable text width so changing numbers cannot switch the layout at the same widget width.
    CGFloat minimumValueWidth = ceil([[UIFontMetrics defaultMetrics] scaledValueForValue:minTextWidth]);
    CGFloat minimumCenteredValueLayoutWidth = 2 * (simpleLayoutHorizontalPadding + unitOrEmptyLabelSmallModeWidth)
        + [OAWidgetSizeStyleObjWrapper getPaddingBetweenIconAndValueWithType:self.widgetSizeStyle]
        + simpleLayoutValueUnitSpacing + minimumValueWidth;
    return CGRectGetWidth(self.bounds) >= minimumCenteredValueLayoutWidth;
}

- (void)layoutSubviews
{
    // The final width can arrive after configureSimpleLayout, including on rotation/window resizing.
    if (self.isSimpleLayout && [self isEnabledTextInfoComponents]
        && self.widgetSizeStyle == EOAWidgetSizeStyleSmall
        && _unitOrEmptyLabelWidthSmallModeConstraint
        && _unitOrEmptyLabelWidthSmallModeConstraint.active != [self shouldCenterValueInFullRow])
    {
        [self configureSimpleLayout];
    }
    [super layoutSubviews];
}

- (void)configureSimpleLayout
{
    CGFloat labelFontSize = [OAWidgetSizeStyleObjWrapper getLabelFontSizeForType:self.widgetSizeStyle];
    CGFloat valueFontSize = [OAWidgetSizeStyleObjWrapper getValueFontSizeForType:self.widgetSizeStyle];
    CGFloat unitsFontSize = [OAWidgetSizeStyleObjWrapper getUnitsFontSizeForType:self.widgetSizeStyle];
    CGFloat paddingBetweenIconAndValue = [OAWidgetSizeStyleObjWrapper getPaddingBetweenIconAndValueWithType:self.widgetSizeStyle];

    self.nameLabel.font = [UIFont scaledSystemFontOfSize:labelFontSize weight:UIFontWeightMedium];
    self.nameLabel.textColor = _contentTitleColor;

    self.valueLabel.font = [UIFont scaledSystemFontOfSize:valueFontSize weight:UIFontWeightSemibold];
    self.valueLabel.textColor = _primaryColor;
    self.valueLabel.text = _text;
    [self applyOutlineIfNeededToLabel:self.valueLabel];

    BOOL centerValueInFullRow = [self shouldCenterValueInFullRow];
    BOOL isSmallInlineLayout = self.widgetSizeStyle == EOAWidgetSizeStyleSmall && !centerValueInFullRow;
    // Without the balancing columns, preserve the value before titles and horizontal padding.
    [self.valueLabel setContentCompressionResistancePriority:isSmallInlineLayout ? UILayoutPriorityDefaultHigh + 1 : UILayoutPriorityDefaultHigh
                                                    forAxis:UILayoutConstraintAxisHorizontal];
    _verticalStackViewSimpleWidgetLeadingConstraint.priority = isSmallInlineLayout ? contentSpacingPriority : preferredSpacingPriority;

    self.unitLabel.font = [UIFont scaledSystemFontOfSize:unitsFontSize weight:UIFontWeightMedium];
    self.unitLabel.textColor = _unitsColor;

    self.unitOrEmptyLabel.font = [UIFont scaledSystemFontOfSize:unitsFontSize weight:UIFontWeightMedium];
    self.unitOrEmptyLabel.textColor = _unitsColor;

    self.titleOrEmptyLabel.font = [UIFont scaledSystemFontOfSize:unitsFontSize weight:UIFontWeightMedium];
    self.titleOrEmptyLabel.textColor = _unitsColor;
    
    self.nameLabel.text = [_contentTitle upperCase];
    [self applyOutlineIfNeededToLabel:self.nameLabel];
    self.topNameUnitStackView.hidden = self.widgetSizeStyle == EOAWidgetSizeStyleSmall;

    _verticalStackViewSimpleWidgetTopConstraint.constant = [OAWidgetSizeStyleObjWrapper getTopPaddingWithType:self.widgetSizeStyle];
    _verticalStackViewSimpleWidgetBottomConstraint.constant = -([OAWidgetSizeStyleObjWrapper getBottomPaddingWithType:self.widgetSizeStyle]);

    BOOL isVisibleIcon = false;
    if (_appMode && _showIconPref)
    {
        isVisibleIcon = _panelIconVisibilityOverride
            ? _panelIconVisibilityOverride.boolValue
            : [_showIconPref get:_appMode];
        _imageView.hidden = !isVisibleIcon;
        
        if (centerValueInFullRow && self.widgetSizeStyle == EOAWidgetSizeStyleSmall)
            self.iconWidgetView.hidden = NO;
        else
            self.iconWidgetView.hidden = !isVisibleIcon;
    }
    _shadowButton.accessibilityValue = [self combine:_text subtext:_subtext];
    if (_subtext.length == 0)
    {
        self.unitView.hidden = YES;
        self.titleOrEmptyLabel.text = self.widgetSizeStyle == EOAWidgetSizeStyleSmall
        ? [_contentTitle upperCase]
        :  @"";
        self.unitOrEmptyLabel.text = @"";
        _unitOrEmptyLabelWidthConstraint.constant = 0;
    }
    else
    {
        _unitOrEmptyLabelWidthConstraint.constant = (centerValueInFullRow || self.widgetSizeStyle != EOAWidgetSizeStyleSmall) ? 0 : 20;
        if (self.widgetSizeStyle == EOAWidgetSizeStyleSmall)
        {
            self.unitView.hidden = YES;
            self.titleOrEmptyLabel.text = [_contentTitle upperCase];
            self.unitOrEmptyLabel.text = [_subtext upperCase];
        }
        else
        {
            self.titleOrEmptyLabel.text = @"";
            self.unitOrEmptyLabel.text = @"";
            self.unitView.hidden = NO;
            self.unitLabel.attributedText = [[NSMutableAttributedString alloc] initWithString:[_subtext upperCase] attributes:[self getAttributes:unitsFontSize label:self.unitLabel fontMetrics:[UIFontMetrics defaultMetrics]]];
            self.unitLabel.textAlignment = NSTextAlignmentRight;
            [self applyOutlineIfNeededToLabel:self.unitLabel];
        }
    }
    
    [self applyOutlineIfNeededToLabel:self.unitOrEmptyLabel];
    [self applyOutlineIfNeededToLabel:self.titleOrEmptyLabel];
    CGFloat contentSpacing = paddingBetweenIconAndValue;
    self.emptyViewRightPlaceholderFullRow.hidden = YES;
    if (centerValueInFullRow)
    {
        contentSpacing = 0;
        self.valueLabel.textAlignment = NSTextAlignmentCenter;
        if (self.widgetSizeStyle == EOAWidgetSizeStyleSmall)
        {
            contentSpacing = unitOrEmptyLabelSmallModeWidth - imageSide + paddingBetweenIconAndValue;
        } else {
            self.emptyViewRightPlaceholderFullRow.hidden = !isVisibleIcon;
        }
    }
    else
    {
        self.valueLabel.textAlignment = NSTextAlignmentNatural;
    }

    BOOL isSmallCenteredValueLayout = centerValueInFullRow && self.widgetSizeStyle == EOAWidgetSizeStyleSmall;
    _unitOrEmptyLabelWidthSmallModeConstraint.active = isSmallCenteredValueLayout;
    _unitOrEmptyLabelWidthConstraint.active = !isSmallCenteredValueLayout;
    _iconValueSpacingView.hidden = self.iconWidgetView.hidden;
    _valuePlaceholderSpacingView.hidden = self.emptyViewRightPlaceholderFullRow.hidden;
    _placeholderWidthConstraint.active = !self.emptyViewRightPlaceholderFullRow.hidden;
    _iconValueSpacingConstraint.constant = contentSpacing;
    _valuePlaceholderSpacingConstraint.constant = contentSpacing;
}

- (BOOL)isEnabledTextInfoComponents
{
    return true;
}

- (void)refreshLabel
{
    if (![self isEnabledTextInfoComponents])
        return;
    
    if (self.isSimpleLayout)
    {
        [self configureSimpleLayout];
    }
    else if (self.isVerticalStackImageTitleSubtitleLayout)
    {
        [self configureVerticalStackImageTitleSubtitleLayout];
    }
    else
    {
        NSMutableDictionary<NSAttributedStringKey, id> *attributes = [NSMutableDictionary dictionary];
        if (_imageView.hidden)
        {
            NSMutableParagraphStyle *paragraphStyle = [NSMutableParagraphStyle new];
            paragraphStyle.alignment = NSTextAlignmentCenter;
            attributes[NSParagraphStyleAttributeName] = paragraphStyle;
        }
        else
        {
            NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
            ps.firstLineHeadIndent = 2.0;
            ps.tailIndent = -2.0;
            attributes[NSParagraphStyleAttributeName] = ps;
        }
        NSMutableAttributedString *string = [[NSMutableAttributedString alloc] initWithString:[self combine:_text subtext:_subtext] attributes:attributes];

        NSRange valueRange = NSMakeRange(0, _text.length);
        NSRange unitRange = NSMakeRange(_text.length + 1, _subtext.length);
        
        if (valueRange.length > 0)
        {
            [string addAttribute:NSFontAttributeName value:_primaryFont range:valueRange];
            [string addAttribute:NSForegroundColorAttributeName value:_primaryColor range:valueRange];
        }
        if (unitRange.length > 0)
        {
            [string addAttribute:NSFontAttributeName value:_unitsFont range:unitRange];
            [string addAttribute:NSForegroundColorAttributeName value:_unitsColor range:unitRange];
        }
        
        if (_primaryOutlineColor && _textOutlineWidth > 0)
        {
            _textView.outlineColor = _primaryOutlineColor;
            _textView.outlineWidth = _textOutlineWidth;
        }
        else
        {
            _textView.outlineColor = nil;
            _textView.outlineWidth = 0.0;
        }
        
        _textView.attributedText = string;
        _shadowButton.accessibilityValue = string.string;
        
        if (!_shadowButton.menu)
        {
            [self configureShadowButtonMenu];
        }
    }
    [self refreshLayout];
}

- (void)refreshLayout
{
    if (self.delegate)
        [self.delegate widgetChanged:self];
}

- (void)configureShadowButtonMenu
{
    _shadowButton.menu = [self configureContextWidgetMenu];
}

- (void) addAccessibilityLabelsWithValue:(NSString *)value
{
    // override point
}

- (CGFloat) getWidgetHeight
{
    return self.frame.size.height;
}

- (void) adjustViewSize
{
    if (self.isSimpleLayout || self.isVerticalStackImageTitleSubtitleLayout)
        return;
    CGFloat leadingOffset = _imageView.hidden ? 3 : 39;
    _leadingTextAnchor.constant = leadingOffset;
    
    [_textView sizeToFit];
    
    CGRect tf = _textView.frame;
    
    CGFloat currentWidth = MAX(tf.size.width, _imageView.hidden ? fullTextWidth : minTextWidth);
    // TODO: need a more flexible solution for OAUtilities.isLandscapeIpadAware (topWidgetsViewWidthConstraint.constant)
    CGFloat widthLimit = [[OARootViewController instance].mapPanel hasTopWidget] ? 120 : [UIScreen mainScreen].bounds.size.width / 2 - 40;
    tf.size.width = currentWidth > widthLimit ? widthLimit : currentWidth;

    CGRect f = self.frame;
    f.size.width = leadingOffset + tf.size.width + 4 + 10;
    CGFloat topBottomOffset = 10;
    CGFloat height = tf.size.height + topBottomOffset;
    if (UIScreen.mainScreen.traitCollection.preferredContentSizeCategory <= UIContentSizeCategoryLarge) {
        f.size.height = minWidgetHeight;
    }
    else
    {
        f.size.height = height < minWidgetHeight ? minWidgetHeight : height;
    }
    
    self.frame = f;
}

- (BOOL) updateVisibility:(BOOL)visible
{
    if (visible == self.hidden)
    {
        self.hidden = !visible;
        if (self.delegate)
            [self.delegate widgetVisibilityChanged:self visible:visible];
        
        return YES;
    }
    return NO;
}

- (BOOL) isVisible
{
    return !self.hidden && self.superview;
}

- (BOOL) updateInfo
{
    if (self.updateInfoFunction)
        return self.updateInfoFunction();
    else
        return NO;
}

- (BOOL) isUpdateNeeded
{
    BOOL res = NO;
    
    if ([self isMetricSystemDepended])
    {
        int metricSystem = (int)[[OAAppSettings sharedManager].metricSystem get];
        res |= _cachedMetricSystem != metricSystem;
        _cachedMetricSystem = metricSystem;
    }
    if ([self isAltitudeMetricDepended])
    {
        int altitudeMetric = (int)[[OAAppSettings sharedManager].altitudeMetric get];
        res |= _cachedAltitudeMetric != altitudeMetric;
        _cachedAltitudeMetric = altitudeMetric;
    }
    if ([self isAngularUnitsDepended])
    {
        int angularUnits = (int)[[OAAppSettings sharedManager].angularUnits get];
        res |= _cachedAngularUnits != angularUnits;
        _cachedAngularUnits = angularUnits;
    }
    return res;
}

- (BOOL) isMetricSystemDepended
{
    return _metricSystemDepended;
}

- (BOOL)isAltitudeMetricDepended
{
    return _altitudeMetricDepended;
}

- (BOOL) isAngularUnitsDepended
{
    return _angularUnitsDepended;
}

- (void) setMetricSystemDepended:(BOOL)newValue
{
    _metricSystemDepended = newValue;
}

- (void)setAltitudeMetricDepended:(BOOL)newValue
{
    _altitudeMetricDepended = newValue;
}

- (void) setAngularUnitsDepended:(BOOL)newValue
{
    _angularUnitsDepended = newValue;
}

- (void) setExplicitlyVisible:(BOOL)explicitlyVisible
{
    _explicitlyVisible = explicitlyVisible;
}

- (BOOL) isExplicitlyVisible
{
    return _explicitlyVisible;
}

- (void) setTimeText:(NSTimeInterval)time
{
    int hours, minutes, seconds;
    [OAUtilities getHMS:time hours:&hours minutes:&minutes seconds:&seconds];
    NSString *timeStr = [NSString stringWithFormat:@"%d:%02d", hours, minutes];
    [self setText:timeStr subtext:nil];
}

- (void)setNightMode:(BOOL)night
{
    _isNight = night;
}

- (void)updateIcon
{
    if (![self isEnabledTextInfoComponents])
        return;
    
    _imageView.overrideUserInterfaceStyle = _isNight ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    if (_icon)
        [self setImage:[UIImage imageNamed:_icon]];
}

- (void)updateTextWitState:(OATextState *)state
{
    if (state.textBold)
    {
        _primaryFont = _largeBoldFont;
        _unitsFont = _smallBoldFont;
    }
    else
    {
        _primaryFont = _largeFont;
        _unitsFont = _smallFont;
    }
    
    _primaryColor = state.textColor;
    _unitsColor = state.unitColor;
    _primaryOutlineColor = state.textOutlineColor;
    _unitsShadowColor = state.textOutlineColor;
    _textOutlineWidth = state.textOutlineWidth;
    _contentTitleColor = state.titleColor;
    
    [self updatesSeparatorsColor:state.dividerColor];
    [self refreshLabel];
}

- (void)applyOutlineIfNeededToLabel:(OutlineLabel *)label
{
    NSString *txt = label.attributedText ? label.attributedText.string : label.text;
    BOOL enable = _primaryOutlineColor && _textOutlineWidth > 0.0 && txt.length > 0;
    label.outlineColor = enable ? _primaryOutlineColor : nil;
    label.outlineWidth = enable ? _textOutlineWidth : 0.0;
}

- (void)resetOutlineForLabel:(OutlineLabel *)label
{
    label.outlineColor = nil;
    label.outlineWidth = 0.0;
}

- (OATableDataModel *_Nullable)settingsDataForSimpleWidget:(OAApplicationMode *_Nonnull)appMode widgetsPanel:(WidgetsPanel *)widgetsPanel widgetConfigurationParams:(NSDictionary<NSString *,id> * _Nullable)widgetConfigurationParams
{
    OATableDataModel *data = [[OATableDataModel alloc] init];
    OATableSectionData *section = [data createNewSection];
    section.footerText = OALocalizedString(@"simple_widget_footer");
    
    OATableRowData *widgetStyleRow = section.createNewRow;
    widgetStyleRow.cellType = SegmentImagesWithRightLabelTableViewCell.getCellIdentifier;
    widgetStyleRow.title = OALocalizedString(@"shared_string_height");
    [widgetStyleRow setObj:widgetsPanel forKey:@"widgetsPanel"];
    [widgetStyleRow setObj:self.widgetSizePref forKey:@"prefSegment"];
    [widgetStyleRow setObj:@"simpleWidget" forKey:@"behaviour"];
    [widgetStyleRow setObj:@[[UIImage imageNamed:ACImageNameIcCustom20HeightS],
                             [UIImage imageNamed:ACImageNameIcCustom20HeightM],
                             [UIImage imageNamed:ACImageNameIcCustom20HeightL]]
                    forKey:@"values"];
    
    if ([self isEnabledShowIconSwitchWith:widgetsPanel widgetConfigurationParams:widgetConfigurationParams])
    {
        OATableRowData *showIconRow = section.createNewRow;
        showIconRow.cellType = OASwitchTableViewCell.getCellIdentifier;
        showIconRow.title = OALocalizedString(@"show_icon");
        [showIconRow setObj:_showIconPref forKey:@"pref"];
    }

    return data;
}

- (BOOL)isEnabledShowIconSwitchWith:(WidgetsPanel *)widgetsPanel widgetConfigurationParams:(NSDictionary<NSString *,id> * _Nullable)widgetConfigurationParams
{
    if ([widgetsPanel isPanelVertical])
        return YES;
    
    NSNumber *styleNum = widgetConfigurationParams[@"widgetSizeStyle"];
    EOAWidgetSizeStyle style = styleNum ? (EOAWidgetSizeStyle)styleNum.integerValue : [self.widgetSizePref get:[self getAppMode]];
    return style == EOAWidgetSizeStyleMedium || style == EOAWidgetSizeStyleLarge;
}

- (void)configurePrefsWithId:(NSString *)id appMode:(OAApplicationMode *)appMode widgetParams:(NSDictionary * _Nullable)widgetParams
{
    _appMode = appMode;
    _customId = id;
    self.panel = widgetParams[kWidgetPanelKey];
    if (!self.panel)
    {
        NSNumber *screenLayoutMode = [[OAAppSettings sharedManager].useSeparateLayouts get:appMode]
            ? @([ScreenLayoutModeWrapper defaultForAppMode:appMode])
            : nil;
        self.panel = [self.widgetType panel:id.length > 0 ? id : self.widgetType.id
                                   appMode:appMode
                          screenLayoutMode:screenLayoutMode];
    }
    _showIconPref = [self registerShowIconPref:id];
    self.widgetSizePref = [self registerWidgetSizePref:id];
    
    if (widgetParams)
    {
        OAApplicationMode *selectedAppMode = (OAApplicationMode *)widgetParams[@"selectedAppMode"];
        if (selectedAppMode)
        {
            NSNumber *widgetSizeStyle = widgetParams[@"widgetSizeStyle"];
            if (widgetSizeStyle)
                [self.widgetSizePref set:(EOAWidgetSizeStyle)[widgetSizeStyle integerValue] mode:selectedAppMode];
            NSNumber *isVisibleIconNumber = widgetParams[@"isVisibleIcon"];
            if (isVisibleIconNumber)
            {
                BOOL isVisibleIcon = [isVisibleIconNumber boolValue];
                [_showIconPref set:isVisibleIcon mode:selectedAppMode];
            }
        }
    }
}

- (WidgetsPanel *)widgetPanel
{
    return self.panel;
}

- (OAMapWidgetInfo *)widgetInfo
{
    NSString *widgetId = _customId ?: self.widgetType.id;
    return [[OAMapWidgetRegistry sharedInstance] getWidgetInfoById:widgetId];
}

- (OACommonWidgetSizeStyle *)registerWidgetSizePref:(NSString *)customId
{
    NSString *prefId = [kSizeStylePref stringByAppendingString:self.widgetType.id];
    if (customId && customId.length > 0)
        prefId = [prefId stringByAppendingString:customId];

    return [[OAAppSettings sharedManager] registerWidgetSizeStylePreference:prefId
                                                                   defValue:self.panel.isPanelVertical ? EOAWidgetSizeStyleMedium : EOAWidgetSizeStyleSmall];
}

- (OACommonBoolean *)registerShowIconPref:(NSString *)customId
{
    NSString *prefId = [kShowIconPref stringByAppendingString:self.widgetType.id];
    if (customId && customId.length > 0)
        prefId = [prefId stringByAppendingString:customId];
    return [[OAAppSettings sharedManager] registerBooleanPreference:prefId defValue:YES];
}

- (OAApplicationMode *)getAppMode
{
    return _appMode;
}

- (void)copySettingsFromMode:(OAApplicationMode *)fromAppMode
                     appMode:(OAApplicationMode *)appMode
                    customId:(NSString *)customId
{
    [super copySettingsFromMode:fromAppMode appMode:appMode customId:customId];
    if (!self.widgetType)
        return;

    if (self.widgetSizePref)
    {
        OACommonWidgetSizeStyle *sizePreference = [self registerWidgetSizePref:customId];
        [sizePreference set:[self.widgetSizePref get:fromAppMode] mode:appMode];
    }
    if (_showIconPref)
    {
        OACommonBoolean *showIconPreference = [self registerShowIconPref:customId];
        [showIconPreference set:[_showIconPref get:fromAppMode] mode:appMode];
    }
}

@end
