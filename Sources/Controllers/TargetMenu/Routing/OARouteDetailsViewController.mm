//
//  OARouteDetailsViewController.m
//  OsmAnd
//
//  Created by Paul on 17/12/2019.
//  Copyright © 2019 OsmAnd. All rights reserved.
//

#import "OARouteDetailsViewController.h"
#import "Localization.h"
#import "OARootViewController.h"
#import "OAMapViewController.h"
#import "OAMapPanelViewController.h"
#import "OASizes.h"
#import "OAColors.h"
#import "OAStateChangedListener.h"
#import "OARoutingHelper.h"
#import "OARouteInfoCell.h"
#import "OAGPXUIHelper.h"
#import "OAMapLayers.h"
#import "OARouteStatisticsHelper.h"
#import "OARouteCalculationResult.h"
#import "OARouteStatistics.h"
#import "OARouteInfoAltitudeCell.h"
#import "OAMapRendererView.h"
#import "OARouteInfoLegendItemView.h"
#import "OARouteInfoLegendCell.h"
#import "OARouteStatisticsModeCell.h"
#import "OAFilledButtonCell.h"
#import "OASaveGpxToTripsActivity.h"
#import "OAOsmAndFormatter.h"
#import "OAEmissionHelper.h"
#import "OASegmentTableViewCell.h"
#import "OARouteDirectionInfo.h"
#import "OATargetPointsHelper.h"
#import "OARTargetPoint.h"
#import "OAPointDescription.h"
#import "OALanesDrawable.h"
#import "OATurnDrawable.h"
#import "OATurnDrawable+TurnType.h"
#import <DGCharts/DGCharts-Swift.h>
#import "GeneratedAssetSymbols.h"
#import "CLLocation+Extension.h"
#import "OsmAnd_Maps-Swift.h"
#import "OsmAndSharedWrapper.h"

#define kStatsSection 0
#define kAdditionalRouteDetailsOffset 184.0

#define VIEWPORT_FULL_SCALE 0.6f
#define VIEWPORT_MINIMIZED_SCALE 0.2f

typedef NS_ENUM(NSInteger, EOAOARouteDetailsViewControllerMode)
{
    EOAOARouteDetailsViewControllerModeInstructions = 0,
    EOAOARouteDetailsViewControllerModeAnalysis
};

@implementation OACumulativeInfo

+ (OACumulativeInfo *) getRouteDirectionCumulativeInfo:(NSInteger)position routeDirections:(NSArray<OARouteDirectionInfo *> *)routeDirections
{
    OACumulativeInfo *cumulativeInfo = [[OACumulativeInfo alloc] init];
    if (position >= routeDirections.count)
        return cumulativeInfo;
    
    for (int i = 0; i < position; i++)
    {
        OARouteDirectionInfo *routeDirectionInfo = routeDirections[i];
        cumulativeInfo.time += [routeDirectionInfo getExpectedTime];
        cumulativeInfo.distance += routeDirectionInfo.distance;
    }
    return cumulativeInfo;
}

+ (NSString *) getTimeDescription:(OARouteDirectionInfo *)model
{
    long timeInSeconds = [model getExpectedTime];
    return [OAOsmAndFormatter getFormattedDuration:timeInSeconds];
}

@end

@implementation OARouteDirectionItem

- (instancetype) initWithDirection:(OARouteDirectionInfo *)direction
                    directionIndex:(NSInteger)directionIndex
             intermediatePointInfo:(OAIntermediatePointInfo *)intermediatePointInfo
                       targetPoint:(OARTargetPoint *)targetPoint
                 intermediateIndex:(NSInteger)intermediateIndex
{
    self = [super init];
    if (self)
    {
        _direction = direction;
        _directionIndex = directionIndex;
        _intermediatePointInfo = intermediatePointInfo;
        _targetPoint = targetPoint;
        _intermediateIndex = intermediateIndex;
    }
    return self;
}

- (BOOL) isIntermediate
{
    return _intermediatePointInfo != nil;
}

+ (OARouteDirectionItem *) intermediateItem:(OAIntermediatePointInfo *)info
                         intermediateIndex:(NSInteger)intermediateIndex
                        intermediatePoints:(NSArray<OARTargetPoint *> *)intermediatePoints
{
    OARTargetPoint *point = intermediateIndex < intermediatePoints.count ? intermediatePoints[intermediateIndex] : nil;
    return [[OARouteDirectionItem alloc] initWithDirection:nil
                                            directionIndex:-1
                                     intermediatePointInfo:info
                                               targetPoint:point
                                         intermediateIndex:intermediateIndex];
}

+ (NSArray<OARouteDirectionItem *> *) buildRouteDirectionItems:(NSArray<OARouteDirectionInfo *> *)routeDirections
                                        intermediatePointInfos:(NSArray<OAIntermediatePointInfo *> *)intermediatePointInfos
                                            intermediatePoints:(NSArray<OARTargetPoint *> *)intermediatePoints
{
    NSMutableArray<OARouteDirectionItem *> *items = [NSMutableArray array];
    NSInteger intermediateIndex = 0;
    for (NSInteger directionIndex = 0; directionIndex < routeDirections.count; directionIndex++)
    {
        OARouteDirectionInfo *direction = routeDirections[directionIndex];
        while (intermediateIndex < intermediatePointInfos.count
               && intermediatePointInfos[intermediateIndex].routePointOffset <= direction.routePointOffset)
        {
            [items addObject:[self intermediateItem:intermediatePointInfos[intermediateIndex]
                                  intermediateIndex:intermediateIndex
                                 intermediatePoints:intermediatePoints]];
            intermediateIndex++;
        }
        [items addObject:[[OARouteDirectionItem alloc] initWithDirection:direction
                                                          directionIndex:directionIndex
                                                   intermediatePointInfo:nil
                                                             targetPoint:nil
                                                       intermediateIndex:-1]];
    }
    while (intermediateIndex < intermediatePointInfos.count)
    {
        [items addObject:[self intermediateItem:intermediatePointInfos[intermediateIndex]
                              intermediateIndex:intermediateIndex
                             intermediatePoints:intermediatePoints]];
        intermediateIndex++;
    }
    return items;
}

@end


@interface OARouteDetailsViewController () <OAStateChangedListener, ChartViewDelegate, StatisticsSelectionDelegate, OAEmissionHelperListener>

@end

@implementation OARouteDetailsViewController
{
    NSDictionary *_data;
    NSMutableDictionary *_instructionsTabData;
    NSMutableDictionary *_analysisTabData;
    
    EOAOARouteDetailsViewControllerMode _selectedTab;
    NSMutableSet<NSNumber *> *_expandedSections;
    
    NSArray<NSNumber *> *_types;
    GPXDataSetAxisType _selectedXAxisMode;
    
    RouteChartSynchronizer *_chartSynchronizer;

    CGFloat _cachedYViewPort;
    OAMapRendererView *_mapView;
    NSString *_emission;
}

- (void)registerCells
{
    [self.tableView registerNib:[UINib nibWithNibName:@"SegmentTableHeaderView" bundle:nil] forHeaderFooterViewReuseIdentifier:@"SegmentTableHeaderView"];
    [self.tableView registerNib:[UINib nibWithNibName:[OAFilledButtonCell reuseIdentifier] bundle:nil] forCellReuseIdentifier:[OAFilledButtonCell reuseIdentifier]];
    [self.tableView registerNib:[UINib nibWithNibName:[RouteInfoListItemCell reuseIdentifier] bundle:nil] forCellReuseIdentifier:[RouteInfoListItemCell reuseIdentifier]];
    [self.tableView registerNib:[UINib nibWithNibName:[ElevationChartCell reuseIdentifier] bundle:nil] forCellReuseIdentifier:[ElevationChartCell reuseIdentifier]];
    [self.tableView registerNib:[UINib nibWithNibName:[OARouteStatisticsModeCell reuseIdentifier] bundle:nil] forCellReuseIdentifier:[OARouteStatisticsModeCell reuseIdentifier]];
    [self.tableView registerNib:[UINib nibWithNibName:[OARouteInfoAltitudeCell reuseIdentifier] bundle:nil] forCellReuseIdentifier:[OARouteInfoAltitudeCell reuseIdentifier]];
    [self.tableView registerNib:[UINib nibWithNibName:[OARouteInfoCell reuseIdentifier] bundle:nil] forCellReuseIdentifier:[OARouteInfoCell reuseIdentifier]];
    [self.tableView registerNib:[UINib nibWithNibName:[OARouteInfoLegendCell reuseIdentifier] bundle:nil] forCellReuseIdentifier:[OARouteInfoLegendCell reuseIdentifier]];
}

- (UITableViewCell *) getAnalyzeButtonCell
{
    OAFilledButtonCell *cell = [self.tableView dequeueReusableCellWithIdentifier:[OAFilledButtonCell reuseIdentifier]];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    [cell.button setTitle:OALocalizedString(@"gpx_analyze") forState:UIControlStateNormal];
    [cell.button addTarget:self action:@selector(openRouteDetailsGraph) forControlEvents:UIControlEventTouchUpInside];
    cell.button.backgroundColor = [UIColor colorNamed:ACColorNameButtonBgColorPrimary];
    [cell.button setTitleColor:[UIColor colorNamed:ACColorNameButtonTextColorPrimary] forState:UIControlStateNormal];
    return cell;
}

- (SegmentTableHeaderView *) getTabSelectorView
{
    SegmentTableHeaderView *headerView = [self.tableView dequeueReusableHeaderFooterViewWithIdentifier:@"SegmentTableHeaderView"];
    UIFont *font = [UIFont scaledSystemFontOfSize:14. weight:UIFontWeightSemibold];
    [headerView.segmentControl setTitleTextAttributes:@{NSForegroundColorAttributeName : [UIColor colorNamed:ACColorNameTextColorPrimary], NSFontAttributeName : font} forState:UIControlStateSelected];
    [headerView.segmentControl setTitleTextAttributes:@{NSForegroundColorAttributeName : [UIColor colorNamed:ACColorNameTextColorPrimary], NSFontAttributeName : font} forState:UIControlStateNormal];
    [headerView.segmentControl setTitle:OALocalizedString(@"shared_string_instructions") forSegmentAtIndex:0];
    [headerView.segmentControl setTitle:OALocalizedString(@"shared_string_analysis") forSegmentAtIndex:1];
    [headerView.segmentControl removeTarget:nil action:NULL forControlEvents:UIControlEventValueChanged];
    [headerView.segmentControl addTarget:self action:@selector(segmentChanged:) forControlEvents:UIControlEventValueChanged];
    [headerView.segmentControl setSelectedSegmentIndex:_selectedTab == EOAOARouteDetailsViewControllerModeInstructions ? 0 : 1];
    return headerView;
}

- (void) populateInstructionsTabCells:(NSInteger &)section
{
    _instructionsTabData = [NSMutableDictionary dictionary];
    NSMutableArray<UITableViewCell *> *cells = [NSMutableArray array];
    
    OARouteCalculationResult *route = [self.routingHelper getRoute];
    NSArray<OARouteDirectionInfo *> *routeDirections = [route getRouteDirections];
    NSArray<OARouteDirectionItem *> *items = [OARouteDirectionItem buildRouteDirectionItems:routeDirections
                                                                      intermediatePointInfos:[route getIntermediatePointInfos]
                                                                          intermediatePoints:[[OATargetPointsHelper sharedInstance] getIntermediatePointsNavigation]];
    for (OARouteDirectionItem *item in items)
    {
        UITableViewCell *cell = item.isIntermediate
            ? [self getIntermediatePointCell:item]
            : [self getRouteDirectionCell:item.directionIndex model:item.direction directionsInfo:routeDirections];
        [cells addObject:cell];
    }

    [_instructionsTabData setObject:cells forKey:@(section++)];
}

- (UITableViewCell *) getIntermediatePointCell:(OARouteDirectionItem *)item
{
    RouteInfoListItemCell *cell = [self.tableView dequeueReusableCellWithIdentifier:[RouteInfoListItemCell reuseIdentifier]];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    [cell setLeftTurnIconDrawable:nil];
    [cell setLeftImageViewWithImage:[UIImage imageNamed:ACImageNameListIntermediate]];
    [cell setBottomLanesImageWithImage:nil];

    [cell setTopLeftLabelWithText:[NSString stringWithFormat:OALocalizedString(@"intermediate_point"), @(item.intermediateIndex + 1).stringValue]];
    [cell setTopLeftLabelWithFont:[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]];

    OARTargetPoint *point = item.targetPoint;
    NSString *pointName = @"";
    if (point)
        pointName = [point getOnlyName].length > 0 ? [point getOnlyName] : [OAPointDescription getLocationNamePlain:[point getLatitude] lon:[point getLongitude]];
    [cell setBottomLabelWithText:pointName];

    OAIntermediatePointInfo *info = item.intermediatePointInfo;
    NSString *distance = [OAOsmAndFormatter getFormattedDistance:info.distance withParams:[OsmAndFormatterParams useLowerBounds]];
    NSString *time = [OAOsmAndFormatter getFormattedTimeInterval:info.time shortFormat:YES];
    [cell setTopRightLabelWithText:[NSString stringWithFormat:@"%@ • %@", distance, time]];
    return cell;
}

- (UITableViewCell *) getRouteDirectionCell:(NSInteger)directionInfoIndex model:(OARouteDirectionInfo *)model directionsInfo:(NSArray<OARouteDirectionInfo *> *)directionsInfo
{
    RouteInfoListItemCell *cell = [self.tableView dequeueReusableCellWithIdentifier:[RouteInfoListItemCell reuseIdentifier]];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    OATurnDrawable *turnDrawable = [[OATurnDrawable alloc] initWithMini:NO themeColor:EOATurnDrawableThemeColorSystem];
    [turnDrawable setTurnType:model.turnType];
    turnDrawable.textColor = [UIColor colorNamed:ACColorNameWidgetValueColor];
    
    CGFloat size = MAX(turnDrawable.pathForTurn.bounds.origin.x + turnDrawable.pathForTurn.bounds.size.width,
                       turnDrawable.pathForTurn.bounds.origin.y + turnDrawable.pathForTurn.bounds.size.height);
    turnDrawable.frame = CGRectMake(0, 0, size, size);
    [turnDrawable setClr:[UIColor colorNamed:ACColorNameTextColorPrimary]];
    [turnDrawable setNeedsDisplay];
    [cell setLeftTurnIconDrawable:turnDrawable];
    [cell setLeftImageViewWithImage:turnDrawable.toUIImage];
    
    OASKotlinIntArray *lanes = model.turnType.lanes;
    if (lanes != nil && lanes.size > 0)
    {
        OALanesDrawable *_lanesDrawable = [[OALanesDrawable alloc] initWithScaleCoefficient:1];
        _lanesDrawable.boldStroke = NO;
        [_lanesDrawable setTurnLanes:lanes];
        _lanesDrawable.turnLanesTag = model.turnLanesTag;
        _lanesDrawable.busLanes = model.busLanes;
        [_lanesDrawable updateBounds];
        _lanesDrawable.frame = CGRectMake(0, 0, _lanesDrawable.width, _lanesDrawable.height);
        [_lanesDrawable setNeedsDisplay];
        [cell setBottomLanesImageWithImage:_lanesDrawable.toUIImage];
    }
    else
    {
        [cell setBottomLanesImageWithImage:nil];
    }
    
    NSString *segmentDescription = [model getDescriptionRoutePart];
    [cell setBottomLabelWithText:segmentDescription];
    
    if (model.distance > 0)
    {
        NSString *segmentDistanceLabelText = [OAOsmAndFormatter getFormattedDistance:model.distance withParams:[OsmAndFormatterParams useLowerBounds]];
        [cell setTopLeftLabelWithText:segmentDistanceLabelText];
        [cell setTopLeftLabelWithFont:[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]];
        
        OACumulativeInfo *cumulativeInfo = [OACumulativeInfo getRouteDirectionCumulativeInfo:directionInfoIndex + 1 routeDirections:directionsInfo];
        NSString *distance = [OAOsmAndFormatter getFormattedDistance:cumulativeInfo.distance withParams:[OsmAndFormatterParams useLowerBounds]];
        NSString *time = [OAOsmAndFormatter getFormattedTimeInterval:cumulativeInfo.time shortFormat:YES];
        [cell setTopRightLabelWithText:[NSString stringWithFormat:@"%@ • %@", distance, time]];
    }
    else
    {
        if (!segmentDescription || segmentDescription.length == 0)
        {
            BOOL isLastCell = directionInfoIndex == (directionsInfo.count - 1);
            if (isLastCell)
            {
                RouteInfoSector routeInfoSector = RouteInfoSectorStraight;
                RouteInfoDestinationSector *routeInfoDestinationSector = [[RouteInfoDestinationSector alloc] initWithSector:routeInfoSector distance:model.distance];
                
                NSArray<CLLocation *> *locationPoints = [OARoutingHelper sharedInstance].getRoute.getRouteLocations;
                if (locationPoints.count > 1)
                {
                    CLLocation *prevPrevLocation = locationPoints[locationPoints.count - 2];
                    CLLocation *prevLocation = locationPoints[locationPoints.count - 1];
                    CLLocation *destinationLocation = [[OARoutingHelper sharedInstance] getFinalLocation];
                    
                    double distanceToDestination = [prevLocation distanceFromLocation:destinationLocation];
                    routeInfoDestinationSector.distance = distanceToDestination;
                    if (distanceToDestination > 3.0)
                    {
                        double routeBearing = [prevPrevLocation bearingTo:prevLocation];
                        double bearing = [prevLocation bearingTo:destinationLocation];
                        double diff = -degreesDiff(routeBearing, bearing);
                        routeInfoSector = [self determineSectorForBearing:diff];
                    }
                    else
                    {
                        routeInfoSector = [self determineSectorForBearing:0];
                    }
                    routeInfoDestinationSector.sector = routeInfoSector;
                }
                [cell setLeftImageViewWithImage:routeInfoDestinationSector.getImage];
                [cell setTopLeftLabelWithText:routeInfoDestinationSector.getTitle];
                [cell setBottomLabelWithText:routeInfoDestinationSector.getDescriptionRoute];
                [cell setBottomLanesImageWithImage:nil];
                [cell setLeftTurnIconDrawable:nil];
            }
            else
            {
                [cell setTopLeftLabelWithText:OALocalizedString(@"arrived_at_intermediate_point")];
            }
            [cell setTopLeftLabelWithFont:[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]];
            [cell setTopRightLabelWithText:@""];
        } else {
            [cell setBottomLabelWithText:@""];
        }
    }
    
    return cell;
}

- (RouteInfoSector)determineSectorForBearing:(double)bearing
{
    if (bearing >= -180 && bearing < -60)
    {
        return RouteInfoSectorLeft;
    }
    else if (bearing >= 60 && bearing <= 180)
    {
        return RouteInfoSectorRight;
    }
    // bearing >= -60 && bearing < 60 is Straight
    return RouteInfoSectorStraight;
}

- (void) populateAnalysisTabCells:(NSInteger &)section
{
    _analysisTabData = [NSMutableDictionary dictionary];
    [self populateMainGraphSection:_analysisTabData section:section];
    [self populateElevationSection:_analysisTabData section:section];
    [self populateStatistics:_analysisTabData section:section];
}

- (void)populateMainGraphSection:(NSMutableDictionary *)dataArr section:(NSInteger &)section 
{
    NSArray *nib = [[NSBundle mainBundle] loadNibNamed:ElevationChartCell.reuseIdentifier owner:self options:nil];
    ElevationChartCell *routeStatsCell = (ElevationChartCell *)[nib objectAtIndex:0];
    routeStatsCell.selectionStyle = UITableViewCellSelectionStyleNone;
    routeStatsCell.separatorInset = UIEdgeInsetsMake(0., CGFLOAT_MAX, 0., 0.);
    routeStatsCell.chartView.delegate = self;

    BOOL useHours = (self.analysis.timeSpan / 3600000) > 0;
    [GpxUIHelper setupElevationChartWithChartView:routeStatsCell.chartView
                                        topOffset:20
                                     bottomOffset:4
                              useGesturesAndScale:YES
                                    showXInMarker:NO
                                        startTime:self.analysis.startTime
                                         useHours:useHours];

    [GpxUIHelper refreshRouteLineChartWithChartView:routeStatsCell.chartView
                                           analysis:self.analysis
                                          firstType:GPXDataSetTypeAltitude
                                         secondType:GPXDataSetTypeSlope
                                           axisType:_selectedXAxisMode];
    
    BOOL hasSlope = routeStatsCell.chartView.lineData.dataSetCount > 1;
    
    self.statisticsChart = routeStatsCell.chartView;
    [_chartSynchronizer setPrimaryChart:self.statisticsChart];
    UITableViewCell *analyzeBtnCell = [self getAnalyzeButtonCell];
    for (UIGestureRecognizer *recognizer in self.statisticsChart.gestureRecognizers)
    {
        [recognizer addTarget:self action:@selector(onChartGesture:)];
    }
    
    if (hasSlope)
    {
        OARouteStatisticsModeCell *modeCell = [self.tableView dequeueReusableCellWithIdentifier:[OARouteStatisticsModeCell reuseIdentifier]];
        modeCell.selectionStyle = UITableViewCellSelectionStyleNone;
        [modeCell.modeButton setTitle:[NSString stringWithFormat:@"%@/%@", OALocalizedString(@"altitude"), OALocalizedString(@"shared_string_slope")] forState:UIControlStateNormal];
        [modeCell.modeButton addTarget:self action:@selector(onStatsModeButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
        [modeCell.iconButton addTarget:self action:@selector(onStatsModeButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
        [modeCell.rightModeButton setTitle:OALocalizedString(@"shared_string_distance") forState:UIControlStateNormal];
        [modeCell.rightModeButton addTarget:self action:@selector(onStatsModeButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
        [modeCell.rightIconButton addTarget:self action:@selector(onStatsModeButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
        modeCell.separatorInset = UIEdgeInsetsMake(0., CGFLOAT_MAX, 0., 0.);
        
        [dataArr setObject:@[modeCell, routeStatsCell, analyzeBtnCell] forKey:@(section++)];
    }
    else
    {
        [dataArr setObject:@[routeStatsCell, analyzeBtnCell] forKey:@(section++)];
    }
}

- (void)populateElevationSection:(NSMutableDictionary *)dataArr section:(NSInteger &)section {
    OARouteInfoAltitudeCell *altCell = [self.tableView dequeueReusableCellWithIdentifier:[OARouteInfoAltitudeCell reuseIdentifier]];
    altCell.avgAltitudeTitle.text = OALocalizedString(@"average_altitude");
    altCell.altRangeTitle.text = OALocalizedString(@"altitude_range");
    altCell.ascentTitle.text = OALocalizedString(@"gpx_ascent");
    altCell.descentTitle.text = OALocalizedString(@"gpx_descent");
    
    altCell.avgAltitudeValue.text = [OAOsmAndFormatter getFormattedAlt:self.analysis.avgElevation];
    altCell.altRangeValue.text = [NSString stringWithFormat:@"%@ - %@", [OAOsmAndFormatter getFormattedAlt:self.analysis.minElevation], [OAOsmAndFormatter getFormattedAlt:self.analysis.maxElevation]];
    altCell.ascentValue.text = [OAOsmAndFormatter getFormattedAlt:self.analysis.diffElevationUp];
    altCell.descentValue.text = [OAOsmAndFormatter getFormattedAlt:self.analysis.diffElevationDown];
    
    [dataArr setObject:@[altCell] forKey:@(section++)];
}

- (void)populateStatistics:(NSMutableDictionary *)dataArr section:(NSInteger &)section {
    NSArray<OASRouteSegmentResult *> *originalRoute = self.routingHelper.getRoute.getOriginalRoute;
    if (originalRoute.count > 0)
    {
        NSArray<OARouteStatistics *> *routeInfo = [OARouteStatisticsHelper calculateRouteStatistic:originalRoute];
        for (OARouteStatistics *stat in routeInfo)
        {
            OARouteInfoCell *cell = [self.tableView dequeueReusableCellWithIdentifier:[OARouteInfoCell reuseIdentifier]];
            cell.detailsButton.tag = section;
            [cell.detailsButton addTarget:self action:@selector(detailsButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
            cell.titleView.text = [OAUtilities getLocalizedRouteInfoProperty:stat.name];
            [cell.detailsButton setTitle:OALocalizedString(@"rendering_category_details") forState:UIControlStateNormal];
            cell.barChartView.delegate = self;
            [GpxUIHelper refreshRouteBarChartWithChartView:cell.barChartView
                                                statistics:stat
                                                  analysis:self.analysis
                                                 nightMode:[OAAppSettings sharedManager].isAppMapNightMode];
            [_chartSynchronizer registerBarChart:cell.barChartView];
            
            for (UIGestureRecognizer *recognizer in cell.barChartView.gestureRecognizers)
            {
                [recognizer addTarget:self action:@selector(onChartGesture:)];
            }
            
            cell.separatorInset = UIEdgeInsetsMake(0., CGFLOAT_MAX, 0., 0.);
            
            OARouteInfoLegendCell *legend = [self.tableView dequeueReusableCellWithIdentifier:[OARouteInfoLegendCell reuseIdentifier]];
            
            for (NSString *key in stat.partition)
            {
                OARouteSegmentAttribute *segment = stat.partition[key];
                NSString *title = [stat.name isEqualToString:@"routeInfo_steepness"] && ![segment.getUserPropertyName isEqualToString:kUndefinedAttr] ? segment.getUserPropertyName : OALocalizedString([NSString stringWithFormat:@"rendering_attr_%@_name", segment.getUserPropertyName]);
                OARouteInfoLegendItemView *item = [[OARouteInfoLegendItemView alloc] initWithTitle:title color:UIColorFromARGB(segment.color) distance:[OAOsmAndFormatter getFormattedDistance:segment.distance]];
                [_chartSynchronizer registerLegendItem:item propertyName:key chart:cell.barChartView];
                [legend.legendStackView addArrangedSubview:item];
            }
            [dataArr setObject:@[cell, legend] forKey:@(section++)];
        }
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
        _types = @[@(GPXDataSetTypeAltitude), @(GPXDataSetTypeSlope)];
    
    if (_selectedXAxisMode != GPXDataSetAxisTypeDistance && _selectedXAxisMode != GPXDataSetAxisTypeTime && _selectedXAxisMode != GPXDataSetAxisTypeTimeOfDay)
        _selectedXAxisMode = GPXDataSetAxisTypeDistance;
    
    _mapView = [OARootViewController instance].mapPanel.mapViewController.mapView;
    _cachedYViewPort = _mapView.viewportYScale;
    
    NSMutableDictionary *dataArr = [NSMutableDictionary new];
    NSInteger section = 0;
    
    // this first cell with tab selector was added as a view to the tableview header to avoid showing the first tableview separator above it.
    self.tableView.tableHeaderView = [self getTabSelectorView];
    
    if (_selectedTab == EOAOARouteDetailsViewControllerModeInstructions)
    {
        if (!_instructionsTabData)
            [self populateInstructionsTabCells:section];
        [dataArr addEntriesFromDictionary:_instructionsTabData];
    }
    else if (_selectedTab == EOAOARouteDetailsViewControllerModeAnalysis)
    {
        if (!_analysisTabData)
            [self populateAnalysisTabCells:section];
        [dataArr addEntriesFromDictionary:_analysisTabData];
    }

    _data = [NSDictionary dictionaryWithDictionary:dataArr];
}

- (void) restoreMapViewPort
{
    [[OARootViewController instance].mapPanel.mapViewController setViewportScaleX:kViewportScale y:_cachedYViewPort];
}

- (void) adjustViewPort:(BOOL)landscape
{
    OAMapPanelViewController *mapPanel = [OARootViewController instance].mapPanel;
    if (!self.delegate)
        return;
    if (!landscape)
    {
        if (self.delegate.isInFullMode)
            [mapPanel.mapViewController setViewportScaleY:VIEWPORT_FULL_SCALE];
        else if (!self.delegate.isInFullScreenMode && !self.delegate.isInFullMode)
            [mapPanel.mapViewController setViewportScaleY:VIEWPORT_MINIMIZED_SCALE];
        [mapPanel.mapViewController setViewportScaleX:kViewportScale];
    }
    else
    {
        [mapPanel.mapViewController setViewportScaleX:kViewportBottomScale y:_cachedYViewPort];
    }
}

- (BOOL)hasControlButtons
{
    return NO;
}

- (BOOL) needsMapRuler
{
    return YES;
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
    return [self.class getFormattedDistTimeString];
}

- (NSAttributedString *) getAdditionalInfoStr
{
    NSMutableAttributedString *attrDescription =
    [[NSMutableAttributedString alloc] initWithAttributedString:[self.class getFormattedElevationString:self.analysis]];
    if (_emission)
    {
        NSString *emission = [NSString stringWithFormat:@"    |    %@", _emission];
        [attrDescription addString:emission fontWeight:UIFontWeightRegular size:15.];
        [attrDescription setColor:[UIColor colorNamed:ACColorNameTextColorSecondary] forString:emission];
    }
    return attrDescription;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.tableView.separatorColor = [SeparatorAppearance color];

    OAEmissionHelper *emissionHelper = [OAEmissionHelper sharedInstance];
    OAMotorType *motorType = [emissionHelper getMotorTypeForMode:[self.routingHelper getAppMode]];
    if (motorType)
        [emissionHelper getEmission:motorType meters:[self.routingHelper getLeftDistance] listener:self];
    
    [self setupRouteInfo];
    
    _selectedTab = EOAOARouteDetailsViewControllerModeInstructions;
    _expandedSections = [NSMutableSet new];
    _chartSynchronizer = [RouteChartSynchronizer new];
    [self registerCells];
    [self generateData];
    
    _tableView.delegate = self;
    _tableView.dataSource = self;
    _tableView.contentInset = UIEdgeInsetsMake(0., 0., [self getToolBarHeight], 0.);
    [_tableView setScrollEnabled:NO];
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.estimatedRowHeight = 125.;
    
    CGRect bottomDividerFrame = _bottomToolBarDividerView.frame;
    bottomDividerFrame.size.height = [SeparatorAppearance thicknessForView:self.bottomToolBarDividerView];
    _bottomToolBarDividerView.frame = bottomDividerFrame;
    
    [self setupShareMenu];
    
    if (self.delegate)
        [self.delegate requestHeaderOnlyMode];
}

- (void) setupRouteInfo
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.delegate)
            [self.delegate contentChanged];
    });
}

- (void) setupToolBarButtonsWithWidth:(CGFloat)width
{
    CGFloat w = width - 32.0 - OAUtilities.getLeftMargin;
    CGRect leftBtnFrame = _cancelButton.frame;
    CGRect rightBtnFrame = _startButton.frame;

    if (_startButton.isDirectionRTL)
    {
        rightBtnFrame.origin.x = 16.0 + OAUtilities.getLeftMargin;
        rightBtnFrame.size.width = w / 2 - 8;
        
        leftBtnFrame.origin.x = CGRectGetMaxX(rightBtnFrame) + 16.;
        leftBtnFrame.size.width = rightBtnFrame.size.width;
        
        _cancelButton.frame = leftBtnFrame;
        _startButton.frame = rightBtnFrame;
    }
    else
    {
        leftBtnFrame.origin.x = 16.0 + OAUtilities.getLeftMargin;
        leftBtnFrame.size.width = w / 2 - 8;
        _cancelButton.frame = leftBtnFrame;
        
        rightBtnFrame.origin.x = CGRectGetMaxX(leftBtnFrame) + 16.;
        rightBtnFrame.size.width = leftBtnFrame.size.width;
        _startButton.frame = rightBtnFrame;
    }
    
    _cancelButton.layer.cornerRadius = 9.;
    [self setupButtonAppearance:_startButton iconName:ACImageNameIcCustomNavigationArrow color:[UIColor colorNamed:ACColorNameButtonTextColorPrimary]];
}

- (void) setupButtonAppearance:(UIButton *) button iconName:(NSString *)iconName color:(UIColor *)color
{
    button.layer.cornerRadius = 9.;
    [button setImage:[UIImage templateImageNamed:iconName] forState:UIControlStateNormal];
    [button setTintColor:color];
}

- (void)setupShareMenu
{
    __weak __typeof(self) weakSelf = self;
    UIAction *shareFileAction = [UIAction actionWithTitle:OALocalizedString(@"share_as_file")
                                                    image:[UIImage imageNamed:ACImageNameIcCustomFileRouting]
                                               identifier:nil
                                                  handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf onShareAsFilePressed];
    }];
    UIAction *shareLinkAction = [UIAction actionWithTitle:OALocalizedString(@"share_link")
                                                    image:[UIImage imageNamed:ACImageNameIcCustomLink]
                                               identifier:nil
                                                  handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf onShareAsLinkPressed];
    }];
    self.doneButton.menu = [UIMenu menuWithTitle:@"" children:@[shareFileAction, shareLinkAction]];
    self.doneButton.showsMenuAsPrimaryAction = YES;
}

- (void)refreshContent
{
    NSInteger contentSectionNumber = 1;
    [_chartSynchronizer reset];
    [self populateInstructionsTabCells:contentSectionNumber];
    [self populateAnalysisTabCells:contentSectionNumber];
    [self generateData];
    [self.tableView reloadData];
}

- (UIView *) getTopView
{
    return self.navBar;
}

- (UIView *) getMiddleView
{
    return self.contentView;
}

- (UIView *)getBottomView
{
    return self.bottomToolBarView;
}

- (CGFloat)getToolBarHeight
{
    return twoButtonsBottmomSheetHeight;
}

- (CGFloat)getNavBarHeight
{
    return defaultNavBarHeight;
}

- (CGFloat)additionalContentOffset
{
    return [self isLandscapeIPadAware] ? 0.0 : kAdditionalRouteDetailsOffset;
}

- (BOOL) showTopViewInFullscreen
{
    return YES;
}

- (BOOL) hasTopToolbar
{
    return YES;
}

- (BOOL)hasBottomToolbar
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
    return YES;
}

- (BOOL)supportFullMenu
{
    return NO;
}

- (BOOL)offerMapDownload
{
    return NO;
}

- (ETopToolbarType) topToolbarType
{
    return ETopToolbarTypeFixed;
}

- (void)onMenuDismissed
{
    [super onMenuDismissed];
    [[OARootViewController instance].mapPanel.mapViewController.mapLayers.routeMapLayer hideCurrentStatisticsLocation];
    [self restoreMapViewPort];
}

- (void) applyLocalization
{
    self.titleView.text = OALocalizedString(@"layer_route");
    [self.doneButton setTitle:nil forState:UIControlStateNormal];
    [self.doneButton setImage:[UIImage imageNamed:ACImageNameIcCustomExportOutlined] forState:UIControlStateNormal];
    self.doneButton.accessibilityLabel = OALocalizedString(@"shared_string_share");
    [self.cancelButton setTitle:OALocalizedString(@"shared_string_cancel") forState:UIControlStateNormal];
    [self.startButton setTitle:OALocalizedString(@"shared_string_control_start") forState:UIControlStateNormal];
}

- (CGFloat)contentHeight
{
    return _tableView.contentSize.height;
}

- (UIStatusBarStyle)preferredStatusBarStyle
{
    return UIStatusBarStyleDefault;
}

- (void)onSectionPressed:(NSIndexPath *)indexPath {
    NSArray *sectionData = _data[@(indexPath.section)];
    OARouteInfoCell *cell = sectionData[indexPath.row];
    [cell onDetailsPressed];
    [_tableView performBatchUpdates:^{
        if ([_expandedSections containsObject:@(indexPath.section)])
        {
            [_expandedSections removeObject:@(indexPath.section)];
            [_tableView deleteRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:indexPath.row + 1 inSection:indexPath.section]] withRowAnimation:UITableViewRowAnimationFade];
        }
        else
        {
            [_expandedSections addObject:@(indexPath.section)];
            [_tableView insertRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:indexPath.row + 1 inSection:indexPath.section]] withRowAnimation:UITableViewRowAnimationFade];
        }
    } completion:^(BOOL finished) {
        self.tableView.tableHeaderView = [self getTabSelectorView];
        [self.delegate contentHeightChanged:_tableView.contentSize.height];
    }];
}

- (void) detailsButtonPressed:(id)sender
{
    if ([sender isKindOfClass:UIButton.class])
    {
        UIButton *button = (UIButton *) sender;
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:0 inSection:button.tag];
        [self onSectionPressed:indexPath];
    }
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext>  _Nonnull context) {
        _tableView.contentInset = UIEdgeInsetsMake(0., 0., [self getToolBarHeight], 0.);
        if (self.delegate)
            [self.delegate contentChanged];
    } completion:^(id<UIViewControllerTransitionCoordinatorContext>  _Nonnull context) {
        [self adjustViewPort:[self isLandscapeIPadAware]];
    }];
}

- (void) openRouteDetailsGraph
{
    if (self.trackItem)
    {
        [[OARootViewController instance].mapPanel openTargetViewWithRouteDetailsGraph:self.gpx
                                                                            trackItem:self.trackItem
                                                                             analysis:self.analysis
                                                                              segment:self.segment
                                                                     menuControlState:nil];
    }
    else
    {
        [[OARootViewController instance].mapPanel openNewTargetViewWithRouteDetailsGraph:self.gpx
                                                                                analysis:self.analysis
                                                                                 segment:self.segment
                                                                        menuControlState:nil
                                                                                 isRoute:YES];
    }
  
}

- (void)onChartGesture:(UIGestureRecognizer *)recognizer
{
    if (([recognizer isKindOfClass:UIPinchGestureRecognizer.class] ||
         ([recognizer isKindOfClass:UITapGestureRecognizer.class] && ((UITapGestureRecognizer *)recognizer).nsuiNumberOfTapsRequired == 2))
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

- (void) onStatsModeButtonPressed:(id)sender
{
    BOOL isYAxisMode = YES;
    NSArray *statsSection = _data[@(kStatsSection)];
    if (statsSection.count > 0)
    {
        OARouteStatisticsModeCell *statsModeCell = statsSection[0];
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

- (void)onShareAsFilePressed
{
    OARootViewController *rootVC = [OARootViewController instance];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setDateFormat:@"yyyy-MM-dd"];
    NSString *title = [NSString stringWithFormat:@"_%@_.gpx", [formatter stringFromDate:[NSDate date]]];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:title];
    [formatter setLocale:[NSLocale localeWithLocaleIdentifier:@"en_US"]];
    [formatter setDateFormat:@"yyyy-MM-dd_HH-mm_EEE"];
    OASGpxFile *gpxFile = [OARoutingHelper.sharedInstance generateGPXFileWithRoute:[formatter stringFromDate:[NSDate date]]];
    if (!gpxFile)
        return;
    
    gpxFile.tracks.firstObject.name = [formatter stringFromDate:[NSDate date]];
    
    OASKFile *filePathToSaveGPX = [[OASKFile alloc] initWithFilePath:path];
    // save to disk
    [[OASGpxUtilities shared] writeGpxFileFile:filePathToSaveGPX gpxFile:gpxFile];
    NSURL* url = [NSURL fileURLWithPath:path];

    if (OAUtilities.isIPhone)
        [rootVC showActivity:@[url] applicationActivities:@[[[OASaveGpxToTripsActivity alloc] init]] excludedActivityTypes:nil sourceView:nil sourceRect:CGRectZero barButtonItem:nil permittedArrowDirections:UIPopoverArrowDirectionAny completionWithItemsHandler:nil];
    else
        [rootVC showActivity:@[url] applicationActivities:@[[[OASaveGpxToTripsActivity alloc] init]] excludedActivityTypes:nil sourceView:_doneButton sourceRect:_doneButton.bounds barButtonItem:nil permittedArrowDirections:UIPopoverArrowDirectionAny completionWithItemsHandler:nil];
}

- (void)onShareAsLinkPressed
{
    NSString *routeUrl = [RouteDeepLinkBuilder generateRouteUrl];
    if (routeUrl.length == 0)
        return;

    OARootViewController *rootVC = [OARootViewController instance];
    if (OAUtilities.isIPhone)
        [rootVC showActivity:@[routeUrl] sourceView:nil barButtonItem:nil completionWithItemsHandler:nil];
    else
        [rootVC showActivity:@[routeUrl] sourceView:_doneButton barButtonItem:nil completionWithItemsHandler:nil];
}

- (IBAction)buttonCancelPressed:(id)sender
{
    [[OARootViewController instance].mapPanel showRouteInfo];
}

- (IBAction)buttonGoPressed:(id)sender
{
    OAMapPanelViewController *mapPanel = [OARootViewController instance].mapPanel;
    [mapPanel hideContextMenu];
    [mapPanel startNavigation];
}

- (IBAction)cancelPressed:(id)sender
{
    OAMapPanelViewController *mapPanel = [OARootViewController instance].mapPanel;
    [mapPanel hideContextMenu];
    [mapPanel stopNavigation];
}

- (void) segmentChanged:(id)sender
{
    UISegmentedControl *segment = (UISegmentedControl*)sender;
    if (segment)
    {
        _selectedTab = (EOAOARouteDetailsViewControllerMode) segment.selectedSegmentIndex;
        [self generateData];
        [self.tableView reloadData];
    }
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return _data.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if (_selectedTab == EOAOARouteDetailsViewControllerModeAnalysis && section > 1)
    {
        return ((NSArray *)_data[@(section)]).count - ([_expandedSections containsObject:@(section)] ? 0 : 1);
    }
    return ((NSArray *)_data[@(section)]).count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    return 0.001;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    if (_selectedTab == EOAOARouteDetailsViewControllerModeInstructions && section == 0)
        return OALocalizedString(@"step_by_step");
    return @" ";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    return _data[@(indexPath.section)][indexPath.row];
}


#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (_selectedTab == EOAOARouteDetailsViewControllerModeAnalysis && indexPath.section > 1 && indexPath.row == 0)
        [self onSectionPressed:indexPath];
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

    [[OARootViewController instance].mapPanel.mapViewController.mapLayers.routeMapLayer hideCurrentStatisticsLocation];
    [_chartSynchronizer clearSynchronizedHighlights];
}

- (void)chartValueSelected:(ChartViewBase *)chartView entry:(ChartDataEntry *)entry highlight:(ChartHighlight *)highlight
{
    if (chartView != self.statisticsChart)
        return;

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

- (void)chartScaled:(ChartViewBase *)chartView scaleX:(CGFloat)scaleX scaleY:(CGFloat)scaleY
{
    if ([chartView isKindOfClass:BarLineChartViewBase.class])
        [_chartSynchronizer syncViewPortFrom:(BarLineChartViewBase *)chartView];
}

- (void)chartTranslated:(ChartViewBase *)chartView dX:(CGFloat)dX dY:(CGFloat)dY
{
    if ([chartView isKindOfClass:BarLineChartViewBase.class])
        [_chartSynchronizer syncViewPortFrom:(BarLineChartViewBase *)chartView];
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
    NSArray *statsSection = _data[@(kStatsSection)];
    if (statsSection.count > 1)
    {
        OARouteStatisticsModeCell *statsModeCell = statsSection[0];
        ElevationChartCell *graphCell = statsSection[1];
        [self.trackChartHelper changeChartTypes:_types
                              selectedXAxisMode:_selectedXAxisMode
                                          chart:graphCell.chartView
                                       analysis:self.analysis
                                  statsModeCell:statsModeCell
                         overrideIsGeneralTrack:YES
                         useRouteDistanceLayout:YES];
        [_chartSynchronizer setPrimaryChart:graphCell.chartView];
    }
}

#pragma mark - OAEmissionHelperListener

- (void)onSetupEmission:(NSString *)result
{
    _emission = result;
    [[OARootViewController instance].mapPanel updateTargetDescriptionLabel];
}

@end
