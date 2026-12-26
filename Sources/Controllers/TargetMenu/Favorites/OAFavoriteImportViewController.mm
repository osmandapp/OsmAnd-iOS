//
//  OAFavoriteImportViewController.m
//  OsmAnd
//
//  Created by Alexey on 2/6/15.
//  Copyright (c) 2015 OsmAnd. All rights reserved.
//

#import "OAFavoriteImportViewController.h"
#import "OARootViewController.h"
#import "OAPointTableViewCell.h"
#import "OAFavoriteItem.h"
#import "OAFavoritesHelper.h"
#import "OAGPXDocumentPrimitives.h"
#import "OATableDataModel.h"
#import "OATableSectionData.h"
#import "OATableRowData.h"
#import "OAColors.h"
#import "Localization.h"
#import "OsmAndSharedWrapper.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"

NSNotificationName const OAFavoriteImportViewControllerDidDismissNotification = @"OAFavoriteImportViewControllerDidDismissNotification";

@implementation OAFavoriteImportViewController
{
    NSURL *_url;
    NSMutableSet<NSString *> *_ignoredNames;
    OASGpxFile *_gpxFile;
    OASWptPt *_conflictedItem;
}

#pragma mark - Initialization

- (instancetype)initFor:(NSURL *)url
{
    return [self initWithURL:url gpxFile:url.isFileURL ? [OAFavoritesHelper loadGpxFile:url.path] : nil];
}

- (instancetype)initWithURL:(NSURL *)url gpxFile:(OASGpxFile *)gpxFile
{
    self = [super init];
    if (self)
    {
        _url = url;
        _gpxFile = gpxFile;
        _handled = url.isFileURL;
    }
    return self;
}

- (void)commonInit
{
    _ignoredNames = [NSMutableSet set];
}

- (void)viewDidDisappear:(BOOL)animated
{
    [super viewDidDisappear:animated];
    if (!OARootViewController.instance.movingBetweenWindowScenes
        && (self.isBeingDismissed || self.navigationController.isBeingDismissed))
    {
        [OAUtilities denyAccessToFile:_url.path removeFromInbox:YES];
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:OAFavoriteImportViewControllerDidDismissNotification object:nil];
        });
    }
}

#pragma mark - Base UI

- (NSString *)getTitle
{
    return OALocalizedString(@"fav_import_title");
}

- (NSString *)getLeftNavbarButtonTitle
{
    return OALocalizedString(@"shared_string_cancel");
}

- (NSArray<UIBarButtonItem *> *)getRightNavbarButtons
{
    UIBarButtonItem *rightButton = [self createRightNavbarButton:OALocalizedString(@"shared_string_import")
                                                        iconName:nil
                                                          action:@selector(onRightNavbarButtonPressed)
                                                            menu:nil];
    rightButton.accessibilityLabel = OALocalizedString(@"shared_string_import");
    return @[rightButton];
}

- (EOABaseNavbarColorScheme)getNavbarColorScheme
{
    return EOABaseNavbarColorSchemeOrange;
}

#pragma mark - Table Data

- (void)generateData
{
    if (_gpxFile)
    {
        for (NSString *key in _gpxFile.pointsGroups.allKeys)
        {
            OASGpxUtilitiesPointsGroup *pointsGroup = _gpxFile.pointsGroups[key];
            OATableSectionData *section = [self.tableData createNewSection];
            section.headerText = [OAFavoriteGroup getDisplayName:pointsGroup.name];
            
            for (OASWptPt *wptPt in pointsGroup.points)
            {
                OATableRowData *row = [section createNewRow];
                row.cellType = [OAPointTableViewCell getCellIdentifier];
                [row setObj:wptPt forKey:@"wptPt"];
            }
        }
    }
}

#pragma mark - UITableViewDataSource

- (UITableViewCell *)getRow:(NSIndexPath *)indexPath
{
    OATableRowData *item = [self.tableData itemForIndexPath:indexPath];
    if ([item.cellType isEqualToString:[OAPointTableViewCell getCellIdentifier]])
    {
        OAPointTableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:[OAPointTableViewCell getCellIdentifier]];
        if (!cell)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAPointTableViewCell getCellIdentifier] owner:self options:nil];
            cell = nib[0];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
        if (cell)
        {
            OASWptPt *wptPt = [item objForKey:@"wptPt"];

            cell.titleView.text = wptPt.name;
            cell.rightArrow.image = nil;
            cell.directionImageView.image = nil;
            cell.distanceView.hidden = YES;

            CGRect titleFrame = CGRectMake(cell.titleView.frame.origin.x, 15.0, cell.titleView.frame.size.width + 20.0, cell.titleView.frame.size.height);
            cell.titleView.frame = titleFrame;

            cell.distanceView.text = @(wptPt.distance).stringValue;
            cell.directionImageView.image = [UIImage imageNamed:ACImageNameIcSmallDirection];
            cell.directionImageView.tintColor = UIColorFromRGB(color_elevation_chart);
//            cell.directionImageView.transform = CGAffineTransformMakeRotation(item.direction);
            
           
            cell.titleIcon.image = [OAFavoritesHelper getCompositeIcon:[wptPt getIconName]
                                                        backgroundIcon:[wptPt getBackgroundType]
                                                                 color: UIColorFromARGB([wptPt getColor])];

        }
        return cell;
    }
    return nil;
}

#pragma mark - Selectors

- (void)onLeftNavbarButtonPressed
{
    [self dismissViewController];
}

- (void)onRightNavbarButtonPressed
{
    if (_gpxFile && _gpxFile.pointsGroups.count > 0)
    {
        if (![self isFavoritesValid])
            return;

        [OAFavoritesHelper importFavoritesFromGpx:_gpxFile];

        [_ignoredNames removeAllObjects];
        _conflictedItem = nil;
        
        [self dismissViewController];
    }
}

#pragma mark - Additions

- (OAFavoriteItem *)findFavoriteToReplace:(OAFavoriteItem *)favorite
                               candidates:(NSArray<OAFavoriteItem *> *)candidates
                                excluding:(NSHashTable<OAFavoriteItem *> *)favoritesToExclude
{
    OAFavoriteItem *firstMatch = nil;
    OAFavoriteItem *locationMatch = nil;
    for (OAFavoriteItem *candidate in candidates)
    {
        if ([favoritesToExclude containsObject:candidate])
            continue;
        if (!firstMatch)
            firstMatch = candidate;
        if ([favorite isEqual:candidate])
            return candidate;
        if (!locationMatch &&
            [OAUtilities isCoordEqual:[candidate getLatitude]
                               srcLon:[candidate getLongitude]
                              destLat:[favorite getLatitude]
                              destLon:[favorite getLongitude]
                           upToDigits:6])
        {
            locationMatch = candidate;
        }
    }
    return locationMatch ?: firstMatch;
}

- (BOOL)isFavoritesValid
{
    if (!_gpxFile)
        return NO;

    NSArray<OAFavoriteItem *> *favoriteItems = [OAFavoritesHelper getFavoriteItems];
    if (favoriteItems.count == 0)
        return YES;

    NSMutableDictionary<NSString *, NSMutableArray<OAFavoriteItem *> *> *localFavoritesByKey =
        [NSMutableDictionary dictionaryWithCapacity:favoriteItems.count];

    for (OAFavoriteItem *item in favoriteItems)
    {
        NSString *name = [item getName];
        if (!name)
            continue;

        NSString *cat = [item getCategory] ?: @"";
        NSString *key = [[cat stringByAppendingString:@"|"] stringByAppendingString:name];

        NSMutableArray<OAFavoriteItem *> *favoritesWithKey = localFavoritesByKey[key];
        if (!favoritesWithKey)
            localFavoritesByKey[key] = favoritesWithKey = [NSMutableArray array];
        [favoritesWithKey addObject:item];
    }

    NSMutableSet<NSString *> *ignoredSet = [_ignoredNames mutableCopy];

    __weak __typeof(self) weakSelf = self;

    for (NSString *groupKey in _gpxFile.pointsGroups)
    {
        OASGpxUtilitiesPointsGroup *group = _gpxFile.pointsGroups[groupKey];
        NSArray<OAFavoriteItem *> *favorites = [OAFavoritesHelper wptAsFavorites:group.points defaultCategory:@""];
        [OAFavoritesHelper checkDuplicateNames:favorites];

        for (NSUInteger pointIndex = 0; pointIndex < favorites.count; pointIndex++)
        {
            OASWptPt *wpt = group.points[pointIndex];
            OAFavoriteItem *favorite = favorites[pointIndex];
            NSString *name = [favorite getName];
            if (!name)
                continue;

            if ([ignoredSet containsObject:name])
                continue;

            NSString *cat = [favorite getCategory] ?: @"";
            NSString *key = [[cat stringByAppendingString:@"|"] stringByAppendingString:name];

            NSArray<OAFavoriteItem *> *candidates = localFavoritesByKey[key];
            if (candidates.count == 0)
                continue;

            OAFavoriteItem *favoriteToReplace = [self findFavoriteToReplace:favorite
                                                                 candidates:candidates
                                                                  excluding:nil];
            if ([favorite isEqual:favoriteToReplace])
                continue;

            _conflictedItem = wpt;

            UIAlertController *alert =
                [UIAlertController alertControllerWithTitle:nil
                                                    message:[NSString stringWithFormat:OALocalizedString(@"fav_exists"), name]
                                             preferredStyle:UIAlertControllerStyleAlert];

            // CANCEL
            [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_cancel")
                                                      style:UIAlertActionStyleCancel
                                                    handler:^(UIAlertAction *action) {

                __strong __typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf)
                    return;

                [strongSelf->_ignoredNames removeAllObjects];
                strongSelf->_conflictedItem = nil;
            }]];

            // IGNORE
            [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"fav_ignore")
                                                      style:UIAlertActionStyleDefault
                                                    handler:^(UIAlertAction *action) {

                __strong __typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf)
                    return;

                if (strongSelf->_conflictedItem.name)
                {
                    [strongSelf->_ignoredNames addObject:name];
                    [ignoredSet addObject:name];
                }

                [strongSelf onRightNavbarButtonPressed];
            }]];

            // RENAME
            [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_rename")
                                                      style:UIAlertActionStyleDefault
                                                    handler:^(UIAlertAction *action) {

                __strong __typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf)
                    return;

                [strongSelf showRenameAlertForConflict:strongSelf->_conflictedItem];
            }]];

            // UPDATE
            [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"update_existing")
                                                      style:UIAlertActionStyleDefault
                                                    handler:^(UIAlertAction *action) {

                __strong __typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf)
                    return;

                [OAFavoritesHelper deleteFavorites:@[favoriteToReplace] saveImmediately:NO];
                [OAFavoritesHelper addFavorites:@[favorite]
                                  lookupAddress:YES
                                    sortAndSave:YES
                                    pointsGroup:group];

                if (strongSelf->_conflictedItem.name)
                    [strongSelf->_ignoredNames addObject:name];

                [strongSelf onRightNavbarButtonPressed];
            }]];

            // REPLACE ALL
            [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"replace_all")
                                                      style:UIAlertActionStyleDefault
                                                    handler:^(UIAlertAction *action) {

                __strong __typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf)
                    return;

                NSMutableArray<OAFavoriteItem *> *favoritesToDelete = [NSMutableArray array];
                NSMutableDictionary<NSString *, NSMutableArray<OAFavoriteItem *> *> *favoritesToAddByGroup = [NSMutableDictionary dictionary];
                NSHashTable<OAFavoriteItem *> *favoritesToReplace =
                    [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];

                for (NSString *gKey in strongSelf->_gpxFile.pointsGroups)
                {
                    OASGpxUtilitiesPointsGroup *group = strongSelf->_gpxFile.pointsGroups[gKey];
                    NSArray<OAFavoriteItem *> *favorites = [OAFavoritesHelper wptAsFavorites:group.points defaultCategory:@""];
                    [OAFavoritesHelper checkDuplicateNames:favorites];

                    for (OAFavoriteItem *favorite in favorites)
                    {
                        NSString *ptName = [favorite getName];
                        if (!ptName)
                            continue;

                        NSString *ptCat = [favorite getCategory] ?: @"";
                        NSString *ptKey = [[ptCat stringByAppendingString:@"|"] stringByAppendingString:ptName];

                        NSArray<OAFavoriteItem *> *candidates = localFavoritesByKey[ptKey];
                        if (candidates.count == 0)
                            continue;

                        OAFavoriteItem *favoriteToReplace =
                            [strongSelf findFavoriteToReplace:favorite
                                                  candidates:candidates
                                                   excluding:favoritesToReplace];
                        if (!favoriteToReplace)
                            continue;

                        [favoritesToReplace addObject:favoriteToReplace];
                        [favoritesToDelete addObject:favoriteToReplace];
                        NSMutableArray<OAFavoriteItem *> *favoritesToAdd = favoritesToAddByGroup[gKey];
                        if (!favoritesToAdd)
                            favoritesToAddByGroup[gKey] = favoritesToAdd = [NSMutableArray array];
                        [favoritesToAdd addObject:favorite];
                        [strongSelf->_ignoredNames addObject:ptName];
                    }
                }

                if (favoritesToDelete.count > 0)
                {
                    [OAFavoritesHelper deleteFavorites:favoritesToDelete saveImmediately:NO];
                    [favoritesToAddByGroup enumerateKeysAndObjectsUsingBlock:^(NSString *gKey, NSArray<OAFavoriteItem *> *favoritesToAdd, BOOL *stop) {
                        OASGpxUtilitiesPointsGroup *group = strongSelf->_gpxFile.pointsGroups[gKey];
                        [OAFavoritesHelper addFavorites:favoritesToAdd
                                          lookupAddress:YES
                                            sortAndSave:NO
                                            pointsGroup:group];
                    }];
                    [OAFavoritesHelper sortAll];
                    [OAFavoritesHelper notifyFavoritesStorageChanged];
                    [OAFavoritesHelper saveCurrentPointsIntoFile];
                }

                [strongSelf onRightNavbarButtonPressed];
            }]];

            [self presentViewController:alert animated:YES completion:nil];
            return NO;
        }
    }

    return YES;
}

- (void)showRenameAlertForConflict:(OASWptPt *)conflictedItem
{
    if (!conflictedItem)
        return;

    __weak __typeof(self) weakSelf = self;
    
    NSString *alertRenameMessage = [NSString stringWithFormat:@"%@ \"%@\"",
        OALocalizedString(@"fav_enter_new_name"),
        conflictedItem.name ?: @""];

    UIAlertController *alertRename =
        [UIAlertController alertControllerWithTitle:OALocalizedString(@"fav_rename_q")
                                            message:alertRenameMessage
                                     preferredStyle:UIAlertControllerStyleAlert];

    [alertRename addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull textField) {
        textField.text = conflictedItem.name;
    }];

    // CANCEL
    [alertRename addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_cancel")
                                                    style:UIAlertActionStyleCancel
                                                  handler:nil]];

    // OK
    [alertRename addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_ok")
                                                    style:UIAlertActionStyleDefault
                                                  handler:^(UIAlertAction * _Nonnull action)
    {
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf)
            return;

        NSString *newName = alertRename.textFields.firstObject.text;
        if (newName.length == 0)
            return;

        conflictedItem.name = newName;
        [strongSelf onRightNavbarButtonPressed];
    }]];

    [self presentViewController:alertRename animated:YES completion:nil];
}

@end
