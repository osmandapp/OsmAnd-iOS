#import <XCTest/XCTest.h>
#import "OAEditPointViewController.h"
#import "OAGpxWptEditingHandler.h"
#import "OAGPXAppearanceCollection.h"
#import "OADefaultFavorite.h"
#import "OsmAndApp.h"
#import "OsmAndSharedWrapper.h"
#import "Localization.h"
#import "OAColors.h"
#import "OAUtilities.h"
#import "OAGpxWptItem.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OARootViewController.h"
#import "OAAppSettings.h"
#import "OASavingTrackHelper.h"
#import "OATrackMenuHudViewController.h"
#import "OsmAnd_Maps-Swift.h"

@interface OAEditPointViewController (WaypointGroupSelectionTesting)
- (void)onItemSelected:(NSInteger)index;
- (void)onGroupSelected:(NSString *)name;
- (void)onGroupChanged:(NSString *)name;
- (void)setupGroups;
@end

@interface OATrackMenuHudViewController (WaypointGroupAppearanceTesting)
- (void)updateWaypointsData;
- (void)changeWaypointsGroup:(NSString *)groupName appearance:(WaypointsGroupAppearance *)appearance;
- (UIMenu *)createWaypointsGroupMenuForGroupName:(NSString *)groupName;
@end

@interface OAWaypointGroupSelectionTest : XCTestCase
@end

@implementation OAWaypointGroupSelectionTest

- (void)setUpWithCompletionHandler:(void (^)(NSError *))completion
{
    [super setUpWithCompletionHandler:^(NSError *error) {
        if (error)
            completion(error);
        else
            [self waitForApplicationUntil:[NSDate dateWithTimeIntervalSinceNow:90] completion:completion];
    }];
}

- (void)waitForApplicationUntil:(NSDate *)deadline completion:(void (^)(NSError *))completion
{
    if ([OsmAndApp instance].initialized)
    {
        [self preservePalette];
        completion(nil);
    }
    else if (deadline.timeIntervalSinceNow <= 0)
    {
        completion([NSError errorWithDomain:@"WaypointGroupTests" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Application initialization timed out"}]);
    }
    else
    {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 20), dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            [self waitForApplicationUntil:deadline completion:completion];
        });
    }
}


- (void)preservePalette
{
    OAGPXAppearanceCollection *appearance = [OAGPXAppearanceCollection sharedInstance];
    NSArray<OASPaletteItemSolid *> *originalItems = [appearance getAvailableColorsSortingByLastUsed];
    NSSet *originalIds = [NSSet setWithArray:[originalItems valueForKey:@"id"]];
    [self addTeardownBlock:^{
        for (OASPaletteItemSolid *item in [appearance getAvailableColorsSortingByLastUsed])
        {
            if (![originalIds containsObject:item.id])
                [appearance deleteColor:item];
        }
        for (OASPaletteItemSolid *item in originalItems)
            [[OsmAndApp instance].paletteRepository updatePaletteItemItem:item];
        NSArray *restoredItems = [appearance getAvailableColorsSortingByLastUsed];
        XCTAssertEqualObjects([NSSet setWithArray:[restoredItems valueForKey:@"id"]], originalIds);
        XCTAssertEqualObjects([restoredItems valueForKey:@"lastUsedTime"], [originalItems valueForKey:@"lastUsedTime"]);
    }];
}

- (UIColor *)unusedColor
{
    NSMutableSet *usedColors = [NSMutableSet new];
    for (OASPaletteItemSolid *item in [[OAGPXAppearanceCollection sharedInstance] getAvailableColorsSortingByLastUsed])
        [usedColors addObject:@(item.colorInt)];
    int value = (int)0xFF123456;
    while ([usedColors containsObject:@(value)])
        value++;
    return UIColorFromARGB(value);
}

- (OAEditPointViewController *)editorWithFile:(OASGpxFile *)file
{
    OAEditPointViewController *editor = [[OAEditPointViewController alloc] initWithLocation:CLLocationCoordinate2DMake(0, 0)
                                                                                   title:@"Waypoint"
                                                                                 address:@""
                                                                             customParam:nil
                                                                               pointType:EOAEditPointTypeWaypoint
                                                                         targetMenuState:nil
                                                                                     poi:nil
                                                                                 gpxFile:file
                                                                            targetObject:nil];
    [editor loadViewIfNeeded];
    return editor;
}

- (void)selectColor:(UIColor *)color editor:(OAEditPointViewController *)editor
{
    OASPaletteItemSolid *item = [[OAGPXAppearanceCollection sharedInstance] getColorItemWithValue:color.toARGBNumber];
    [editor setValue:item forKey:@"selectedColorItem"];
}

- (void)assertColor:(UIColor *)color editor:(OAEditPointViewController *)editor
{
    OASPaletteItemSolid *selected = [editor valueForKey:@"selectedColorItem"];
    XCTAssertEqual(selected.colorInt, color.toARGBNumber);
    NSArray *items = [editor valueForKey:@"sortedColorItems"];
    XCTAssertNotEqual([[OAGPXAppearanceCollection sharedInstance] indexOfColorItem:selected items:items], NSNotFound);
}

- (void)testRepeatedDefaultCardSelectionRestoresGroupColor
{
    OASGpxFile *file = [[OASGpxFile alloc] initWithAuthor:@"test"];
    OAEditPointViewController *editor = [self editorWithFile:file];
    for (UIColor *color in @[UIColor.blueColor, UIColor.greenColor])
    {
        [self selectColor:color editor:editor];
        [editor onItemSelected:0];
        [self assertColor:[OADefaultFavorite getDefaultColor] editor:editor];
    }
    XCTAssertEqual(file.getPointsList.count, 0);
}

- (void)testCardsAndListApplyGroupMetadataInsteadOfPointColor
{
    OASGpxFile *file = [[OASGpxFile alloc] initWithAuthor:@"test"];
    OASWptPt *point = [[OASWptPt alloc] init];
    point.category = @"Blue";
    [point setColorColor:[[OASInt alloc] initWithInt:UIColor.redColor.toARGBNumber]];
    [file addPointPoint:point];
    file.pointsGroups[@"Blue"].color = UIColor.blueColor.toARGBNumber;
    file.pointsGroups[@"Green"] = [[OASGpxUtilitiesPointsGroup alloc] initWithName:@"Green" iconName:@"" backgroundType:@"" color:UIColor.greenColor.toARGBNumber hidden:NO];
    OAEditPointViewController *editor = [self editorWithFile:file];
    NSArray *names = [editor valueForKey:@"groupNames"];
    [editor onItemSelected:[names indexOfObject:@"Blue"]];
    [self assertColor:UIColor.blueColor editor:editor];
    [editor onGroupSelected:@"Green"];
    [self assertColor:UIColor.greenColor editor:editor];
    [editor onGroupSelected:@"Blue"];
    [self assertColor:UIColor.blueColor editor:editor];
    XCTAssertEqual(point.getColor, UIColor.redColor.toARGBNumber);
    XCTAssertEqual(file.getPointsList.count, 1);
}

- (void)testPendingGroupSelectionRefreshesMissingPaletteItem
{
    OAEditPointViewController *editor = [self editorWithFile:[[OASGpxFile alloc] initWithAuthor:@"test"]];
    OAGpxWptEditingHandler *handler = [editor valueForKey:@"pointHandler"];
    UIColor *color = [self unusedColor];
    [handler setGroup:@"New group" color:color save:NO];
    [editor setupGroups];
    [editor setValue:[NSMutableArray new] forKey:@"sortedColorItems"];
    [editor onGroupSelected:@"New group"];
    [self assertColor:color editor:editor];
    [editor onItemSelected:0];
    [editor onGroupSelected:@"New group"];
    [self assertColor:color editor:editor];
}

- (void)testUnknownGroupDoesNotApplyRedFallback
{
    OAEditPointViewController *editor = [self editorWithFile:[[OASGpxFile alloc] initWithAuthor:@"test"]];
    [self selectColor:UIColor.blueColor editor:editor];
    [editor onGroupChanged:@"Unknown"];
    [self assertColor:UIColor.blueColor editor:editor];
}


- (void)testSameDisplayTitleKeepsCardSelectionAndSavedCategorySeparate
{
    NSString *name = OALocalizedString(@"shared_string_waypoints");
    OASGpxFile *file = [[OASGpxFile alloc] initWithAuthor:@"test"];
    file.pointsGroups[@""] = [[OASGpxUtilitiesPointsGroup alloc] initWithName:@"" iconName:@"" backgroundType:@"" color:UIColor.blueColor.toARGBNumber hidden:NO];
    file.pointsGroups[name] = [[OASGpxUtilitiesPointsGroup alloc] initWithName:name iconName:@"" backgroundType:@"" color:UIColor.greenColor.toARGBNumber hidden:NO];
    for (NSString *key in @[name, @""])
    {
        OAEditPointViewController *editor = [self editorWithFile:file];
        NSArray *keys = [editor valueForKey:@"waypointGroupKeys"];
        [editor onItemSelected:[keys indexOfObject:key]];
        [self assertColor:key.length > 0 ? UIColor.greenColor : UIColor.blueColor editor:editor];
        XCTAssertEqualObjects([editor valueForKey:@"selectedWaypointGroupKey"], key);
        [editor setValue:nil forKey:@"poiIconCollectionHandler"];
        [editor onRightNavbarButtonPressed];
        OAGpxWptEditingHandler *handler = [editor valueForKey:@"pointHandler"];
        OAGpxWptItem *item = [handler valueForKey:@"gpxWpt"];
        XCTAssertEqualObjects(item.point.category ?: @"", key);
    }
}

- (void)testListDistinguishesSameTitlesAndReselectsCurrentWaypointGroup
{
    NSString *name = OALocalizedString(@"shared_string_waypoints");
    OASGpxFile *file = [[OASGpxFile alloc] initWithAuthor:@"test"];
    file.pointsGroups[name] = [[OASGpxUtilitiesPointsGroup alloc] initWithName:name iconName:@"" backgroundType:@"" color:UIColor.greenColor.toARGBNumber hidden:NO];
    OAEditPointViewController *editor = [self editorWithFile:file];
    OAGpxWptEditingHandler *handler = [editor valueForKey:@"pointHandler"];
    NSArray *groups = [handler getGroups];
    for (NSInteger index = 0; index < groups.count; index++)
    {
        NSString *key = groups[index][@"category"];
        [editor onGroupSelected:key];
        [self selectColor:UIColor.blueColor editor:editor];
        SelectFavoriteGroupViewController *list = [[SelectFavoriteGroupViewController alloc] initWithSelectedGroupName:key gpxWptGroups:groups];
        list.delegate = (id)editor;
        [list loadViewIfNeeded];
        [list onRowSelected:[NSIndexPath indexPathForRow:index inSection:1]];
        [self assertColor:key.length > 0 ? UIColor.greenColor : [OADefaultFavorite getDefaultColor] editor:editor];
        XCTAssertEqualObjects([editor valueForKey:@"selectedWaypointGroupKey"], key);
    }
}

- (OASWptPt *)pointWithName:(NSString *)name latitude:(double)latitude color:(UIColor *)color icon:(NSString *)icon shape:(NSString *)shape
{
    OASWptPt *point = [[OASWptPt alloc] init];
    point.name = name;
    point.lat = latitude;
    point.lon = 20;
    point.category = @"Group";
    [point setColorColor:[[OASInt alloc] initWithInt:color.toARGBNumber]];
    [point setIconNameIconName:icon];
    [point setBackgroundTypeBackType:shape];
    return point;
}

- (OASGpxFile *)fileWithMixedGroup
{
    OASGpxFile *file = [[OASGpxFile alloc] initWithAuthor:@"test"];
    file.pointsGroups[@"Group"] = [[OASGpxUtilitiesPointsGroup alloc] initWithName:@"Group" iconName:@"special_star" backgroundType:@"circle" color:UIColor.redColor.toARGBNumber hidden:NO pinned:[[OASBoolean alloc] initWithBool:YES]];
    [file addPointPoint:[self pointWithName:@"First" latitude:50 color:UIColor.redColor icon:@"special_star" shape:@"circle"]];
    [file addPointPoint:[self pointWithName:@"Second" latitude:51 color:UIColor.greenColor icon:@"special_house" shape:@"square"]];
    return file;
}

- (NSArray<OAGpxWptItem *> *)editedItemsInFile:(OASGpxFile *)file appearance:(WaypointsGroupAppearance *)appearance
{
    NSMutableArray<OAGpxWptItem *> *items = [NSMutableArray array];
    for (OASWptPt *point in file.getPointsList)
    {
        OAGpxWptItem *item = [OAGpxWptItem withGpxWpt:point];
        item.gpxFile = file;
        [item prepareForEditing];
        [appearance applyToPoint:item.point];
        [items addObject:item];
    }
    return items;
}

- (OAMapViewController *)loadedMapViewController
{
    OAMapPanelViewController *mapPanel = OARootViewController.instance.mapPanel;
    [mapPanel loadViewIfNeeded];
    return mapPanel.mapViewController;
}

- (void)testGroupAppearanceKeepsUnchangedAttributes
{
    OASGpxFile *file = [self fileWithMixedGroup];
    WaypointsGroupAppearance *appearance = [[WaypointsGroupAppearance alloc] initWithColor:nil iconName:@"mx_special_flag" backgroundIconName:nil];
    OASGpxUtilitiesPointsGroup *group = file.pointsGroups[@"Group"];
    XCTAssertTrue([appearance applyToGroup:group]);
    for (OASWptPt *point in file.getPointsList)
    {
        XCTAssertTrue([appearance applyToPoint:point]);
        XCTAssertFalse([appearance applyToPoint:point]);
        XCTAssertEqualObjects(point.getIconName, @"special_flag");
    }
    XCTAssertEqualObjects(group.iconName, @"special_flag");
    XCTAssertEqual(group.color, UIColor.redColor.toARGBNumber);
    XCTAssertEqualObjects(group.backgroundType, @"circle");
    XCTAssertEqual(file.getPointsList[0].getColor, UIColor.redColor.toARGBNumber);
    XCTAssertEqual(file.getPointsList[1].getColor, UIColor.greenColor.toARGBNumber);
    XCTAssertEqualObjects(file.getPointsList[1].getBackgroundType, @"square");
}

- (void)testGroupAppearanceIsSavedForPointsAndGroup
{
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"gpx"]];
    [self addTeardownBlock:^{
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    }];
    OASKFile *storage = [[OASKFile alloc] initWithFilePath:path];
    XCTAssertNil([OASGpxUtilities.shared writeGpxFileFile:storage gpxFile:[self fileWithMixedGroup]]);

    OASGpxFile *file = [OASGpxUtilities.shared loadGpxFileFile:storage];
    WaypointsGroupAppearance *appearance = [[WaypointsGroupAppearance alloc] initWithColor:UIColor.blueColor iconName:@"special_flag" backgroundIconName:@"octagon"];
    NSArray<OAGpxWptItem *> *items = [self editedItemsInFile:file appearance:appearance];
    OAMapViewController *mapViewController = [self loadedMapViewController];
    XCTAssertNotNil(mapViewController);
    XCTAssertTrue([mapViewController updateWpts:items appearance:appearance docPath:path]);

    OASGpxFile *reloaded = [OASGpxUtilities.shared loadGpxFileFile:storage];
    XCTAssertEqual(reloaded.getPointsList.count, 2);
    for (OASWptPt *point in reloaded.getPointsList)
    {
        XCTAssertEqual(point.getColor, UIColor.blueColor.toARGBNumber);
        XCTAssertEqualObjects(point.getIconName, @"special_flag");
        XCTAssertEqualObjects(point.getBackgroundType, @"octagon");
    }
    OASGpxUtilitiesPointsGroup *group = reloaded.pointsGroups[@"Group"];
    XCTAssertEqual(group.color, UIColor.blueColor.toARGBNumber);
    XCTAssertEqualObjects(group.iconName, @"special_flag");
    XCTAssertEqualObjects(group.backgroundType, @"octagon");
    XCTAssertTrue(group.pinned.boolValue);
}

- (void)testFailedGroupAppearanceSaveKeepsOriginalPoints
{
    OASGpxFile *file = [self fileWithMixedGroup];
    WaypointsGroupAppearance *appearance = [[WaypointsGroupAppearance alloc] initWithColor:UIColor.blueColor iconName:nil backgroundIconName:nil];
    NSArray<OAGpxWptItem *> *items = [self editedItemsInFile:file appearance:appearance];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"gpx"]];
    OAMapViewController *mapViewController = [self loadedMapViewController];
    XCTAssertNotNil(mapViewController);
    XCTAssertFalse([mapViewController updateWpts:items appearance:appearance docPath:path]);
    XCTAssertEqual(file.getPointsList[0].getColor, UIColor.redColor.toARGBNumber);
    XCTAssertEqual(file.getPointsList[1].getColor, UIColor.greenColor.toARGBNumber);
    XCTAssertEqual(file.pointsGroups[@"Group"].color, UIColor.redColor.toARGBNumber);
}

- (void)testAppearanceEditorAlignsGroupWithItsPoints
{
    OACommonLastUsedFavoriteIcons *lastUsedIcons = OAAppSettings.sharedManager.lastUsedFavIcons;
    NSArray<NSString *> *originalIcons = [lastUsedIcons get];
    [self addTeardownBlock:^{
        [lastUsedIcons set:originalIcons];
    }];

    OASWptPt *point = [self pointWithName:@"First" latitude:50 color:UIColor.blueColor icon:@"special_flag" shape:@"square"];
    OASGpxUtilitiesPointsGroup *group = [[OASGpxUtilitiesPointsGroup alloc] initWithName:@"Group" iconName:@"special_star" backgroundType:@"circle" color:UIColor.redColor.toARGBNumber hidden:NO pinned:nil];
    __block WaypointsGroupAppearance *appearance = nil;
    void (^onApply)(UIColor *, NSString *, NSString *) = ^(UIColor *color, NSString *iconName, NSString *backgroundIconName) {
        appearance = [[WaypointsGroupAppearance alloc] initWithColor:color iconName:iconName backgroundIconName:backgroundIconName];
    };

    FavoritesChangeAppearanceViewController *controller = [[FavoritesChangeAppearanceViewController alloc] initWithWaypoints:@[point] groups:@[group]];
    controller.onApply = onApply;
    [controller onRightNavbarButtonPressed];
    XCTAssertFalse([appearance applyToPoint:point]);
    XCTAssertTrue([appearance applyToGroup:group]);
    XCTAssertEqual(group.color, UIColor.blueColor.toARGBNumber);
    XCTAssertEqualObjects(group.iconName, @"special_flag");
    XCTAssertEqualObjects(group.backgroundType, @"square");

    controller = [[FavoritesChangeAppearanceViewController alloc] initWithWaypoints:@[point] groups:@[group]];
    controller.onApply = onApply;
    [controller onRightNavbarButtonPressed];
    XCTAssertTrue(appearance.isEmpty);

    OASGpxFile *mixed = [self fileWithMixedGroup];
    controller = [[FavoritesChangeAppearanceViewController alloc] initWithWaypoints:mixed.getPointsList groups:@[mixed.pointsGroups[@"Group"]]];
    controller.onApply = onApply;
    [controller onRightNavbarButtonPressed];
    XCTAssertTrue(appearance.isEmpty);
}

- (void)testGroupNamedAsDefaultDoesNotChangeUnnamedGroup
{
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"gpx"]];
    [self addTeardownBlock:^{
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    }];
    NSString *name = OALocalizedString(@"shared_string_gpx_points");
    OASGpxFile *source = [[OASGpxFile alloc] initWithAuthor:@"test"];
    for (NSString *key in @[@"", name])
    {
        source.pointsGroups[key] = [[OASGpxUtilitiesPointsGroup alloc] initWithName:key iconName:@"special_star" backgroundType:@"circle" color:UIColor.redColor.toARGBNumber hidden:NO pinned:nil];
        OASWptPt *point = [self pointWithName:key latitude:50 + key.length color:UIColor.redColor icon:@"special_star" shape:@"circle"];
        point.category = key;
        [source addPointPoint:point];
    }
    OASKFile *storage = [[OASKFile alloc] initWithFilePath:path];
    XCTAssertNil([OASGpxUtilities.shared writeGpxFileFile:storage gpxFile:source]);

    OASGpxFile *file = [OASGpxUtilities.shared loadGpxFileFile:storage];
    WaypointsGroupAppearance *appearance = [[WaypointsGroupAppearance alloc] initWithColor:UIColor.blueColor iconName:nil backgroundIconName:nil];
    NSArray<OAGpxWptItem *> *items = [[self editedItemsInFile:file appearance:appearance] filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(OAGpxWptItem *item, NSDictionary *bindings) {
        return [item.point.category isEqualToString:name];
    }]];
    XCTAssertEqual(items.count, 1);
    OAMapViewController *mapViewController = [self loadedMapViewController];
    XCTAssertNotNil(mapViewController);
    XCTAssertTrue([mapViewController updateWpts:items appearance:appearance docPath:path]);

    OASGpxFile *reloaded = [OASGpxUtilities.shared loadGpxFileFile:storage];
    XCTAssertEqual(reloaded.pointsGroups[name].color, UIColor.blueColor.toARGBNumber);
    XCTAssertEqual(reloaded.pointsGroups[@""].color, UIColor.redColor.toARGBNumber);
    for (OASWptPt *point in reloaded.getPointsList)
        XCTAssertEqual(point.getColor, ([point.category isEqualToString:name] ? UIColor.blueColor : UIColor.redColor).toARGBNumber);
}

- (NSArray<NSString *> *)menuTitlesForGroupNamed:(NSString *)name waypoints:(NSArray<OASWptPt *> *)waypoints routePoints:(NSArray<OASWptPt *> *)routePoints
{
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"gpx"]];
    [self addTeardownBlock:^{
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    }];
    OASGpxFile *file = [[OASGpxFile alloc] initWithAuthor:@"test"];
    for (OASWptPt *point in waypoints)
    {
        point.category = name;
        [file addPointPoint:point];
    }
    if (routePoints.count > 0)
        [file addRoutePointsPoints:routePoints addRoute:YES];
    OASKFile *storage = [[OASKFile alloc] initWithFilePath:path];
    XCTAssertNil([OASGpxUtilities.shared writeGpxFileFile:storage gpxFile:file]);

    OATrackMenuHudViewController *controller = [[OATrackMenuHudViewController alloc] initWithGpx:[[OASTrackItem alloc] initWithFile:storage]];
    XCTAssertEqual(controller.doc.getPointsList.count, waypoints.count);
    XCTAssertEqual(controller.doc.getRoutePoints.count, routePoints.count);
    [controller updateWaypointsData];
    return [[controller createWaypointsGroupMenuForGroupName:name].children valueForKey:@"title"];
}

- (void)testAppearanceActionIsHiddenOnlyForRoutePoints
{
    NSString *name = OALocalizedString(@"route_points");
    NSString *action = OALocalizedString(@"change_appearance");
    OASWptPt *waypoint = [self pointWithName:@"Waypoint" latitude:50 color:UIColor.redColor icon:@"special_star" shape:@"circle"];
    OASWptPt *routePoint = [self pointWithName:@"Route point" latitude:51 color:UIColor.redColor icon:@"special_star" shape:@"circle"];

    XCTAssertTrue([[self menuTitlesForGroupNamed:name waypoints:@[waypoint] routePoints:@[]] containsObject:action]);
    XCTAssertFalse([[self menuTitlesForGroupNamed:name waypoints:@[] routePoints:@[routePoint]] containsObject:action]);
    XCTAssertFalse([[self menuTitlesForGroupNamed:name waypoints:@[waypoint] routePoints:@[routePoint]] containsObject:action]);
    XCTAssertTrue([[self menuTitlesForGroupNamed:@"Group" waypoints:@[waypoint] routePoints:@[routePoint]] containsObject:action]);
}

- (void)waitForRecordingSave:(OASavingTrackHelper *)helper
{
    XCTestExpectation *expectation = [self expectationWithDescription:@"Recording waypoints saved"];
    [helper saveWpts:@[] values:@[] completion:^(BOOL saved) {
        [expectation fulfill];
    }];
    [self waitForExpectations:@[expectation] timeout:10];
}

- (void)testRecordingGroupAppearanceChangesOnlyAfterSuccessfulSave
{
    OASavingTrackHelper *helper = OASavingTrackHelper.sharedInstance;
    OASGpxFile *recording = helper.currentTrack;
    NSString *name = NSUUID.UUID.UUIDString;
    OASWptPt *stored = [self pointWithName:@"Stored" latitude:50 color:UIColor.redColor icon:@"special_star" shape:@"circle"];
    OASWptPt *unstored = [self pointWithName:@"Unstored" latitude:51 color:UIColor.redColor icon:@"special_star" shape:@"circle"];
    stored.category = name;
    unstored.category = name;
    [helper addWpt:stored];
    [recording addPointPoint:unstored];
    __block BOOL hasUnstored = YES;
    [self addTeardownBlock:^{
        if (hasUnstored)
            [recording deleteWptPtPoint:unstored];
        XCTAssertTrue([helper deleteWpt:stored]);
        [recording.pointsGroups removeObjectForKey:name];
    }];

    OATrackMenuHudViewController *controller = [[OATrackMenuHudViewController alloc] initWithGpx:[[OASTrackItem alloc] initWithGpxFile:recording]];
    XCTAssertTrue(controller.isCurrentTrack);
    [controller updateWaypointsData];
    WaypointsGroupAppearance *appearance = [[WaypointsGroupAppearance alloc] initWithColor:UIColor.blueColor iconName:@"special_flag" backgroundIconName:@"square"];
    [controller changeWaypointsGroup:name appearance:appearance];
    [self waitForRecordingSave:helper];
    OASGpxUtilitiesPointsGroup *group = recording.pointsGroups[name];
    XCTAssertNotNil(group);
    for (OASWptPt *point in @[stored, unstored])
    {
        XCTAssertEqual(point.getColor, UIColor.redColor.toARGBNumber);
        XCTAssertEqualObjects(point.getIconName, @"special_star");
        XCTAssertEqualObjects(point.getBackgroundType, @"circle");
    }
    XCTAssertEqual(group.color, UIColor.redColor.toARGBNumber);
    XCTAssertEqualObjects(group.iconName, @"special_star");
    XCTAssertEqualObjects(group.backgroundType, @"circle");

    [recording deleteWptPtPoint:unstored];
    hasUnstored = NO;
    [controller updateWaypointsData];
    [controller changeWaypointsGroup:name appearance:appearance];
    XCTAssertEqual(stored.getColor, UIColor.redColor.toARGBNumber);
    XCTAssertEqual(recording.pointsGroups[name].color, UIColor.redColor.toARGBNumber);
    [self waitForRecordingSave:helper];
    XCTAssertEqual(stored.getColor, UIColor.blueColor.toARGBNumber);
    XCTAssertEqualObjects(stored.getIconName, @"special_flag");
    XCTAssertEqualObjects(stored.getBackgroundType, @"square");
    group = recording.pointsGroups[name];
    XCTAssertEqual(group.color, UIColor.blueColor.toARGBNumber);
    XCTAssertEqualObjects(group.iconName, @"special_flag");
    XCTAssertEqualObjects(group.backgroundType, @"square");
}

@end
