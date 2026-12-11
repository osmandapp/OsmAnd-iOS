//
//  OARouteDetailsGraphViewController.m
//  OsmAnd
//
//  Created by Paul on 17/12/2019.
//  Copyright © 2019 OsmAnd. All rights reserved.
//

#import "OARouteDetailsGraphViewController.h"
#import "OARootViewController.h"
#import "OAMapViewController.h"
#import "OAMapPanelViewController.h"
#import "OASizes.h"
#import "OAStateChangedListener.h"
#import "OARoutingHelper.h"
#import "OANativeUtilities.h"
#import "OsmAndApp.h"
#import "OAGPXUIHelper.h"
#import "OAMapLayers.h"
#import "OARouteLayer.h"
#import "OARouteStatisticsHelper.h"
#import "OARouteCalculationResult.h"
#import "OsmAnd_Maps-Swift.h"
#import "Localization.h"
#import "OARouteStatistics.h"
#import "OATargetPointsHelper.h"
#import "OAMapRendererView.h"
#import "OARouteInfoLegendItemView.h"
#import "OARouteStatisticsModeCell.h"
#import "OAGPXDatabase.h"
#import "OASelectedGPXHelper.h"
#import "OAGPXLayer.h"
#import "OARouteImporter.h"
#import "OARouteInfoCell.h"
#import "OARouteInfoLegendCell.h"
#import "OAOsmAndFormatter.h"
#import "OAAppSettings.h"
#import "OAIAPHelper.h"
#import "GeneratedAssetSymbols.h"
#import <DGCharts/DGCharts-Swift.h>

#include <OsmAndCore/Utilities.h>

#define kGraphOffset 200.0

@interface OARouteDetailsGraphViewController () <OAStateChangedListener, ChartViewDelegate, StatisticsSelectionDelegate>

@end

// A drag that starts on a chip button scrolls the row instead of being kept by the button.
@interface OARoadAttributeChipsScrollView : UIScrollView
@end

@implementation OARoadAttributeChipsScrollView

- (BOOL)touchesShouldCancelInContentView:(UIView *)view
{
    return YES;
}

@end

// Draws a rounded background behind the active legend item.
@interface OARoadAttributeLegendLabel : UILabel

@property (nonatomic) NSRange activeRange;
@property (nonatomic) UIColor *activeColor;

@end

@implementation OARoadAttributeLegendLabel

- (void)drawTextInRect:(CGRect)rect
{
    NSAttributedString *text = self.attributedText;
    if (self.activeColor && self.activeRange.location != NSNotFound && NSMaxRange(self.activeRange) <= text.length)
    {
        NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:text];
        NSLayoutManager *layoutManager = [[NSLayoutManager alloc] init];
        NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(rect.size.width, CGFLOAT_MAX)];
        container.lineFragmentPadding = 0;
        [layoutManager addTextContainer:container];
        [storage addLayoutManager:layoutManager];
        CGRect used = [layoutManager usedRectForTextContainer:container];
        CGFloat offsetY = rect.origin.y + MAX(0., (rect.size.height - used.size.height) / 2.);
        NSRange glyphRange = [layoutManager glyphRangeForCharacterRange:self.activeRange actualCharacterRange:NULL];
        [self.activeColor setFill];
        [layoutManager enumerateEnclosingRectsForGlyphRange:glyphRange withinSelectedGlyphRange:NSMakeRange(NSNotFound, 0) inTextContainer:container usingBlock:^(CGRect glyphRect, BOOL *stop) {
            CGRect background = CGRectInset(CGRectOffset(glyphRect, rect.origin.x, offsetY), -2., 0.);
            [[UIBezierPath bezierPathWithRoundedRect:background cornerRadius:6.] fill];
        }];
    }
    [super drawTextInRect:rect];
}

@end

@implementation OARouteDetailsGraphViewController
{
    NSArray *_data;

    NSArray<NSNumber *> *_types;
    GPXDataSetAxisType _selectedXAxisMode;
    
    BOOL _hasTranslated;
    double _highlightDrawX;
    
    CGPoint _lastTranslation;
    
    CGFloat _cachedYViewPort;
    OAMapRendererView *_mapView;
    OATrackMenuViewControllerState *_trackMenuControlState;
    
    OAAutoObserverProxy *_gpxTracksRefreshedObserver;
    BOOL _tempGpx;

    RouteChartSynchronizer *_chartSynchronizer;
    NSArray<OARouteStatistics *> *_roadAttributeStatistics;
    NSMutableSet<NSString *> *_expandedRoadAttributes;
    NSString *_selectedRoadAttribute;
    NSString *_coloredTrackPath;
    UITableViewCell *_roadAttributeLegendCell;
    OARoadAttributeLegendLabel *_roadAttributeLegendLabel;
    OARouteStatistics *_roadAttributeLegendStatistics;
    NSString *_pinnedRoadAttributeValue;
    NSString *_cursorRoadAttributeValue;
}

- (instancetype)initWithGpxData:(NSDictionary *)data
          trackMenuControlState:(OATrackMenuViewControllerState *)trackMenuControlState
{
    self = [super initWithGpxData:data];
    if (self)
    {
        if (data)
        {
            _trackMenuControlState = trackMenuControlState;
            _gpxTracksRefreshedObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                                    withHandler:@selector(gpxTracksRefreshedHandler)
                                                                     andObserve:[OARootViewController instance].mapPanel.mapViewController.gpxTracksRefreshedObservable];
        }
    }
    return self;
}

- (void)gpxTracksRefreshedHandler
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.dismissed)
            [self refreshChart];
    });
}

- (NSArray *) getMainGraphSectionData
{
    NSArray *nib = [[NSBundle mainBundle] loadNibNamed:ElevationChartCell.reuseIdentifier owner:self options:nil];
    ElevationChartCell *routeStatsCell = (ElevationChartCell *)[nib objectAtIndex:0];
    routeStatsCell.selectionStyle = UITableViewCellSelectionStyleNone;
    routeStatsCell.chartView.delegate = self;

    BOOL useHours = (self.analysis.timeSpan / 3600000) > 0;
    [GpxUIHelper setupElevationChartWithChartView:routeStatsCell.chartView
                                        topOffset:20
                                     bottomOffset:4
                              useGesturesAndScale:YES
                                    showXInMarker:YES
                                        startTime:self.analysis.startTime
                                         useHours:useHours];
    OASGpxDataItem *gpx = [[OAGPXDatabase sharedDb] getGPXItem:[OAUtilities getGpxShortPath:self.gpx.path]];

    [GpxUIHelper refreshLineChartWithChartView:routeStatsCell.chartView
                                      analysis:self.analysis
                                     firstType:GPXDataSetTypeAltitude
                                    secondType:GPXDataSetTypeSlope
                                      axisType:_selectedXAxisMode
                               calcWithoutGaps:[GpxUtils calcWithoutGaps:self.gpx gpxDataItem:gpx overrideIsGeneralTrack:[self.segment isGeneralSegment]]];

    self.statisticsChart = routeStatsCell.chartView;
    [_chartSynchronizer setPrimaryChart:self.statisticsChart];
    for (UIGestureRecognizer *recognizer in self.statisticsChart.gestureRecognizers)
    {
        if ([recognizer isKindOfClass:UIPanGestureRecognizer.class])
        {
            [recognizer addTarget:self action:@selector(onBarChartScrolled:)];
        }
        [recognizer addTarget:self action:@selector(onChartGesture:)];
    }

    BOOL hasSlope = routeStatsCell.chartView.lineData.dataSetCount > 1;
    if (hasSlope)
    {
        nib = [[NSBundle mainBundle] loadNibNamed:[OARouteStatisticsModeCell getCellIdentifier] owner:self options:nil];
        OARouteStatisticsModeCell *modeCell = (OARouteStatisticsModeCell *)[nib objectAtIndex:0];
        modeCell.selectionStyle = UITableViewCellSelectionStyleNone;
        [modeCell.modeButton setTitle:[NSString stringWithFormat:@"%@/%@", OALocalizedString(@"altitude"), OALocalizedString(@"shared_string_slope")] forState:UIControlStateNormal];
        [modeCell.modeButton addTarget:self action:@selector(onStatsModeButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
        [modeCell.iconButton addTarget:self action:@selector(onStatsModeButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
        [modeCell.rightModeButton setTitle:OALocalizedString(@"shared_string_distance") forState:UIControlStateNormal];
        [modeCell.rightModeButton addTarget:self action:@selector(onStatsModeButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
        [modeCell.rightIconButton addTarget:self action:@selector(onStatsModeButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
        modeCell.separatorInset = UIEdgeInsetsMake(0., CGFLOAT_MAX, 0., 0.);
        
        return @[modeCell, routeStatsCell];
    }
    else
    {
        return @[routeStatsCell];
    }
}

- (void) generateData
{
    if (!self.gpx || !self.analysis)
    {
        self.gpx = [OAGPXUIHelper makeGpxFromRoute:self.routingHelper.getRoute];
        self.analysis = [self.gpx getAnalysisFileTimestamp:0];
    }
    
    if (!_types)
        _types = _trackMenuControlState ? _trackMenuControlState.routeStatistics : @[@(GPXDataSetTypeAltitude), @(GPXDataSetTypeSlope)];
    
    if (_selectedXAxisMode != GPXDataSetAxisTypeDistance && _selectedXAxisMode != GPXDataSetAxisTypeTime && _selectedXAxisMode != GPXDataSetAxisTypeTimeOfDay)
        _selectedXAxisMode = GPXDataSetAxisTypeDistance;
    
    _lastTranslation = CGPointZero;
    _mapView = [OARootViewController instance].mapPanel.mapViewController.mapView;
    _cachedYViewPort = _mapView.viewportYScale;
    
    [_chartSynchronizer reset];
    NSMutableArray *data = [[self getMainGraphSectionData] mutableCopy];
    OARouteStatistics *selected = [self selectedRoadAttributeStatistics];
    if (_roadAttributeStatistics.count > 0)
    {
        // chips go right above the chart cell, the legend right below it
        [data insertObject:[self getRoadAttributeChipsCell] atIndex:data.count - 1];
    }
    if (selected)
    {
        _roadAttributeLegendCell = [self getRoadAttributeLegendCell:selected];
        [data addObject:_roadAttributeLegendCell];
    }
    else
    {
        _roadAttributeLegendCell = nil;
        _roadAttributeLegendLabel = nil;
        _roadAttributeLegendStatistics = nil;
    }
    [self applyRoadAttributeFill];
    _data = [data arrayByAddingObjectsFromArray:[self getRoadAttributesSectionData]];
}

- (OARouteStatistics *) selectedRoadAttributeStatistics
{
    if (_roadAttributeStatistics.count == 0)
        return nil;
    // nil while "None" is selected: the chart and the track look as usual
    for (OARouteStatistics *stat in _roadAttributeStatistics)
        if ([stat.name isEqualToString:_selectedRoadAttribute])
            return stat;
    return nil;
}

- (void) applyRoadAttributeFill
{
    if (self.statisticsChart)
        [GpxUIHelper applyRouteAttributeFillWithChartView:self.statisticsChart statistics:[self selectedRoadAttributeStatistics] highlightedProperty:_pinnedRoadAttributeValue];
}

- (UITableViewCell *) getRoadAttributeChipsCell
{
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.separatorInset = UIEdgeInsetsMake(0., CGFLOAT_MAX, 0., 0.);
    UIScrollView *scrollView = [[OARoadAttributeChipsScrollView alloc] init];
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    scrollView.alwaysBounceHorizontal = YES;
    scrollView.showsHorizontalScrollIndicator = NO;
    [cell.contentView addSubview:scrollView];
    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.spacing = 8.;
    [scrollView addSubview:stack];

    OARouteStatistics *selected = [self selectedRoadAttributeStatistics];
    // Coloring the track on the map by road attributes is a Pro feature; the chart works for everyone.
    UIImage *proIcon = nil;
    if (![OAIAPHelper isOsmAndProAvailable])
    {
        UIImage *logo = [UIImage imageNamed:@"ic_custom_osmand_pro_logo_colored"];
        if (logo)
        {
            CGSize size = CGSizeMake(16., 16.);
            proIcon = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
                [logo drawInRect:CGRectMake(0., 0., size.width, size.height)];
            }];
            proIcon = [proIcon imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        }
    }
    for (NSInteger i = -1; i < (NSInteger) _roadAttributeStatistics.count; i++)
    {
        OARouteStatistics *stat = i >= 0 ? _roadAttributeStatistics[i] : nil;
        BOOL isSelected = stat == selected;
        UIButtonConfiguration *conf = isSelected ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
        conf.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        conf.buttonSize = UIButtonConfigurationSizeSmall;
        conf.title = stat ? [OAUtilities getLocalizedRouteInfoProperty:stat.name] : OALocalizedString(@"shared_string_none");
        if (stat && proIcon)
        {
            conf.image = proIcon;
            conf.imagePadding = 4.;
        }
        conf.baseBackgroundColor = isSelected ? [UIColor colorNamed:ACColorNameIconColorActive] : [UIColor colorNamed:ACColorNameButtonBgColorTertiary];
        conf.baseForegroundColor = isSelected ? UIColor.whiteColor : [UIColor colorNamed:ACColorNameTextColorPrimary];
        UIButton *button = [UIButton buttonWithConfiguration:conf primaryAction:nil];
        button.tag = i;
        button.accessibilityTraits = isSelected ? UIAccessibilityTraitButton | UIAccessibilityTraitSelected : UIAccessibilityTraitButton;
        [button addTarget:self action:@selector(roadAttributeChipPressed:) forControlEvents:UIControlEventTouchUpInside];
        [stack addArrangedSubview:button];
    }
    [NSLayoutConstraint activateConstraints:@[
        [scrollView.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor],
        [scrollView.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:2.],
        [scrollView.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-2.],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor constant:16.],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor constant:-16.],
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor],
        [stack.heightAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.heightAnchor]
    ]];
    return cell;
}

- (NSString *) legendTitle:(OARouteSegmentAttribute *)segment statistics:(OARouteStatistics *)stat
{
    return [stat.name isEqualToString:@"routeInfo_steepness"] && ![segment.getUserPropertyName isEqualToString:kUndefinedAttr]
        ? segment.getUserPropertyName
        : OALocalizedString([NSString stringWithFormat:@"rendering_attr_%@_name", segment.getUserPropertyName]);
}

- (UITableViewCell *) getRoadAttributeLegendCell:(OARouteStatistics *)stat
{
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.separatorInset = UIEdgeInsetsMake(0., CGFLOAT_MAX, 0., 0.);
    OARoadAttributeLegendLabel *label = [[OARoadAttributeLegendLabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.numberOfLines = 0;
    [cell.contentView addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16.],
        [label.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-16.],
        [label.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:2.],
        [label.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-8.]
    ]];

    label.userInteractionEnabled = YES;
    [label addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(roadAttributeLegendTapped:)]];
    _roadAttributeLegendLabel = label;
    _roadAttributeLegendStatistics = stat;
    [self updateRoadAttributeLegendText];
    return cell;
}

static NSAttributedStringKey const kRoadAttributeValueKey = @"OARoadAttributeValue";

// The pinned value (tapped in the legend) or the value under the chart highlight is shown in bold on a tinted background.
- (void) updateRoadAttributeLegendText
{
    OARouteStatistics *stat = _roadAttributeLegendStatistics;
    if (!_roadAttributeLegendLabel || !stat)
        return;
    NSString *activeValue = _pinnedRoadAttributeValue ?: _cursorRoadAttributeValue;
    NSArray<OARouteSegmentAttribute *> *items = [stat.partition.allValues sortedArrayUsingComparator:^NSComparisonResult(OARouteSegmentAttribute *a, OARouteSegmentAttribute *b) {
        return a.distance > b.distance ? NSOrderedAscending : a.distance < b.distance ? NSOrderedDescending : NSOrderedSame;
    }];
    UIFont *font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    UIFont *boldFont = [UIFont systemFontOfSize:font.pointSize weight:UIFontWeightSemibold];
    UIColor *activeBackground = [[UIColor colorNamed:ACColorNameIconColorActive] colorWithAlphaComponent:0.14];
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineSpacing = 4.;
    NSRange activeRange = NSMakeRange(NSNotFound, 0);
    for (OARouteSegmentAttribute *item in items)
    {
        if (text.length > 0)
            [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"   " attributes:@{ NSFontAttributeName: font }]];
        BOOL active = [item.propertyName isEqualToString:activeValue];
        BOOL dimmed = _pinnedRoadAttributeValue && !active;
        UIFont *itemFont = active ? boldFont : font;
        NSUInteger itemStart = text.length;
        UIColor *swatchColor = dimmed ? UIColor.systemGray4Color : UIColorFromARGB(item.color);
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"\u00A0\u25A0\u00A0" attributes:@{ NSFontAttributeName: itemFont, NSForegroundColorAttributeName: swatchColor }]];
        NSString *title = [[self legendTitle:item statistics:stat] stringByReplacingOccurrencesOfString:@" " withString:@"\u00A0"];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:title attributes:@{ NSFontAttributeName: itemFont, NSForegroundColorAttributeName: [UIColor colorNamed:dimmed ? ACColorNameTextColorSecondary : ACColorNameTextColorPrimary] }]];
        NSString *distance = [NSString stringWithFormat:@"\u00A0%@\u00A0", [[OAOsmAndFormatter getFormattedDistance:item.distance] stringByReplacingOccurrencesOfString:@" " withString:@"\u00A0"]];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:distance attributes:@{ NSFontAttributeName: itemFont, NSForegroundColorAttributeName: [UIColor colorNamed:ACColorNameTextColorSecondary] }]];
        NSRange itemRange = NSMakeRange(itemStart, text.length - itemStart);
        [text addAttribute:kRoadAttributeValueKey value:item.propertyName ?: @"" range:itemRange];
        if (active)
            activeRange = itemRange;
    }
    [text addAttribute:NSParagraphStyleAttributeName value:paragraph range:NSMakeRange(0, text.length)];
    CGFloat width = _roadAttributeLegendLabel.bounds.size.width;
    CGFloat oldHeight = width > 0 ? [_roadAttributeLegendLabel sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height : 0;
    _roadAttributeLegendLabel.activeRange = activeRange;
    _roadAttributeLegendLabel.activeColor = activeBackground;
    _roadAttributeLegendLabel.attributedText = text;
    [_roadAttributeLegendLabel setNeedsDisplay];
    if (width > 0 && [_roadAttributeLegendLabel sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height != oldHeight)
    {
        [UIView performWithoutAnimation:^{
            [_tableView beginUpdates];
            [_tableView endUpdates];
        }];
    }
}

- (void) roadAttributeLegendTapped:(UITapGestureRecognizer *)recognizer
{
    UILabel *label = _roadAttributeLegendLabel;
    if (!label.attributedText.length)
        return;
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:label.attributedText];
    NSLayoutManager *layoutManager = [[NSLayoutManager alloc] init];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:label.bounds.size];
    container.lineFragmentPadding = 0;
    container.maximumNumberOfLines = label.numberOfLines;
    container.lineBreakMode = label.lineBreakMode;
    [layoutManager addTextContainer:container];
    [storage addLayoutManager:layoutManager];
    CGPoint point = [recognizer locationInView:label];
    CGRect used = [layoutManager usedRectForTextContainer:container];
    point.y -= (label.bounds.size.height - used.size.height) / 2.;
    CGFloat fraction = 0;
    NSUInteger glyph = [layoutManager glyphIndexForPoint:point inTextContainer:container fractionOfDistanceThroughGlyph:&fraction];
    NSUInteger index = [layoutManager characterIndexForGlyphAtIndex:glyph];
    if (index >= storage.length)
        return;
    NSString *value = [storage attribute:kRoadAttributeValueKey atIndex:index effectiveRange:nil];
    if (!value)
        return;
    _pinnedRoadAttributeValue = [value isEqualToString:_pinnedRoadAttributeValue] ? nil : value;
    [self updateRoadAttributeLegendText];
    [self applyRoadAttributeFill];
    [self colorTrackByRoadAttribute];
}

// The road attribute value of the selected attribute at a position of the main chart.
- (NSString *) roadAttributeValueAtX:(double)x
{
    OARouteStatistics *stat = [self selectedRoadAttributeStatistics];
    id<ChartDataSetProtocol> dataSet = self.statisticsChart.lineData.dataSets.firstObject;
    if (!stat || stat.elements.count == 0 || !dataSet || dataSet.xMax <= dataSet.xMin)
        return nil;
    double total = 0;
    for (OARouteSegmentAttribute *element in stat.elements)
        total += element.distance;
    if (total <= 0)
        return nil;
    double distance = (x - dataSet.xMin) / (dataSet.xMax - dataSet.xMin) * total;
    double position = 0;
    for (OARouteSegmentAttribute *element in stat.elements)
    {
        position += element.distance;
        if (distance <= position)
            return element.propertyName;
    }
    return stat.elements.lastObject.propertyName;
}

- (void) setCursorRoadAttributeValue:(NSString *)value
{
    if (value == _cursorRoadAttributeValue || [value isEqualToString:_cursorRoadAttributeValue])
        return;
    _cursorRoadAttributeValue = value;
    if (!_pinnedRoadAttributeValue)
        [self updateRoadAttributeLegendText];
}

- (void) roadAttributeChipPressed:(UIButton *)sender
{
    if (sender.tag >= (NSInteger) _roadAttributeStatistics.count)
        return;
    _selectedRoadAttribute = sender.tag >= 0 ? _roadAttributeStatistics[sender.tag].name : nil;
    _pinnedRoadAttributeValue = nil;
    _cursorRoadAttributeValue = nil;
    [self refreshContent];
    [self updateRouteStatisticsGraph];
    [self colorTrackByRoadAttribute];
    if (self.delegate)
    {
        [self.delegate contentHeightChanged:_tableView.contentSize.height];
        [self.delegate contentChanged];
    }
}

// The track on the map takes the colors of the selected attribute while Analyze is open.
- (void) colorTrackByRoadAttribute
{
    NSString *path = self.gpx.path;
    OARouteStatistics *selected = [self selectedRoadAttributeStatistics];
    if (!selected || ![OAIAPHelper isOsmAndProAvailable])
    {
        [self restoreTrackColoring];
        return;
    }
    if (path.length == 0)
        return;
    _coloredTrackPath = path;
    OAMapViewController *mapViewController = [OARootViewController instance].mapPanel.mapViewController;
    [mapViewController.mapLayers.gpxMapLayer setTemporaryColoringType:selected.name forTrack:path];
    [mapViewController.mapLayers.gpxMapLayer setTemporaryHighlightedValue:_pinnedRoadAttributeValue forTrack:path];
    [mapViewController refreshGpxTracks];
}

- (void) restoreTrackColoring
{
    if (!_coloredTrackPath)
        return;
    OAMapViewController *mapViewController = [OARootViewController instance].mapPanel.mapViewController;
    [mapViewController.mapLayers.gpxMapLayer setTemporaryColoringType:nil forTrack:_coloredTrackPath];
    _coloredTrackPath = nil;
    [mapViewController refreshGpxTracks];
}

// The bars should cover the same X range on screen as the chart above them,
// so that the highlight line sits at the same distance everywhere.
- (void) alignBarChartsWithMainChart
{
    ElevationChart *mainChart = self.statisticsChart;
    if (!mainChart || mainChart.bounds.size.width == 0)
        return;
    CGRect mainRect = [mainChart convertRect:mainChart.viewPortHandler.contentRect toView:_tableView];
    for (id cell in _data)
    {
        if (![cell isKindOfClass:OARouteInfoCell.class])
            continue;
        HorizontalBarChartView *bar = ((OARouteInfoCell *) cell).barChartView;
        if (bar.bounds.size.width == 0)
            continue;
        CGRect barRect = [bar convertRect:bar.viewPortHandler.contentRect toView:_tableView];
        CGFloat dLeft = CGRectGetMinX(mainRect) - CGRectGetMinX(barRect);
        CGFloat dRight = CGRectGetMaxX(barRect) - CGRectGetMaxX(mainRect);
        if (fabs(dLeft) < 0.5 && fabs(dRight) < 0.5)
            continue;
        bar.extraLeftOffset = MAX(0., bar.extraLeftOffset + dLeft);
        bar.extraRightOffset = MAX(0., bar.extraRightOffset + dRight);
        [bar notifyDataSetChanged];
    }
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    [self alignBarChartsWithMainChart];
}

// Road type, surface, smoothness and steepness of a track attached to roads: the same blocks
// the navigation route details show, built from the route data saved in the segment.
- (void) loadRoadAttributeStatistics
{
    OASTrkSegment *segment = self.segment;
    if (!segment || !segment.hasRoute)
        return;

    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.dismissed)
            return;
        NSArray<OASRouteSegmentResult *> *route = [[[OARouteImporter alloc] initWithTrkSeg:segment segmentRoutePoints:@[]] importRoute];
        NSArray<OARouteStatistics *> *statistics = route.count > 0 ? [OARouteStatisticsHelper calculateRouteStatistic:route] : @[];
        if (statistics.count == 0)
            return;
        strongSelf->_roadAttributeStatistics = statistics;
        [strongSelf refreshContent];
        [strongSelf updateRouteStatisticsGraph];
        [strongSelf colorTrackByRoadAttribute];
        if (strongSelf.delegate)
        {
            [strongSelf.delegate contentHeightChanged:strongSelf.tableView.contentSize.height];
            [strongSelf.delegate contentChanged];
        }
    });
}

- (NSArray *) getRoadAttributesSectionData
{
    if (_roadAttributeStatistics.count == 0 || !self.analysis)
        return @[];

    NSMutableArray *cells = [NSMutableArray array];
    BOOL nightMode = [OAAppSettings sharedManager].isAppMapNightMode;
    for (NSInteger i = 0; i < _roadAttributeStatistics.count; i++)
    {
        OARouteStatistics *stat = _roadAttributeStatistics[i];
        OARouteInfoCell *cell = (OARouteInfoCell *) [[NSBundle mainBundle] loadNibNamed:[OARouteInfoCell reuseIdentifier] owner:self options:nil].firstObject;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.titleView.text = [OAUtilities getLocalizedRouteInfoProperty:stat.name];
        [cell.detailsButton setTitle:OALocalizedString(@"rendering_category_details") forState:UIControlStateNormal];
        cell.detailsButton.tag = i;
        [cell.detailsButton addTarget:self action:@selector(roadAttributeDetailsPressed:) forControlEvents:UIControlEventTouchUpInside];
        BOOL expanded = [_expandedRoadAttributes containsObject:stat.name];
        if (expanded)
            [cell onDetailsPressed];
        cell.barChartView.delegate = self;
        [GpxUIHelper refreshRouteBarChartWithChartView:cell.barChartView
                                            statistics:stat
                                              analysis:self.analysis
                                             nightMode:nightMode];
        [_chartSynchronizer registerBarChart:cell.barChartView];
        cell.separatorInset = UIEdgeInsetsMake(0., CGFLOAT_MAX, 0., 0.);
        [cells addObject:cell];

        if (!expanded)
            continue;
        OARouteInfoLegendCell *legend = (OARouteInfoLegendCell *) [[NSBundle mainBundle] loadNibNamed:[OARouteInfoLegendCell reuseIdentifier] owner:self options:nil].firstObject;
        legend.selectionStyle = UITableViewCellSelectionStyleNone;
        for (NSString *key in stat.partition)
        {
            OARouteSegmentAttribute *segment = stat.partition[key];
            NSString *title = [stat.name isEqualToString:@"routeInfo_steepness"] && ![segment.getUserPropertyName isEqualToString:kUndefinedAttr]
                ? segment.getUserPropertyName
                : OALocalizedString([NSString stringWithFormat:@"rendering_attr_%@_name", segment.getUserPropertyName]);
            OARouteInfoLegendItemView *item = [[OARouteInfoLegendItemView alloc] initWithTitle:title color:UIColorFromARGB(segment.color) distance:[OAOsmAndFormatter getFormattedDistance:segment.distance]];
            [_chartSynchronizer registerLegendItem:item propertyName:key chart:cell.barChartView];
            [legend.legendStackView addArrangedSubview:item];
        }
        [cells addObject:legend];
    }
    return cells;
}

- (void) roadAttributeDetailsPressed:(UIButton *)sender
{
    if (sender.tag < 0 || sender.tag >= _roadAttributeStatistics.count)
        return;
    NSString *name = _roadAttributeStatistics[sender.tag].name;
    if ([_expandedRoadAttributes containsObject:name])
        [_expandedRoadAttributes removeObject:name];
    else
        [_expandedRoadAttributes addObject:name];
    [self refreshContent];
    [self updateRouteStatisticsGraph];
    if (self.delegate)
        [self.delegate contentHeightChanged:_tableView.contentSize.height];
}

- (BOOL)hasControlButtons
{
    return NO;
}

- (BOOL)hideButtons
{
    return YES;
}

- (NSString *)getCommonTypeStr
{
    return @"";
}

- (NSAttributedString *)getAttributedTypeStr
{
    return nil;
}

- (NSAttributedString *) getAdditionalInfoStr
{
    return nil;
}

- (NSString *)getTypeStr
{
    return nil;
}

- (BOOL) isLandscape
{
    return OAUtilities.isLandscape && !OAUtilities.isIPad;
}

- (CGFloat) additionalContentOffset
{
    if (OAUtilities.isLandscape && !OAUtilities.isIPad)
        return 0.0;
    // The collapsed menu shows everything down to the road attribute legend, above the home indicator.
    CGFloat offset = kGraphOffset;
    id lastVisibleCell = _roadAttributeLegendCell ?: (_roadAttributeStatistics.count > 0 ? [self firstCellOfClass:ElevationChartCell.class] : nil);
    NSUInteger legendIndex = lastVisibleCell ? [_data indexOfObject:lastVisibleCell] : NSNotFound;
    if (legendIndex != NSNotFound && legendIndex < [_tableView numberOfRowsInSection:0])
    {
        [_tableView layoutIfNeeded];
        CGRect legendRect = [_tableView rectForRowAtIndexPath:[NSIndexPath indexPathForRow:legendIndex inSection:0]];
        if (legendRect.size.height > 0)
            offset = MAX(offset, CGRectGetMaxY(legendRect));
    }
    return offset + OAUtilities.getBottomMargin;
}

- (BOOL)hasInfoView
{
    return NO;
}

- (BOOL)offerMapDownload
{
    return NO;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    
    BOOL gpxVisible = self.trackItem ? [OASelectedGPXHelper.instance containsGpxFileWith:self.trackItem.path] : YES;
    if (!gpxVisible)
    {
        [[OARootViewController instance].mapPanel.mapViewController showTempGpxTrackFromGpxFile:self.gpx];
        _tempGpx = YES;
    }

    [self setupRouteInfo];
    
    _chartSynchronizer = [RouteChartSynchronizer new];
    _expandedRoadAttributes = [NSMutableSet set];
    [self generateData];
    _tableView.delegate = self;
    _tableView.dataSource = self;
    _tableView.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    [_tableView setScrollEnabled:NO];
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.estimatedRowHeight = 125.;

    if (gpxVisible)
    {
        [self refreshChart];
        [self updateRouteStatisticsGraph];
    }
    [self loadRoadAttributeStatistics];
}

- (void)refreshChart
{
    if (self.analysis && self.segment)
    {
        [self.trackChartHelper updateTrackChartPointsWithInvalidate:YES];
        [self.trackChartHelper refreshChart:self.statisticsChart
                                       fitTrack:YES
                                       forceFit:NO
                               recalculateXAxis:YES
                                       analysis:self.analysis
                                        segment:self.segment];
    }
}

- (BOOL)isLandscapeIPadAware
{
    return [self isLandscape];
}

- (void) setupRouteInfo
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.delegate)
            [self.delegate contentChanged];
    });
}

- (NSAttributedString *) formatDistance:(NSString *)dist numericAttributes:(NSDictionary *) numericAttributes alphabeticAttributes:(NSDictionary *)alphabeticAttributes
{
    NSMutableAttributedString *res = [[NSMutableAttributedString alloc] init];
    if (dist.length > 0)
    {
        NSArray<NSString *> *components = [[dist trim] componentsSeparatedByString:@" "];
        NSAttributedString *space = [[NSAttributedString alloc] initWithString:@" "];
        for (NSInteger i = 0; i < components.count; i++)
        {
            NSAttributedString *str = [[NSAttributedString alloc] initWithString:components[i] attributes:i % 2 == 0 ? numericAttributes : alphabeticAttributes];
            [res appendAttributedString:str];
            if (i != components.count - 1)
                [res appendAttributedString:space];
        }
    }
    return res;
}

- (void)refreshContent
{
    [self generateData];
    [self.tableView reloadData];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.tableView layoutIfNeeded];
        [self alignBarChartsWithMainChart];
    });
}

- (UIView *) getTopView
{
    return self.navBar;
}

- (UIView *) getMiddleView
{
    return self.contentView;
}


- (CGFloat)getNavBarHeight
{
    return defaultNavBarHeight;
}

- (BOOL) needsMapRuler
{
    return YES;
}

- (BOOL) hasTopToolbar
{
    return YES;
}

- (BOOL) needsLayoutOnModeChange
{
    return NO;
}

- (BOOL) shouldShowToolbar
{
    return YES;
}

- (BOOL)supportMapInteraction
{
    return YES;
}

- (BOOL)supportFullScreen
{
    return _roadAttributeStatistics.count > 0;
}

- (BOOL)supportFullMenu
{
    return NO;
}

- (void)onMenuShown
{
    if (_trackMenuControlState && !_trackMenuControlState.openedFromTrackMenu)
        [super onMenuShown];
}

- (void)onMenuDismissed
{
    [self restoreTrackColoring];
    [super onMenuDismissed];
}

- (ETopToolbarType) topToolbarType
{
    return ETopToolbarTypeFixed;
}

- (void) applyLocalization
{
    self.titleView.text = OALocalizedString(@"gpx_analyze");
}

- (CGFloat)contentHeight
{
    return _tableView.contentSize.height;
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext>  _Nonnull context) {
        _tableView.contentInset = UIEdgeInsetsMake(0., 0., [self getToolBarHeight], 0.);
        if (self.delegate)
            [self.delegate contentChanged];
    } completion:nil];
}

- (id) firstCellOfClass:(Class)cellClass
{
    for (id cell in _data)
        if ([cell isKindOfClass:cellClass])
            return cell;
    return nil;
}

- (void) onStatsModeButtonPressed:(id)sender
{
    BOOL isYAxisMode = YES;
    OARouteStatisticsModeCell *statsModeCell = [self firstCellOfClass:OARouteStatisticsModeCell.class];
    if (statsModeCell)
    {
        isYAxisMode = sender != statsModeCell.rightModeButton && sender != statsModeCell.rightIconButton;
    }
    
    StatisticsSelectionBottomSheetViewController *statsModeBottomSheet = [[StatisticsSelectionBottomSheetViewController alloc] initWithTypes:_types selectedXAxisMode:_selectedXAxisMode analysis:self.analysis isYAxisMode:isYAxisMode];
    statsModeBottomSheet.delegate = self;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:statsModeBottomSheet];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    sheet.detents = @[
        UISheetPresentationControllerDetent.mediumDetent,
        UISheetPresentationControllerDetent.largeDetent
    ];
    sheet.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierMedium;
    sheet.prefersGrabberVisible = YES;
    sheet.preferredCornerRadius = 20.0;
    sheet.prefersScrollingExpandsWhenScrolledToEdge = NO;
    [OARootViewController.instance.navigationController presentViewController:nav animated:YES completion:nil];
}

- (void) onChartGesture:(UIGestureRecognizer *)recognizer
{
    if (recognizer.state == UIGestureRecognizerStateBegan)
    {
        _hasTranslated = NO;
        if (self.statisticsChart.highlighted.count > 0)
            _highlightDrawX = self.statisticsChart.highlighted.firstObject.drawX;
        else
            _highlightDrawX = -1;
    }
    else if (([recognizer isKindOfClass:UIPinchGestureRecognizer.class] ||
              ([recognizer isKindOfClass:UITapGestureRecognizer.class]
               && (((UITapGestureRecognizer *) recognizer).nsuiNumberOfTapsRequired == 2)))
             && recognizer.state == UIGestureRecognizerStateEnded)
    {
        if (self.analysis && self.segment)
        {
            [self.trackChartHelper refreshChart:self.statisticsChart
                                           fitTrack:YES
                                           forceFit:NO
                                   recalculateXAxis:YES
                                           analysis:self.analysis
                                            segment:self.segment];
        }
    }
}

- (void) onBarChartScrolled:(UIPanGestureRecognizer *)recognizer
{
    if (recognizer.state == UIGestureRecognizerStateChanged)
    {
        if (self.statisticsChart.lowestVisibleX > 0.1 && [self getRoundedDouble:self.statisticsChart.highestVisibleX] != [self getRoundedDouble:self.statisticsChart.chartXMax])
        {
            _lastTranslation = [recognizer translationInView:self.statisticsChart];
            return;
        }
        
        ChartHighlight *lastHighlighted = self.statisticsChart.lastHighlighted;
        CGPoint touchPoint = [recognizer locationInView:self.statisticsChart];
        CGPoint translation = [recognizer translationInView:self.statisticsChart];
        ChartHighlight *h = [self.statisticsChart getHighlightByTouchPoint:CGPointMake(self.statisticsChart.isFullyZoomedOut ? touchPoint.x : _highlightDrawX + (_lastTranslation.x - translation.x), 0.)];
        
        if (h != lastHighlighted)
        {
            self.statisticsChart.lastHighlighted = h;
            [self.statisticsChart highlightValue:h callDelegate:YES];
        }
    }
    else if (recognizer.state == UIGestureRecognizerStateEnded)
    {
        _lastTranslation = CGPointZero;
        if (self.statisticsChart.highlighted.count > 0)
            _highlightDrawX = self.statisticsChart.highlighted.firstObject.drawX;
    }
}

- (void)chartScaled:(ChartViewBase *)chartView scaleX:(CGFloat)scaleX scaleY:(CGFloat)scaleY
{
    if ([chartView isKindOfClass:BarLineChartViewBase.class])
        [_chartSynchronizer syncViewPortFrom:(BarLineChartViewBase *)chartView];
}

- (void)chartTranslated:(ChartViewBase *)chartView dX:(CGFloat)dX dY:(CGFloat)dY
{
    if ([chartView isKindOfClass:BarLineChartViewBase.class])
        [_chartSynchronizer syncViewPortFrom:(BarLineChartViewBase *)chartView];
    if (chartView != self.statisticsChart)
        return;
    _hasTranslated = true;
    if (_highlightDrawX != -1)
    {
        ChartHighlight *h = [self.statisticsChart getHighlightByTouchPoint:CGPointMake(_highlightDrawX, 0.)];
        if (h)
        {
            [self.statisticsChart highlightValue:h callDelegate:YES];
            if (self.analysis && self.segment)
            {
                [self.trackChartHelper refreshChart:self.statisticsChart
                                               fitTrack:YES
                                               forceFit:NO
                                       recalculateXAxis:NO
                                               analysis:self.analysis
                                                segment:self.segment];
            }
        }
    }
}

- (IBAction)buttonDonePressed:(id)sender
{
    [self cancelPressed];
}

- (void)cancelPressed
{
    [self restoreTrackColoring];
    if (_trackMenuControlState)
    {
        if (_trackMenuControlState.openedFromTracksList && !_trackMenuControlState.openedFromTrackMenu && _trackMenuControlState.navControllerHistory)
        {
            [[OARootViewController instance].mapPanel targetHideMenu:0.3 backButtonClicked:YES onComplete:^{
                [[OARootViewController instance].navigationController setViewControllers:_trackMenuControlState.navControllerHistory animated:YES];
            }];
        }
        else
        {
            _trackMenuControlState.openedFromTrackMenu = NO;
            __weak __typeof(self) weakSelf = self;
            [[OARootViewController instance].mapPanel targetHideMenu:0.3 backButtonClicked:YES onComplete:^{
                
                if (weakSelf.trackItem)
                {
                    [[OARootViewController instance].mapPanel openTargetViewWithGPX:weakSelf.trackItem
                                                                       trackHudMode:EOATrackMenuHudMode
                                                                              state:_trackMenuControlState];
                }
                else
                {
                    NSLog(@"trackItem is empty");
                }
            }];
        }
    }
    else
    {
        [[OARootViewController instance].mapPanel openTargetViewWithRouteDetails:self.gpx analysis:self.analysis];
    }
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return _data.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
    return 0.001;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    return _data[indexPath.row];
}


#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
}

#pragma mark - OAStateChangedListener

- (void) stateChanged:(id)change
{
    [self refreshContent];
}

#pragma - mark ChartViewDelegate

- (void)chartValueNothingSelected:(ChartViewBase *)chartView
{
    if (chartView != self.statisticsChart)
        return;
    [self setCursorRoadAttributeValue:nil];
    [_chartSynchronizer clearSynchronizedHighlights];
    [[OARootViewController instance].mapPanel.mapViewController.mapLayers.routeMapLayer hideCurrentStatisticsLocation];
}

- (void)chartValueSelected:(ChartViewBase *)chartView entry:(ChartDataEntry *)entry highlight:(ChartHighlight *)highlight
{
    if (chartView != self.statisticsChart)
        return;
    [self setCursorRoadAttributeValue:[self roadAttributeValueAtX:highlight.x]];
    [_chartSynchronizer syncHighlight:highlight sourceChart:self.statisticsChart];
    if (self.analysis && self.segment)
    {
        [self.trackChartHelper refreshChart:self.statisticsChart
                                       fitTrack:YES
                                       forceFit:NO
                               recalculateXAxis:NO
                                       analysis:self.analysis
                                        segment:self.segment];
    }
}

#pragma mark - OAStatisticsSelectionDelegate

- (void)onGraphModeChanged:(GPXDataSetAxisType)selectedXAxisMode types:(NSArray<NSNumber *> *)types
{
    _selectedXAxisMode = (GPXDataSetAxisType) selectedXAxisMode;
    _types = types;
    [self updateRouteStatisticsGraph];
}

- (void) updateRouteStatisticsGraph
{
    OARouteStatisticsModeCell *statsModeCell = [self firstCellOfClass:OARouteStatisticsModeCell.class];
    ElevationChartCell *graphCell = [self firstCellOfClass:ElevationChartCell.class];
    if (statsModeCell && graphCell)
    {

        [self.trackChartHelper changeChartTypes:_types
                              selectedXAxisMode:_selectedXAxisMode
                                          chart:graphCell.chartView
                                       analysis:self.analysis
                                  statsModeCell:statsModeCell
                         overrideIsGeneralTrack:[self.segment isGeneralSegment]
                         useRouteDistanceLayout:NO];
        [self applyRoadAttributeFill];
        [_chartSynchronizer setPrimaryChart:graphCell.chartView];
    }
}

@end
