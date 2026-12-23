//
//  OATrackSegmentsBottomSheetViewController.m
//  OsmAnd
//
//  Created by Paul on 31.10.2020.
//  Copyright © 2020 OsmAnd. All rights reserved.
//

#import "OATrackSegmentsViewController.h"
#import "OAOpenAddTrackViewController.h"
#import "Localization.h"
#import "OAColors.h"
#import "OAApplicationMode.h"
#import "OAGPXTrackCell.h"
#import "OASimpleTableViewCell.h"
#import "OAGPXDatabase.h"
#import "OsmAndApp.h"
#import "OARoutingHelper.h"
#import "OARoutePreferencesParameters.h"
#import "OARouteProvider.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapActions.h"
#import "OAMeasurementEditingContext.h"
#import "OAGpxData.h"
#import "OATargetPointsHelper.h"
#import "OAGPXUIHelper.h"
#import "OAOsmAndFormatter.h"
#import "OASavingTrackHelper.h"
#import "OsmAndSharedWrapper.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"

static NSString * const kSegmentIndexKey = @"segmentIndex";
static NSString * const kTrackIndexKey = @"trackIndex";
static NSString * const kNestedKey = @"nested";
static const CGFloat kDefaultMargin = 20.;
static const CGFloat kNestedIndent = 28.;

@interface OATrackSegmentsViewController () <UITableViewDelegate, UITableViewDataSource>

@end

@implementation OATrackSegmentsViewController
{
    OASWptPt *_point;
    NSArray<NSDictionary *> *_data;
    
    OASGpxFile *_gpx;
    
    UIView *_tableHeaderView;
}

- (instancetype) initWithFile:(OASGpxFile *)gpx
{
    self = [super init];
    if (self)
    {
        _gpx = gpx;
        [self generateData];
    }
    return self;
}

- (instancetype) initWithFilepath:(NSString *)filepath isCurrentTrack:(BOOL)isCurrentTrack
{
    self = [super init];
    if (self)
    {
        if (isCurrentTrack) {
             _gpx = [OASavingTrackHelper.sharedInstance currentTrack];
        } else {
            OASKFile *file = [[OASKFile alloc] initWithFilePath:filepath];
            OASGpxFile *gpxFile = [OASGpxUtilities.shared loadGpxFileFile:file];
            _gpx = gpxFile;
        }
        [self generateData];
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    self.tableView.separatorInset = UIEdgeInsetsMake(0., 20., 0., 0.);
    self.cancelButton.hidden = NO;
    
    _tableHeaderView = [OAUtilities setupTableHeaderViewWithText:self.getLocalizedDescription font:kHeaderDescriptionFont textColor:[UIColor colorNamed:ACColorNameTextColorPrimary] isBigTitle:NO parentViewWidth:self.view.frame.size.width];
    self.tableView.tableHeaderView = _tableHeaderView;
    self.tableView.tableHeaderView.backgroundColor = [UIColor colorNamed:ACColorNameViewBg];
}

- (void) applyLocalization
{
    self.titleLabel.font = [UIFont scaledSystemFontOfSize:17 weight:UIFontWeightMedium];
    self.titleLabel.text = OALocalizedString(@"select_segment");
}

- (NSString *) getFileName
{
    NSString *fileName = nil;
    if (_gpx.path.length > 0)
        fileName = [_gpx.path.lastPathComponent stringByDeletingPathExtension];
    else if (_gpx.tracks.count > 0)
        fileName = _gpx.tracks.firstObject.name;
    
    if (fileName == nil || fileName.length == 0)
        fileName = OALocalizedString(@"shared_string_gpx_track");
    return fileName;
}

- (void) generateData
{
    NSMutableArray *data = [NSMutableArray new];
    NSString * fileName = [self getFileName];
    
    OAGPXDatabase *db = [OAGPXDatabase sharedDb];
    OASGpxDataItem *gpxData = [db getGPXItem:[OAUtilities getGpxShortPath:_gpx.path]];
    
    [data addObject:
     @{
         @"type" : [OAGPXTrackCell getCellIdentifier],
         @"title" : gpxData ? gpxData.gpxFileNameWithoutExtension : fileName,
         @"distance" : gpxData ? [OAOsmAndFormatter getFormattedDistance:gpxData.totalDistance] : @"",
         @"time" : gpxData ? [OAOsmAndFormatter getFormattedTimeInterval:gpxData.timeSpan / 1000 shortFormat:YES] : @"",
         @"wpt" : gpxData ? [NSString stringWithFormat:@"%d", gpxData.wptPoints] : @"",
         @"img" : ACImageNameIcCustomTrip
     }
     ];
    
    NSArray<OASTrack *> *tracks = [_gpx getTracksIncludeGeneralTrack:NO];
    BOOL groupByTracks = [self shouldGroupByTracks:tracks];
    NSInteger segmentIndex = 0;
    for (NSInteger trackIndex = 0; trackIndex < (NSInteger) tracks.count; trackIndex++)
    {
        OASTrack *track = tracks[trackIndex];
        NSArray<OASTrkSegment *> *segments = [self getNonEmptySegments:track];
        if (groupByTracks && segments.count > 0)
        {
            NSMutableDictionary *item = [self createItem:[OAGPXUIHelper getTrackName:_gpx track:track]
                                                    icon:ACImageNameIcCustomTrip
                                                distance:[OAGPXUIHelper getTrackDistance:track]
                                                    time:[OAGPXUIHelper getTrackTime:track]];
            item[kTrackIndexKey] = @(trackIndex);
            [data addObject:item];
        }
        for (NSInteger i = 0; i < (NSInteger) segments.count; i++)
        {
            NSInteger index = segmentIndex++;
            if (groupByTracks && segments.count == 1)
                continue;

            OASTrkSegment *segment = segments[i];
            NSString *title = groupByTracks
                ? [OAGPXUIHelper getSegmentTitle:segment segmentIdx:i]
                : [OAGPXUIHelper buildTrackSegmentName:_gpx track:track segment:segment];
            NSMutableDictionary *item = [self createItem:title
                                                    icon:@"ic_custom_join_segments"
                                                distance:[OAGPXUIHelper getSegmentDistance:segment]
                                                    time:[OAGPXUIHelper getSegmentTime:segment]];
            item[kSegmentIndexKey] = @(index);
            item[kNestedKey] = @(groupByTracks);
            [data addObject:item];
        }
    }

    _data = data;
}

- (NSString *) getLocalizedDescription
{
    return [NSString stringWithFormat:OALocalizedString(@"track_multiple_segments_select"), [[self getFileName] stringByAppendingPathExtension:@"gpx"]];
}

- (NSMutableDictionary *)createItem:(NSString *)title icon:(NSString *)icon distance:(double)distance time:(long)time
{
    NSMutableDictionary *item = [NSMutableDictionary new];
    item[@"title"] = title;
    item[@"type"] = [OASimpleTableViewCell getCellIdentifier];
    item[@"img"] = icon;
    NSString *description = [OAOsmAndFormatter getFormattedDistance:distance];
    if (time > 1)
        description = [NSString stringWithFormat:@"%@ • %@", description, [OAOsmAndFormatter getFormattedDuration:time / 1000]];
    item[@"description"] = description;
    return item;
}

- (NSArray<OASTrkSegment *> *)getNonEmptySegments:(OASTrack *)track
{
    NSMutableArray<OASTrkSegment *> *segments = [NSMutableArray array];
    for (OASTrkSegment *segment in track.segments)
    {
        if (segment.points.count > 0)
            [segments addObject:segment];
    }
    return segments;
}

- (BOOL)shouldGroupByTracks:(NSArray<OASTrack *> *)tracks
{
    NSInteger tracksCount = 0;
    BOOL hasMultipleSegments = NO;
    for (OASTrack *track in tracks)
    {
        NSUInteger segmentsCount = [self getNonEmptySegments:track].count;
        if (segmentsCount > 0)
            tracksCount++;
        if (segmentsCount > 1)
            hasMultipleSegments = YES;
    }
    return tracksCount > 1 && hasMultipleSegments;
}

#pragma mark - UITableViewDataSource

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    NSDictionary *item = _data[indexPath.row];
    NSString *type = item[@"type"];
    
    if ([type isEqualToString:[OAGPXTrackCell getCellIdentifier]])
    {
        OAGPXTrackCell* cell = nil;
        cell = [tableView dequeueReusableCellWithIdentifier:[OAGPXTrackCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAGPXTrackCell getCellIdentifier] owner:self options:nil];
            cell = (OAGPXTrackCell *)[nib objectAtIndex:0];
            cell.separatorInset = UIEdgeInsetsZero;
            [cell setRightButtonVisibility:NO];
            cell.distanceImageView.tintColor = UIColorFromRGB(color_tint_gray);
            cell.timeImageView.tintColor = UIColorFromRGB(color_tint_gray);
            cell.wptImageView.tintColor = UIColorFromRGB(color_tint_gray);
        }
        if (cell)
        {
            cell.contentView.preservesSuperviewLayoutMargins = NO;
            cell.contentView.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0., kDefaultMargin, 0., kDefaultMargin);
            cell.separatorInset = UIEdgeInsetsZero;
            cell.leftIconImageView.image = [UIImage imageNamed:item[@"img"]];
            cell.titleLabel.text = item[@"title"];
            cell.distanceLabel.text = item[@"distance"];
            cell.distanceImageView.hidden = !cell.distanceLabel.text || cell.distanceLabel.text.length == 0;
            cell.timeLabel.text = item[@"time"];
            cell.timeImageView.hidden = !cell.timeLabel.text || cell.timeLabel.text.length == 0;
            cell.wptLabel.text = item[@"wpt"];
            cell.wptImageView.hidden = !cell.wptLabel.text || cell.wptLabel.text.length == 0;
        }
        return cell;
    }
    else if ([type isEqualToString:[OASimpleTableViewCell getCellIdentifier]])
    {
        OASimpleTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OASimpleTableViewCell getCellIdentifier]];
        if (!cell)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASimpleTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OASimpleTableViewCell *) nib[0];
            [cell leftEditButtonVisibility:NO];
            cell.leftIconView.tintColor = [UIColor colorNamed:ACColorNameIconColorSelected];
        }
        CGFloat indent = [item[kNestedKey] boolValue] ? kNestedIndent : 0.;
        cell.contentView.preservesSuperviewLayoutMargins = NO;
        cell.contentView.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0., kDefaultMargin + indent, 0., kDefaultMargin);
        cell.separatorInset = UIEdgeInsetsMake(0., 70. + indent, 0., 0.);
        cell.leftIconView.image = [UIImage imageNamed:item[@"img"]];
        cell.titleLabel.text = item[@"title"];
        cell.descriptionLabel.text = item[@"description"];
        return cell;
    }
    return nil;
}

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

#pragma mark - UItableViewDelegate

- (void) tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    NSDictionary *item = _data[indexPath.row];
    NSNumber *segmentIndex = item[kSegmentIndexKey] ?: @(-1);
    NSNumber *trackIndex = item[kTrackIndexKey] ?: @(-1);
    [OAAppSettings.sharedManager.gpxRouteTrack set:trackIndex.intValue];
    if (self.delegate)
        [self.delegate onSegmentSelected:segmentIndex.integerValue gpx:_gpx];
    if (self.startNavigationOnSelect)
        [self startNavigation:segmentIndex.integerValue gpx:_gpx];
    
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void) startNavigation:(NSInteger)position gpx:(OASGpxFile *)gpx;
{
    [OAAppSettings.sharedManager.gpxRouteSegment set:position];

    [OARootViewController.instance.mapPanel.mapActions setGPXRouteParamsWithDocument:gpx path:gpx.path];
    [OARoutingHelper.sharedInstance recalculateRouteDueToSettingsChange];
    [[OATargetPointsHelper sharedInstance] updateRouteAndRefresh:YES];

    OAGPXRouteParamsBuilder *paramsBuilder = OARoutingHelper.sharedInstance.getCurrentGPXRoute;
    if (paramsBuilder)
    {
        [paramsBuilder setSelectedSegment:position];
        NSArray<CLLocation *> *ps = [paramsBuilder getPoints];
        if (ps.count > 0)
        {
            OATargetPointsHelper *tg = [OATargetPointsHelper sharedInstance];
            [tg clearStartPoint:NO];
            CLLocation *loc = ps.lastObject;
            [tg navigateToPoint:loc updateRoute:YES intermediate:-1];
        }
    }

    [OARootViewController.instance.mapPanel.mapActions stopNavigationWithoutConfirm];
    [OARootViewController.instance.mapPanel.mapActions enterRoutePlanningModeGivenGpx:gpx
                                                                      path:[gpx.path lastPathComponent]
                                                                      from:nil
                                                                  fromName:nil
                                            useIntermediatePointsByDefault:YES
                                                                showDialog:YES];
    [self dismissViewController];
}

- (void)onCancelButtonPressed
{
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
