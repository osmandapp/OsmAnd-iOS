//
//  OAFavoritesHelper.m
//  OsmAnd
//
//  Created by Alexey Kulish on 23/12/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAFavoritesHelper.h"
#import "OAObservable.h"
#import "OsmAndApp.h"
#import "OALocationPoint.h"
#import "OAFavoriteItem.h"
#import "OAAmenitySearcher.h"
#import "OABasePointEditingHandler.h"
#import "Localization.h"
#import "OAColors.h"
#import "OAUtilities.h"
#import "OADefaultFavorite.h"
#import "OAAppSettings.h"
#import "OAGPXDocumentPrimitives.h"
#import "OAParkingPositionPlugin.h"
#import "OAPlugin.h"
#import "OAIndexConstants.h"
#import "OAAppVersion.h"
#import "OAGPXAppearanceCollection.h"
#import "OANativeUtilities.h"
#import "OAFavoritesSettingsItem.h"
#import "OAPluginsHelper.h"
#import "OsmAndSharedWrapper.h"

#import <EventKit/EventKit.h>
#import "OsmAnd_Maps-Swift.h"

#include <OsmAndCore.h>
#include <OsmAndCore/ArchiveWriter.h>
#include <OsmAndCore/Utilities.h>
#import "GeneratedAssetSymbols.h"

#define BACKUP_MAX_COUNT 10
#define BACKUP_MAX_PER_DAY 3

// NOTE: If the file name contains "\" macOS and iOS interpret it as a folder/subfolder. Additionally, ArchiveReader replaces "\" with "/". We do not allow the user to use this symbol in the file name.
static NSCharacterSet * const kIllegalFileNameCharacters = [NSCharacterSet characterSetWithCharactersInString:@"\\"];

@implementation OAFavoritesHelper

static OAObservable *_favoritesCollectionChangedObservable;
static OAObservable *_favoriteChangedObservable;
static OAObservable *_favoritesStorageChangedObservable;
static std::shared_ptr<OsmAnd::FavoriteLocationsGpxCollection> _favoritesCollection;
static NSArray<OAFavoriteItem *> *_cachedFavoritePoints;
static NSArray<OAFavoriteGroup *> *_favoriteGroups;
static NSMutableDictionary<NSString *, OAFavoriteGroup *> *_flatGroups;
static NSArray<NSString *> *_flatBackgroundIcons;
static NSArray<NSString *> *_flatBackgroundContourIcons;
static NSOperationQueue *_favQueue;

+ (void)initFavorites
{
    _favQueue = [[NSOperationQueue alloc] init];
    _favQueue.maxConcurrentOperationCount = 1;

    [self initFavoritesCollection];

    OsmAndAppInstance app = [OsmAndApp instance];
    // Sync favorites filename with android version
    NSString *oldfFavoritesFilename = app.documentsDir.filePath(QLatin1String("Favorites.gpx")).toNSString();
    NSString *favoritesLegacyFilename = app.favoritesLegacyStorageFilename;
    if ([[NSFileManager defaultManager] fileExistsAtPath:oldfFavoritesFilename] && ![[NSFileManager defaultManager] fileExistsAtPath:favoritesLegacyFilename])
    {
        NSError *error = nil;
        [[NSFileManager defaultManager] moveItemAtPath:oldfFavoritesFilename toPath:favoritesLegacyFilename error:&error];
        if (error)
            NSLog(@"Error moving file: %@ to %@ - %@", oldfFavoritesFilename, favoritesLegacyFilename, [error localizedDescription]);
    }

    // Move legacy favorites backup folder to new location
    NSString *oldFavoritesBackupPath = [app.documentsPath stringByAppendingPathComponent:@"favourites_backup"];
    if ([[NSFileManager defaultManager] fileExistsAtPath:oldFavoritesBackupPath] && ![[NSFileManager defaultManager] fileExistsAtPath:app.favoritesBackupPath])
    {
        NSError *error = nil;
        [[NSFileManager defaultManager] moveItemAtPath:oldFavoritesBackupPath toPath:app.favoritesBackupPath error:&error];
        if (error)
            NSLog(@"Error moving dir: %@ to %@ - %@", oldFavoritesBackupPath, app.favoritesBackupPath, [error localizedDescription]);
    }

    BOOL legacyFavoritesExists = [[NSFileManager defaultManager] fileExistsAtPath:favoritesLegacyFilename];
    if (legacyFavoritesExists)
    {
        NSMutableDictionary<NSString *, OAFavoriteGroup *> *groups = [NSMutableDictionary dictionary];
         OASGpxFile *gpx = [self loadGpxFile:favoritesLegacyFilename];
        [self collectFavoriteGroups:gpx favoriteGroups:groups legacy:YES];
        [self saveFile:groups.allValues file:[app favoritesStorageFilename:@"old"]];
        [[NSFileManager defaultManager] removeItemAtPath:favoritesLegacyFilename error:nil];
    }

    [self loadFavorites];
}

+ (void)initFavoritesCollection
{
    _favoritesCollection.reset(new OsmAnd::FavoriteLocationsGpxCollection());
    _favoritesCollectionChangedObservable = [[OAObservable alloc] init];
    _favoriteChangedObservable = [[OAObservable alloc] init];
    if (!_favoritesStorageChangedObservable)
        _favoritesStorageChangedObservable = [[OAObservable alloc] init];
    _favoritesCollection->collectionChangeObservable
        .attach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self),
                [self]
                (const OsmAnd::IFavoriteLocationsCollection* const collection)
                {
            [_favoritesCollectionChangedObservable notifyEventWithKey:self];
        });
    _favoritesCollection->favoriteLocationChangeObservable
        .attach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self),
                [self]
                (const OsmAnd::IFavoriteLocationsCollection* const collection,
                 const std::shared_ptr<const OsmAnd::IFavoriteLocation>& favoriteLocation)
                {
            if (!favoriteLocation || !_favoriteChangedObservable)
                return;
            [_favoriteChangedObservable notifyEventWithKey:self
                                                  andValue:favoriteLocation->getTitle().toNSString()];
        });
}

+ (OAObservable *)favoritesStorageChangedObservable
{
    if (!_favoritesStorageChangedObservable)
        _favoritesStorageChangedObservable = [[OAObservable alloc] init];
    return _favoritesStorageChangedObservable;
}

+ (void)notifyFavoritesStorageChanged
{
    [[self favoritesStorageChangedObservable] notifyEventWithKey:self];
}

+ (NSArray<OAFavoriteGroup *> *)favoriteGroups
{
    return _favoriteGroups;
}

+ (void)loadFavorites
{
    _cachedFavoritePoints = @[];
    _flatGroups = [self loadGroups];
    _favoriteGroups = [_flatGroups.allValues copy];

    [self sortAll];
    [self recalculateCachedFavPoints];
    [[OAGPXAppearanceCollection sharedInstance] saveFavoriteColorsIfNeeded:_favoriteGroups];
    [self notifyFavoritesStorageChanged];
}

+ (const std::shared_ptr<OsmAnd::FavoriteLocationsGpxCollection> &)getFavoritesCollection;
{
    if (_favoritesCollection == nullptr)
        [self initFavoritesCollection];
    return _favoritesCollection;
}

+ (NSMutableDictionary<NSString *, OAFavoriteGroup *> *)loadGroups
{
    NSMutableDictionary<NSString *, OAFavoriteGroup *> *groups = [NSMutableDictionary dictionary];
    NSArray<NSString *> *files = [self getGroupFiles];
    if (files.count > 0)
        for (NSString *file in files)
            [self loadFileGroups:file groups:groups];

    return groups;
}

+ (void)loadFileGroups:(NSString *)file groups:(NSMutableDictionary<NSString *, OAFavoriteGroup *> *)groups
{
    OASGpxFile *gpx = [self loadGpxFile:file];
    [self collectFavoriteGroups:gpx favoriteGroups:groups legacy:NO];
}

+ (void)collectFavoriteGroups:(OASGpxFile *)gpxFile
               favoriteGroups:(NSMutableDictionary<NSString *, OAFavoriteGroup *> *)favoriteGroups
                       legacy:(BOOL)legacy
{
    [gpxFile.pointsGroups enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, OASGpxUtilitiesPointsGroup * _Nonnull pointsGroup, BOOL * _Nonnull stop) {
        OAFavoriteGroup *favoriteGroup = [OAFavoriteGroup fromPointsGroup:pointsGroup];
        NSString *groupKey = !legacy ? key : [key stringByAppendingString:@"-old"];
        favoriteGroups[groupKey] = favoriteGroup;
    }];
}

+ (OASGpxFile *)loadGpxFile:(NSString *)file
{
    OASKFile *favoriteGPXFile = [[OASKFile alloc] initWithFilePath:file];
    return [OASGpxUtilities.shared loadGpxFileFile:favoriteGPXFile];
}

+ (void)importFavoritesFromGpx:(OASGpxFile *)gpxFile
{
    NSString *defCategory = @"";
    OAParkingPositionPlugin *plugin = (OAParkingPositionPlugin *)[OAPluginsHelper getPlugin:OAParkingPositionPlugin.class];
    NSArray<OASGpxUtilitiesPointsGroup *> *pointsGroups = gpxFile.pointsGroups.allValues;
    BOOL favoritesImported = NO;
    for (OASGpxUtilitiesPointsGroup *pointsGroup in pointsGroups)
    {
        NSArray<OAFavoriteItem *> *favorites = [self wptAsFavorites:pointsGroup.points defaultCategory:defCategory];
        [self checkDuplicateNames:favorites];
        if ([self mergeFavorites:favorites pointsGroup:pointsGroup])
            favoritesImported = YES;
        for (OAFavoriteItem *favorite in favorites)
        {
            if (plugin && favorite.specialPointType == OASpecialPointType.PARKING)
                [plugin updateParkingPoint:favorite];
        }
    }

    if (favoritesImported)
    {
        [self sortAll];
        [self notifyFavoritesStorageChanged];
        [self saveCurrentPointsIntoFile];
    }
}

+ (void)setName:(NSString *)name
    forFavorite:(OAFavoriteItem *)favorite
        atIndex:(NSUInteger)index
        inIndex:(NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, NSMutableIndexSet *> *> *)indexesByCategoryAndName
{
    NSString *category = [favorite getCategory] ?: @"";
    NSString *oldName = [favorite getName] ?: @"";
    if ([oldName isEqualToString:name])
        return;

    NSMutableDictionary<NSString *, NSMutableIndexSet *> *indexesByName = indexesByCategoryAndName[category];
    [indexesByName[oldName] removeIndex:index];
    NSMutableIndexSet *newNameIndexes = indexesByName[name];
    if (!newNameIndexes)
        indexesByName[name] = newNameIndexes = [NSMutableIndexSet indexSet];
    [newNameIndexes addIndex:index];
    [favorite setName:name];
}

+ (void)checkDuplicateNames:(NSArray<OAFavoriteItem *> *)favorites
{
    if (favorites.count <= 1)
        return;

    NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, NSMutableIndexSet *> *> *indexesByCategoryAndName =
        [NSMutableDictionary dictionaryWithCapacity:favorites.count];

    [favorites enumerateObjectsUsingBlock:^(OAFavoriteItem *item, NSUInteger index, BOOL *stop) {
        NSString *category = [item getCategory] ?: @"";
        NSString *name = [item getName] ?: @"";
        NSMutableDictionary<NSString *, NSMutableIndexSet *> *indexesByName = indexesByCategoryAndName[category];
        if (!indexesByName)
            indexesByCategoryAndName[category] = indexesByName = [NSMutableDictionary dictionary];
        NSMutableIndexSet *indexes = indexesByName[name];
        if (!indexes)
            indexesByName[name] = indexes = [NSMutableIndexSet indexSet];
        [indexes addIndex:index];
    }];

    [favorites enumerateObjectsUsingBlock:^(OAFavoriteItem *point, NSUInteger pointIndex, BOOL *stop) {
        NSString *name = [[point getName] copy] ?: @"";
        NSString *category = [point getCategory] ?: @"";
        NSIndexSet *matchingIndexes = [indexesByCategoryAndName[category][name] copy];
        __block NSInteger number = 1;

        [matchingIndexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *innerStop) {
            OAFavoriteItem *favoritePoint = favorites[index];
            if (![name isEqualToString:[favoritePoint getName]])
                return;
            if (![point isEqual:favoritePoint])
            {
                if (number == 1)
                    [self setName:[NSString stringWithFormat:@"%@ (%ld)", name, (long)number]
                      forFavorite:point
                          atIndex:pointIndex
                          inIndex:indexesByCategoryAndName];
                number++;
                [self setName:[NSString stringWithFormat:@"%@ (%ld)", name, (long)number]
                  forFavorite:favoritePoint
                      atIndex:index
                      inIndex:indexesByCategoryAndName];
            }
        }];
    }];
}

+ (BOOL)mergeFavorites:(NSArray<OAFavoriteItem *> *)favorites
       pointsGroup:(OASGpxUtilitiesPointsGroup *)pointsGroup
{
    BOOL changed = NO;
    BOOL favoritesAdded = NO;
    QList<std::shared_ptr<OsmAnd::IFavoriteLocation>> addedFavoriteLocations;
    NSMutableArray<OAFavoriteItem *> *mutablePoints = _cachedFavoritePoints
        ? [_cachedFavoritePoints mutableCopy]
        : [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, NSMutableArray<OAFavoriteItem *> *> *> *favoritesByCategoryAndName =
        [NSMutableDictionary dictionary];

    for (OAFavoriteGroup *group in _favoriteGroups)
    {
        NSString *category = group.name ?: @"";
        NSMutableDictionary<NSString *, NSMutableArray<OAFavoriteItem *> *> *favoritesByName = [NSMutableDictionary dictionary];
        for (OAFavoriteItem *point in group.points)
        {
            NSString *name = [point getName] ?: @"";
            NSMutableArray<OAFavoriteItem *> *favoritesWithName = favoritesByName[name];
            if (!favoritesWithName)
                favoritesByName[name] = favoritesWithName = [NSMutableArray array];
            [favoritesWithName addObject:point];
        }
        favoritesByCategoryAndName[category] = favoritesByName;
    }

    for (OAFavoriteItem *point in favorites)
    {
        NSString *category = [point getCategory] ?: @"";
        NSString *name = [point getName] ?: @"";
        NSMutableDictionary<NSString *, NSMutableArray<OAFavoriteItem *> *> *favoritesByName = favoritesByCategoryAndName[category];
        if (!favoritesByName)
            favoritesByCategoryAndName[category] = favoritesByName = [NSMutableDictionary dictionary];
        NSMutableArray<OAFavoriteItem *> *favoritesWithName = favoritesByName[name];
        if (!favoritesWithName)
            favoritesByName[name] = favoritesWithName = [NSMutableArray array];

        if (favoritesWithName.count > 0)
            continue;

        if ([point getAltitude] == 0)
            [point initAltitude];
        if (![point isAddressSpecified])
            [self lookupAddress:point];

        OAFavoriteGroup *group = [self getOrCreateGroup:point pointsGroup:pointsGroup];
        if (name.length > 0)
        {
            [point setVisible:group.isVisible];
            if (point.specialPointType == [OASpecialPointType PARKING])
                [point setColor:[point.specialPointType getIconColor]];
            else if (![point getColor])
                [point setColor:group.color];

            [group addPoint:point];
            [mutablePoints addObject:point];
            [favoritesWithName addObject:point];
            addedFavoriteLocations.append(point.favorite);
            favoritesAdded = YES;
            changed = YES;
        }
    }

    if (!addedFavoriteLocations.isEmpty())
        _favoritesCollection->addFavoriteLocations(addedFavoriteLocations, true);
    _cachedFavoritePoints = [mutablePoints copy];

    if (favoritesAdded)
        [[OAAppSettings sharedManager] setShowFavorites:YES];
    return changed;
}

+ (void) recalculateCachedFavPoints
{
    _favoritesCollection->clearFavoriteLocations();
    NSMutableArray *allPoints = [NSMutableArray array];
    for (OAFavoriteGroup *group in _favoriteGroups)
    {
        [allPoints addObjectsFromArray:group.points];
        QList< std::shared_ptr<OsmAnd::IFavoriteLocation> > favoriteLocations;
        for (OAFavoriteItem *point in group.points)
        {
            favoriteLocations.append(point.favorite);
        }
        _favoritesCollection->addFavoriteLocations(favoriteLocations, group == _favoriteGroups.lastObject);
    }
    _cachedFavoritePoints = [allPoints copy];
}

+ (OAFavoriteItem *) getSpecialPoint:(OASpecialPointType *)specialType
{
    for (OAFavoriteItem *item in _cachedFavoritePoints)
    {
        [item initPersonalType];
        if (item.specialPointType == specialType)
            return item;
    }
    return nil;
}

+ (void) setParkingPoint:(double)lat lon:(double)lon address:(NSString *)address pickupDate:(NSDate *)pickupDate addToCalendar:(BOOL)addToCalendar
{
    OASpecialPointType *specialType = OASpecialPointType.PARKING;
    OAFavoriteItem *point = [self getSpecialPoint:specialType];
    if (point)
    {
        [point setIcon:[specialType getIconName]];
        [point setAddress:address];
        [point setPickupTime:pickupDate];
        [point setCalendarEvent:addToCalendar];
        [self editFavorite:point lat:lat lon:lon description:[point getDescription]];
    }
    else
    {
        OAFavoriteItem *point = [[OAFavoriteItem alloc] initWithLat:lat lon:lon name:[specialType getName] category:[specialType getCategory]];
        [point setAddress:address];
        [point setIcon:[specialType getIconName]];
        [point setColor:[specialType getIconColor]];
        [point setTimestamp:[NSDate date]];
        [point setPickupTime:pickupDate];
        [point setCalendarEvent:addToCalendar];
        [self addFavorite:point];
    }
}

+ (void) setSpecialPoint:(OASpecialPointType *)specialType lat:(double)lat lon:(double)lon address:(NSString *)address
{
    OAFavoriteItem *point = [self getSpecialPoint:specialType];
    if (point)
    {
        [point setIcon:[specialType getIconName]];
        [point setAddress:address];
        [self editFavorite:point lat:lat lon:lon description:[point getDescription]];
    }
    else
    {
        OAFavoriteItem *point = [[OAFavoriteItem alloc] initWithLat:lat lon:lon name:[specialType getName] category:[specialType getCategory]];
        [point setAddress:address];
        [point setIcon:[specialType getIconName]];
        [point setColor:[specialType getIconColor]];
        [self addFavorite:point];
    }
}

+ (BOOL) addFavorite:(OAFavoriteItem *)point
{
    return [self addFavorites:@[point]];
}

+ (BOOL) addFavorites:(NSArray<OAFavoriteItem *> *)favorites
{
    return [self addFavorites:favorites
                lookupAddress:YES
                  sortAndSave:YES
                  pointsGroup:nil];
}

+ (NSInteger)copyToFavorites:(NSArray<OAFavoriteItem *> *)favorites
{
    NSInteger duplicateCount = 0;
    NSMutableArray<OAFavoriteItem *> *favoritesToAdd = [NSMutableArray arrayWithCapacity:favorites.count];
    NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *namesByCategory = [NSMutableDictionary dictionary];

    for (OAFavoriteItem *point in favorites)
    {
        NSString *category = [point getCategory] ?: @"";
        NSString *name = [point getName] ?: @"";
        NSMutableSet<NSString *> *names = namesByCategory[category];
        if (!names)
        {
            names = [NSMutableSet set];
            OAFavoriteGroup *group = _flatGroups[category];
            for (OAFavoriteItem *existingPoint in group.points)
            {
                NSString *existingName = [existingPoint getName];
                if (existingName.length > 0)
                    [names addObject:existingName];
            }
            namesByCategory[category] = names;
        }

        if (name.length > 0 && [names containsObject:name])
        {
            duplicateCount++;
            continue;
        }

        [favoritesToAdd addObject:point];
        if (name.length > 0)
            [names addObject:name];
    }

    if (favoritesToAdd.count > 0)
        [self addFavorites:favoritesToAdd];

    return duplicateCount;
}

+ (BOOL)addFavorites:(NSArray<OAFavoriteItem *> *)favorites
       lookupAddress:(BOOL)lookupAddress
         sortAndSave:(BOOL)sortAndSave
         pointsGroup:(OASGpxUtilitiesPointsGroup *)pointsGroup
{
    BOOL res = NO;
    QList<std::shared_ptr<OsmAnd::IFavoriteLocation>> favoriteLocations;
    NSMutableArray *mutablePoints = [_cachedFavoritePoints mutableCopy];

    for (OAFavoriteItem *point in favorites)
    {
        if ([point getAltitude] == 0)
            [point initAltitude];

        if ([point getName].length == 0 && _flatGroups[[point getCategory]])
            continue;
        res = YES;

        if (lookupAddress && ![point isAddressSpecified])
            [self lookupAddress:point];

        OAFavoriteGroup *group = [self getOrCreateGroup:point pointsGroup:pointsGroup];
        if ([point getName].length > 0)
        {
            [point setVisible:group.isVisible];
            if (point.specialPointType == [OASpecialPointType PARKING])
                [point setColor:[point.specialPointType getIconColor]];
            else if (![point getColor])
                [point setColor:group.color];

            [group addPoint:point];
            [mutablePoints addObject:point];
            favoriteLocations.append(point.favorite);
        }
    }

    if (res)
    {
        _cachedFavoritePoints = [mutablePoints copy];
        _favoritesCollection->addFavoriteLocations(favoriteLocations, true);
        [[OAAppSettings sharedManager] setShowFavorites:YES];
        if (sortAndSave)
        {
            [self sortAll];
            [self notifyFavoritesStorageChanged];
            [self saveCurrentPointsIntoFile];
        }
    }
    return res;
}

+ (BOOL)addFavoriteGroups:(NSArray<OAFavoriteGroup *> *)groups
            lookupAddress:(BOOL)lookupAddress
              sortAndSave:(BOOL)sortAndSave
{
    BOOL res = NO;
    NSMutableArray<OAFavoriteItem *> *mutablePoints = [NSMutableArray arrayWithArray:_cachedFavoritePoints];
    QList<std::shared_ptr<OsmAnd::IFavoriteLocation>> favoriteLocations;

    for (OAFavoriteGroup *importGroup in groups)
    {
        @autoreleasepool
        {
            OAFavoriteGroup *group = _flatGroups[importGroup.name];
            if (!group && importGroup.points.count > 0)
                group = [self getOrCreateGroup:importGroup.points.firstObject];
            if (group)
            {
                group.color = importGroup.color;
                group.iconName = importGroup.iconName;
                group.backgroundType = importGroup.backgroundType;
                group.isVisible = importGroup.isVisible;
                group.isPinned = importGroup.isPinned;
            }
            for (OAFavoriteItem *point in importGroup.points)
            {
                if ([point getAltitude] == 0)
                    [point initAltitude];

                if ([point getName].length == 0 && _flatGroups[[point getCategory]])
                    continue;
                res = YES;

                if (lookupAddress && ![point isAddressSpecified])
                    [self lookupAddress:point];

                if (!group)
                    group = [self getOrCreateGroup:point];
                if ([point getName].length > 0)
                {
                    [point setVisible:group.isVisible];
                    if (point.specialPointType == [OASpecialPointType PARKING])
                        [point setColor:[point.specialPointType getIconColor]];
                    else if (![point getColor])
                        [point setColor:group.color];

                    [group addPoint:point];
                    [mutablePoints addObject:point];
                    favoriteLocations.append(point.favorite);
                }
            }
        }
    }

    if (res)
    {
        _cachedFavoritePoints = [mutablePoints copy];
        if (!favoriteLocations.isEmpty())
            _favoritesCollection->addFavoriteLocations(favoriteLocations, true);
        [[OAAppSettings sharedManager] setShowFavorites:YES];
        if (sortAndSave)
        {
            [self sortAll];
            [self notifyFavoritesStorageChanged];
            [self saveCurrentPointsIntoFile];
        }
    }
    return res;
}

+ (void) lookupAddress:(OAFavoriteItem *)point
{
    //TODO: implement
}

+ (NSArray<OAFavoriteItem *> *) getFavoriteItems
{
    return _cachedFavoritePoints;
}

+ (OAFavoriteItem *) getVisibleFavByLat:(double)lat lon:(double)lon
{
    for (OAFavoriteItem *item in _cachedFavoritePoints)
    {
        if ([item isVisible] && [OAUtilities isCoordEqual:[item getLatitude] srcLon:[item getLongitude] destLat:lat destLon:lon upToDigits:6])
            return item;
    }
    return nil;
}

+ (NSMutableDictionary<NSString *, OAFavoriteGroup *> *) getGroups
{
    return _flatGroups;
}

+ (OAFavoriteGroup *)groupByName:(NSString *)nameId
{
    return _flatGroups[nameId];
}

+ (OAFavoriteGroup *)groupByTrimmedName:(NSString *)nameId
{
    OAFavoriteGroup *group = [self groupByName:nameId];
    if (group)
        return group;
    
    NSString *trimmedName = [nameId trim];
    for (OAFavoriteGroup *favoriteGroup in _favoriteGroups)
    {
        NSString *favoriteGroupName = [favoriteGroup.name trim];
        if ([favoriteGroupName isEqualToString:trimmedName])
            return favoriteGroup;
    }

    return nil;
}

+ (OAFavoriteGroup *) getGroupByPoint:(OAFavoriteItem *)favoriteItem
{
    if (favoriteItem)
    {
        return _flatGroups[[favoriteItem getCategory]];
    }
    return nil;
}

+ (NSArray<OAFavoriteItem *> *) getVisibleFavoriteItems
{
    NSMutableArray<OAFavoriteItem *> *res = [NSMutableArray array];
    for (OAFavoriteItem *item in _cachedFavoritePoints)
    {
        if (item.isVisible)
            [res addObject:item];
    }
    return [res copy];
}

+ (BOOL) editFavoriteName:(OAFavoriteItem *)item newName:(NSString *)newName group:(NSString *)group descr:(NSString *)descr address:(NSString *)address
{
    NSString *oldGroup = [item getCategory];

    [item setName:newName];
    [item setCategory:group];
    [item setDescription:descr];
    [item setAddress:address];
    
    if (![oldGroup isEqualToString:group])
    {
        OAFavoriteGroup *old = _flatGroups[oldGroup];
        if (old)
            [old.points removeObject:item];
        
        OAFavoriteGroup *newGroup = [self getOrCreateGroup:item];
        [item setVisible:newGroup.isVisible];
        
        //TODO: change icon for parking points here

        UIColor *defaultColor = [OADefaultFavorite getDefaultColor];
        if (![item getColor] && [item getColor] == defaultColor)
            [item setColor:newGroup.color];

        [newGroup.points addObject:item];
    }
    [self sortAll];
    [self saveCurrentPointsIntoFile];
    return YES;
}

+ (BOOL) editFavorite:(OAFavoriteItem *)item lat:(double)lat lon:(double)lon
{
    return [self editFavorite:item lat:lat lon:lon description:nil];
}

+ (BOOL) editFavorite:(OAFavoriteItem *)item lat:(double)lat lon:(double)lon description:(NSString *)description
{
    _favoritesCollection->removeFavoriteLocation(item.favorite);
    [item setLat:lat lon:lon];
    _favoritesCollection->addFavoriteLocation(item.favorite);
    [item initAltitude];
    
    if (description)
        [item setDescription:description];
    
    [self notifyFavoritesStorageChanged];
    [self saveCurrentPointsIntoFile];
    return YES;
}

+ (BOOL)isGroupNameValidWithText:(NSString *)text
{
    return text.length > 0
    && [text rangeOfCharacterFromSet:kIllegalFileNameCharacters].length == 0
    && ![text isEqualToString:OALocalizedString(@"favorites_item")]
    && ![text isEqualToString:OALocalizedString(@"personal_category_name")]
    && ![text isEqualToString:kPersonalCategory];
}

+ (void)updateGroup:(OAFavoriteGroup *)group
            newName:(NSString *)newName
    saveImmediately:(BOOL)saveImmediately
{
    if (![group.name isEqualToString:newName])
    {
        [_flatGroups removeObjectForKey:group.name];

        group.name = newName;
        OAFavoriteGroup *renamedGroup = _flatGroups[group.name];
        BOOL existing = renamedGroup != nil;
        if (!renamedGroup)
        {
            renamedGroup = group;
            _flatGroups[group.name] = group;
        }
        else
        {
            NSMutableArray *mutableGroups = [_favoriteGroups mutableCopy];
            [mutableGroups removeObject:group];
            _favoriteGroups = [mutableGroups copy];
        }

        for (OAFavoriteItem *point in group.points)
            [point setCategory:newName];

        if (existing)
            [renamedGroup.points addObjectsFromArray:group.points];
    }
    if (saveImmediately)
        [self saveCurrentPointsIntoFile];
}


+ (void)updateGroup:(OAFavoriteGroup *)group
           iconName:(NSString *)iconName
       updatePoints:(BOOL)updatePoints
    updateGroupIcon:(BOOL)updateGroupIcon
    saveImmediately:(BOOL)saveImmediately
         completion:(void (^)(void))completion
{
    NSArray<OAFavoriteItem *> *points = [group.points copy];
    if (!updatePoints || iconName.length > 0 || points.count == 0)
    {
        if (updatePoints)
        {
            for (OAFavoriteItem *point in points)
                [point setIcon:iconName];
        }
        [self finishUpdateGroup:group
                       iconName:iconName
                updateGroupIcon:updateGroupIcon
                saveImmediately:saveImmediately
                     completion:completion];
        return;
    }

    // Capture lookup inputs before leaving the main thread; do not read mutable favorites in the worker.
    NSMutableArray<NSString *> *originNames = [NSMutableArray arrayWithCapacity:points.count];
    NSMutableArray<CLLocation *> *locations = [NSMutableArray arrayWithCapacity:points.count];
    for (OAFavoriteItem *point in points)
    {
        [originNames addObject:[[point getAmenityOriginName] copy] ?: @""];
        [locations addObject:[[CLLocation alloc] initWithLatitude:[point getLatitude] longitude:[point getLongitude]]];
    }

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<NSString *> *iconNames = [NSMutableArray arrayWithCapacity:originNames.count];
        for (NSUInteger i = 0; i < originNames.count; i++)
        {
            @autoreleasepool
            {
                NSString *pointIconName = nil;
                NSString *originName = originNames[i];
                if (originName.length > 0)
                {
                    CLLocationCoordinate2D coordinate = locations[i].coordinate;
                    OAPOI *poi = [OAAmenitySearcher findPOIByOriginName:originName
                                                                lat:coordinate.latitude
                                                                lon:coordinate.longitude];
                    pointIconName = [OABasePointEditingHandler getPoiIconName:poi];
                }
                [iconNames addObject:pointIconName ?: @""];
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            for (NSUInteger i = 0; i < points.count; i++)
                [points[i] setIcon:iconNames[i].length > 0 ? iconNames[i] : nil];
            [self finishUpdateGroup:group
                           iconName:iconName
                    updateGroupIcon:updateGroupIcon
                    saveImmediately:saveImmediately
                         completion:completion];
        });
    });
}

+ (void)finishUpdateGroup:(OAFavoriteGroup *)group
                iconName:(NSString *)iconName
         updateGroupIcon:(BOOL)updateGroupIcon
         saveImmediately:(BOOL)saveImmediately
              completion:(void (^)(void))completion
{
    if (updateGroupIcon)
        group.iconName = iconName;
    if (saveImmediately)
        [self saveCurrentPointsIntoFile];
    if (completion)
        completion();
}

+ (void)updateGroup:(OAFavoriteGroup *)group
              color:(UIColor *)color
       updatePoints:(BOOL)updatePoints
   updateGroupColor:(BOOL)updateGroupColor
    saveImmediately:(BOOL)saveImmediately
{
    if (updatePoints)
        for (OAFavoriteItem *point in group.points)
            [point setColor:color];

    if (updateGroupColor)
        group.color = color;
    if (saveImmediately)
        [self saveCurrentPointsIntoFile];
}

+ (void)updateGroup:(OAFavoriteGroup *)group
 backgroundIconName:(NSString *)backgroundIconName
       updatePoints:(BOOL)updatePoints
   updateGroupShape:(BOOL)updateGroupShape
    saveImmediately:(BOOL)saveImmediately
{
    if (updatePoints)
        for (OAFavoriteItem *point in group.points)
            [point setBackgroundIcon:backgroundIconName];

    if (updateGroupShape)
        group.backgroundType = backgroundIconName;
    if (saveImmediately)
        [self saveCurrentPointsIntoFile];
}

+ (void)updateGroup:(OAFavoriteGroup *)group
            visible:(BOOL)visible
    saveImmediately:(BOOL)saveImmediately
{
    for (OAFavoriteItem *point in group.points)
        [point setVisible:visible];

    group.isVisible = visible;
    if (saveImmediately)
        [self saveCurrentPointsIntoFile];
}

+ (void)updateGroup:(OAFavoriteGroup *)group
             pinned:(BOOL)pinned
    saveImmediately:(BOOL)saveImmediately
{
    group.isPinned = pinned;
    if (saveImmediately)
        [self saveCurrentPointsIntoFile];
}

+ (void) saveCurrentPointsIntoFile
{
    [self saveCurrentPointsIntoFile:YES];
}

+ (void) saveCurrentPointsIntoFile:(BOOL)async
{
    [_favQueue cancelAllOperations];

    __block NSArray<OAFavoriteGroup *> *favoriteGroups = [[NSArray alloc] initWithArray:_favoriteGroups copyItems:YES];
    __block NSBlockOperation *operation;
    operation = [NSBlockOperation blockOperationWithBlock:^{

        if ([operation isCancelled])
            return;

        NSMutableDictionary<NSString *, OAFavoriteGroup *> *fileGroups = [NSMutableDictionary dictionary];
        NSMutableSet<NSString *> *deletedPoints = [NSMutableSet set];

        for (NSString *file in [self getGroupFiles])
        {
            @autoreleasepool {
                [self loadFileGroups:file groups:fileGroups];
            }
            if ([operation isCancelled])
                return;
        }

        // Reuse the same disk snapshot for deletion detection and saving.
        for (OAFavoriteGroup *group in fileGroups.allValues)
            for (OAFavoriteItem *point in group.points)
                [deletedPoints addObject:[point getKey]];

        // Keep only deleted point keys.
        for (OAFavoriteItem *point in [self getPointsFromGroups:favoriteGroups])
            [deletedPoints removeObject:[point getKey]];

        if ([operation isCancelled])
            return;

        [self saveFiles:favoriteGroups fileGroups:fileGroups deleted:deletedPoints];

        // Refresh cached file sizes after all group files have been written.
        [self notifyFavoritesStorageChanged];

        // Save groups to backup file
        [self backup];
    }];

    [_favQueue addOperations:@[operation] waitUntilFinished:!async];
}

+ (NSArray<OAFavoriteItem *> *)getPointsFromGroups:(NSArray<OAFavoriteGroup *> *)groups
{
    NSMutableArray<OAFavoriteItem *> *favouritePoints = [NSMutableArray array];
    for (OAFavoriteGroup *group in groups)
        [favouritePoints addObjectsFromArray:group.points];

    return favouritePoints;
}

+ (void)saveFiles:(NSArray<OAFavoriteGroup *> *)localGroups
        fileGroups:(NSDictionary<NSString *, OAFavoriteGroup *> *)fileGroups
           deleted:(NSSet<NSString *> *)deleted
{
    [self saveFileGroups:localGroups fileGroups:fileGroups];
    [self saveLocalGroups:localGroups fileGroups:fileGroups deleted:deleted];
}

+ (void)saveFileGroups:(NSArray<OAFavoriteGroup *> *)localGroups
            fileGroups:(NSDictionary<NSString *, OAFavoriteGroup *> *)fileGroups
{
    for (OAFavoriteGroup *fileGroup in fileGroups.allValues)
    {
        // Search corresponding group in memory
        BOOL hasLocalGroup = NO;
        for (OAFavoriteGroup *group in localGroups)
        {
            if ([group.name isEqualToString:fileGroup.name])
            {
                hasLocalGroup = YES;
                break;
            }
        }
        // Delete external group file if it does not exist in local groups
        if (!hasLocalGroup)
        {
            NSString *fileGroupPath = [OsmAndApp.instance favoritesStorageFilename:fileGroup.name];
            [[NSFileManager defaultManager] removeItemAtPath:fileGroupPath error:nil];
        }
    }
}

+ (void)saveLocalGroups:(NSArray<OAFavoriteGroup *> *)localGroups
             fileGroups:(NSDictionary<NSString *, OAFavoriteGroup *> *)fileGroups
                deleted:(NSSet<NSString *> *)deleted
{
    NSOperationQueue *saveQueue = [[NSOperationQueue alloc] init];
    saveQueue.maxConcurrentOperationCount = 2;
    saveQueue.qualityOfService = NSQualityOfServiceUserInitiated;
    NSMutableDictionary<NSString *, NSOperation *> *operationsByPath = [NSMutableDictionary dictionary];

    for (OAFavoriteGroup *localGroup in localGroups)
    {
        OAFavoriteGroup *fileGroup = fileGroups[localGroup.name];
        // Collect non deleted points from external group
        NSMutableDictionary<NSString *, OAFavoriteItem *> *all = [NSMutableDictionary dictionary];
        if (fileGroup)
        {
            for (OAFavoriteItem *point in fileGroup.points)
            {
                NSString *key = [point getKey];
                if (![deleted containsObject:key])
                    all[key] = point;
            }
        }
        // Remove already existing in memory
        NSArray<OAFavoriteItem *> *localPoints = localGroup.points;
        for (OAFavoriteItem *point in localPoints)
            [all removeObjectForKey:[point getKey]];

        // save favoritePoints from memory in order to update existing
        [localGroup.points addObjectsFromArray:all.allValues];
        // Save file if group changed
        if (![localGroup isEqual:fileGroup])
        {
            NSString *fileGroupPath = [OsmAndApp.instance favoritesStorageFilename:localGroup.name];

            // Prepare each GPX serially; only independent GPX snapshots are written in parallel.
            OASGpxFile *gpx = [self asGpxFile:@[localGroup]];
            NSBlockOperation *operation = [NSBlockOperation blockOperationWithBlock:^{
                @autoreleasepool {
                    [OASGpxUtilities.shared writeGpxFileFile:[[OASKFile alloc] initWithFilePath:fileGroupPath] gpxFile:gpx];
                }
            }];
            // Encoded group names may resolve to the same file. Preserve their write order.
            NSString *pathKey = fileGroupPath.precomposedStringWithCanonicalMapping.lowercaseString;
            NSOperation *previousOperation = operationsByPath[pathKey];
            if (previousOperation)
                [operation addDependency:previousOperation];
            operationsByPath[pathKey] = operation;
            [saveQueue addOperation:operation];
        }
    }

    [saveQueue waitUntilAllOperationsAreFinished];
}

+ (void)saveFile:(NSArray<OAFavoriteGroup *> *)favoriteGroups file:(NSString *)file
{
    OASGpxFile *gpx = [self asGpxFile:favoriteGroups];
    [OASGpxUtilities.shared writeGpxFileFile:[[OASKFile alloc] initWithFilePath:file] gpxFile:gpx];
}

+ (void) backup
{
    [self.class backup:[self.class getBackupFile]];
}

+ (void) backup:(NSString *)backupFileName
{
    NSFileManager *manager = [NSFileManager defaultManager];
    NSString *favoritesPath = OsmAndApp.instance.favoritesPath;
    QList<QString> filesList;
    NSArray<NSString *> *files = [manager contentsOfDirectoryAtPath:favoritesPath error:nil];
    for (NSString *file in files)
        filesList << QString::fromNSString([favoritesPath stringByAppendingPathComponent:file]);

    bool ok = !filesList.isEmpty();
    if (ok)
    {
        const auto backupFile = QString::fromNSString(backupFileName);
        const auto basePath = QString::fromNSString(favoritesPath);
        OsmAnd::ArchiveWriter archiveWriter;
        ok = false;
        archiveWriter.createArchive(&ok, backupFile, filesList, basePath);
    }
    if (!ok)
        NSLog(@"ERROR: Favorites backup failed");

    [self.class clearOldBackups:[self.class getBackupFiles] maxCount:BACKUP_MAX_COUNT];
}

+ (void) clearOldBackups:(NSArray *)files maxCount:(int)maxCount
{
    if (files.count < maxCount)
        return;

    // sort in order from oldest to newest
    NSArray* sortedFiles = [files sortedArrayUsingComparator:^(id file1, id file2) {
        return [[file2 objectForKey:@"lastDate"] compare:[file1 objectForKey:@"lastDate"]];
    }];

    NSFileManager *manager = [NSFileManager defaultManager];
    for (int i = (int) sortedFiles.count; i > maxCount; --i)
        [manager removeItemAtPath:sortedFiles[i - 1][@"path"] error:nil];
}

+ (NSString *) getBackupFile
{
    [self.class clearOldBackups:[self.class getBackupFilesForToday] maxCount:BACKUP_MAX_PER_DAY];

    NSDateFormatter *dateFormatter = [[NSDateFormatter alloc] init];
    [dateFormatter setDateFormat:@"yyyy_MM_dd_HH_mm_ss"];
    NSString *fileName = [[dateFormatter stringFromDate:NSDate.date] stringByAppendingString:GPX_ZIP_FILE_EXT];
    return [OsmAndApp.instance.favoritesBackupPath stringByAppendingPathComponent:fileName];
}

+ (NSArray *) getBackupFilesForToday
{
    NSMutableArray *result = [NSMutableArray array];
    NSArray *files = [self.class getBackupFiles];

    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *dateComponents = [cal components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:NSDate.date];
    [dateComponents setHour:0];
    [dateComponents setMinute:0];
    [dateComponents setSecond:0];
    NSDate *startDayTime = [cal dateFromComponents:dateComponents];

    for (NSDictionary *file in files)
    {
        NSDate *lastModifiedDate = file[@"lastDate"];
        if ([lastModifiedDate compare:startDayTime] != NSOrderedAscending)
            [result addObject:file];
    }
    return [NSArray arrayWithArray:result];
}

+ (NSArray *) getBackupFiles
{
    NSString *backupPath = OsmAndApp.instance.favoritesBackupPath;
    NSFileManager *manager = [NSFileManager defaultManager];
    NSArray<NSString *> *files = [manager contentsOfDirectoryAtPath:backupPath error:nil];

    // acquire modification dates
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:files.count];
    for (NSString* file in files)
        if ([file hasSuffix:GPX_ZIP_FILE_EXT])
        {
            NSString* filePath = [backupPath stringByAppendingPathComponent:file];
            NSError *err = nil;
            NSDictionary<NSFileAttributeKey, id> *attrs = [manager attributesOfItemAtPath:filePath error:&err];
            [result addObject:@{ @"path": filePath, @"lastDate" : attrs.fileModificationDate}];
        }

    return [NSArray arrayWithArray:result];
}

+ (NSArray<NSString *> *) getGroupFiles
{
    NSString *favoritesPath = OsmAndApp.instance.favoritesPath;
    NSFileManager *manager = [NSFileManager defaultManager];
    NSArray<NSString *> *files = [manager contentsOfDirectoryAtPath:favoritesPath error:nil];

    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithCapacity:files.count];
    for (NSString* file in files)
        if ([file hasSuffix:GPX_FILE_EXT])
        {
            NSString* filePath = [favoritesPath stringByAppendingPathComponent:file];
            [result addObject:filePath];
        }

    return [NSArray arrayWithArray:result];
}

+ (void) sortAll
{
    NSArray *sortedGroups = [_favoriteGroups sortedArrayUsingComparator:^NSComparisonResult(OAFavoriteGroup *obj1, OAFavoriteGroup *obj2) {
        if ([obj1 isPersonal])
            return NSOrderedAscending;
        else if ([obj2 isPersonal])
            return NSOrderedDescending;
        else
            return [obj1.name compare:obj2.name options:NSCaseInsensitiveSearch];
    }];
    for (OAFavoriteGroup *group in sortedGroups)
    {
        NSArray *sortedPoints = [group.points sortedArrayUsingComparator:^NSComparisonResult(OAFavoriteItem *obj1, OAFavoriteItem *obj2) {
            NSString *title1 = [obj1 getDisplayName];
            NSString *title2 = [obj2 getDisplayName];
            return [title1 compare:title2 options:NSCaseInsensitiveSearch];
        }];
        group.points = [NSMutableArray arrayWithArray:sortedPoints];
        
    }
    
    if (_cachedFavoritePoints)
    {
        NSArray *sortedCachedPoints = [_cachedFavoritePoints sortedArrayUsingComparator:^NSComparisonResult(OAFavoriteItem *obj1, OAFavoriteItem *obj2) {
            NSString *title1 = [obj1 getDisplayName];
            NSString *title2 = [obj2 getDisplayName];
            return [title1 compare:title2 options:NSCaseInsensitiveSearch];
        }];
        _cachedFavoritePoints = sortedCachedPoints;
    }

    _favoriteGroups = [sortedGroups copy];
}

+ (OAFavoriteGroup *)getOrCreateGroup:(OAFavoriteItem *)item
{
    return [self getOrCreateGroup:item pointsGroup:nil];
}

+ (OAFavoriteGroup *)getOrCreateGroup:(OAFavoriteItem *)item
                          pointsGroup:(OASGpxUtilitiesPointsGroup *)pointsGroup
{
    OAFavoriteGroup *favoriteGroup = _flatGroups[[item getCategory]];
    
    if (!favoriteGroup)
    {
        favoriteGroup = [[OAFavoriteGroup alloc] initWithPoint:item];
        _flatGroups[favoriteGroup.name] = favoriteGroup;
        _favoriteGroups = [_favoriteGroups arrayByAddingObject:favoriteGroup];
    }
    [self updateGroupAppearance:favoriteGroup pointsGroup:pointsGroup];
    
    return favoriteGroup;
}

+ (void)updateGroupAppearance:(OAFavoriteGroup *)favoriteGroup
                  pointsGroup:(OASGpxUtilitiesPointsGroup *)pointsGroup
{
    if (favoriteGroup && pointsGroup)
    {
        favoriteGroup.color = UIColorFromRGB(pointsGroup.color) ;
        favoriteGroup.iconName = pointsGroup.iconName;
        favoriteGroup.backgroundType = pointsGroup.backgroundType;
        favoriteGroup.isVisible = ![pointsGroup isHidden];
        favoriteGroup.isPinned = pointsGroup.isPinned.boolValue;
    }
}

+ (void)addFavoriteGroup:(NSString *)name
                   color:(UIColor *)color
                iconName:(NSString *)iconName
      backgroundIconName:(NSString *)backgroundIconName
{
    OAFavoriteGroup *group = [[OAFavoriteGroup alloc] initWithName:name
                                                         isVisible:YES
                                                             color:color];
    group.iconName = iconName;
    group.backgroundType = backgroundIconName;
    _flatGroups[group.name] = group;
    _favoriteGroups = [_favoriteGroups arrayByAddingObject:group];
    
    [[OAGPXAppearanceCollection sharedInstance] saveFavoriteColorsIfNeeded:@[group]];
}


+ (void)deleteFavorites:(NSArray<OAFavoriteItem *> *)favorites saveImmediately:(BOOL)saveImmediately
{
    QList< std::shared_ptr<OsmAnd::IFavoriteLocation> > favoriteLocations;
    for (OAFavoriteItem *favorite in favorites)
    {
        favoriteLocations.append(favorite.favorite);
        OAFavoriteGroup *group = _flatGroups[[favorite getCategory]];
        if (group)
            [group.points removeObjectIdenticalTo:favorite];
    }
    [self removeFavoritePoints:favorites favoriteLocations:favoriteLocations];
    if (saveImmediately)
        [self saveCurrentPointsIntoFile];
}

+ (void)removeFavoritePoints:(NSArray<OAFavoriteItem *> *)favorites
           favoriteLocations:(const QList<std::shared_ptr<OsmAnd::IFavoriteLocation>> &)favoriteLocations
{
    // RemoveObjectIdenticalTo to remove only exact instances and prevent accidental removal of duplicates.
    NSMutableArray *mutablePoints = [_cachedFavoritePoints mutableCopy];
    for (OAFavoriteItem *favoriteToRemove in favorites)
        [mutablePoints removeObjectIdenticalTo:favoriteToRemove];
    
    _cachedFavoritePoints = [mutablePoints copy];
    _favoritesCollection->removeFavoriteLocations(favoriteLocations);
}

+ (BOOL) deleteNewFavoriteItem:(OAFavoriteItem *)favoritesItem
{
    return [self.class deleteFavoriteGroups:nil andFavoritesItems:@[favoritesItem] isNewFavorite:YES];
}

+ (BOOL) deleteFavoriteGroups:(NSArray<OAFavoriteGroup *> *)groupsToDelete andFavoritesItems:(NSArray<OAFavoriteItem *> *)favoritesItems
{
    return [self.class deleteFavoriteGroups:groupsToDelete andFavoritesItems:favoritesItems isNewFavorite:NO];
}

+ (BOOL)deleteFavoriteGroups:(NSArray<OAFavoriteGroup *> *)groupsToDelete
           andFavoritesItems:(NSArray<OAFavoriteItem *> *)favoritesItems
               isNewFavorite:(BOOL)isNewFavorite
{
    if (favoritesItems)
    {
        [self deleteFavorites:favoritesItems.copy saveImmediately:NO];
        
        for (OAFavoriteItem *item in favoritesItems)
        {
            OAFavoriteGroup *group = _flatGroups[[item getCategory]];
            
            if (group && group.points.count == 0 && (!isNewFavorite || (isNewFavorite && group.name.length > 0)))
            {
                [_flatGroups removeObjectForKey:group.name];
                _favoriteGroups = [_favoriteGroups filteredArrayUsingPredicate:
                                   [NSPredicate predicateWithFormat:@"SELF != %@", group]];
            }
        }
    }
    
    if (groupsToDelete)
    {
        for (OAFavoriteGroup *group in groupsToDelete)
        {
            [self deleteFavorites:group.points.copy saveImmediately:NO];
            [_flatGroups removeObjectForKey:group.name];
            _favoriteGroups = [_favoriteGroups filteredArrayUsingPredicate:
                               [NSPredicate predicateWithFormat:@"SELF != %@", group]];
        }
    }
    
    if (!isNewFavorite)
    {
        [self recalculateCachedFavPoints];
        [self notifyFavoritesStorageChanged];
        [self saveCurrentPointsIntoFile];
    }
    
    return YES;
}


+ (NSDictionary<NSString *, NSString *> *) checkDuplicates:(OAFavoriteItem *)point
{
    NSString *name = [point getName];
    NSString *index = @"";
    int number = 0;
    BOOL fl = YES;
    while (fl)
    {
        fl = NO;
        for (OAFavoriteItem *fp in _cachedFavoritePoints)
        {
            if ([[fp getName] isEqualToString:name]
                    && [[fp getCategory] isEqualToString:[point getCategory]])
            {
                number++;
                index = [NSString stringWithFormat:@" (%i)", number];
                name = [[point getName] stringByAppendingString:index];
                fl = YES;
                break;
            }
        }
    }
    if (index.length > 0)
    {
        [point setName:name];
        return @{ @"name": name, @"status": @"duplicate" };
    }
    return nil;
}

+ (NSArray<NSString *> *) getFlatBackgroundIconNamesList
{
    if (!_flatBackgroundIcons)
        _flatBackgroundIcons = @[@"circle", @"octagon", @"square"];
    return _flatBackgroundIcons;
}

+ (NSArray<NSString *> *) getFlatBackgroundContourIconNamesList
{
    if (!_flatBackgroundContourIcons)
        _flatBackgroundContourIcons = @[ACImageNameBgPointCircleContour, ACImageNameBgPointOctagonContour, ACImageNameBgPointSquareContour];
    return _flatBackgroundContourIcons;
}

+ (OASGpxFile *)asGpxFile:(NSArray<OAFavoriteGroup *> *)favoriteGroups
{
    OASGpxFile *gpx = [[OASGpxFile alloc] initWithAuthor:[OAAppVersion getFullVersionWithAppName]];
    for (OAFavoriteGroup *group in favoriteGroups)
        [gpx addPointsGroupGroup:[group toPointsGroup]];

    return gpx;
}

+ (void) addParkingReminderToCalendar
{
    EKEventStore *eventStore = [[EKEventStore alloc] init];
    
    void (^createEvent)(void) = ^{
        EKEvent *event = [EKEvent eventWithEventStore:eventStore];
        event.title = OALocalizedString(@"pickup_car");
        
        OAParkingPositionPlugin *plugin = (OAParkingPositionPlugin *)[OAPluginsHelper getPlugin:OAParkingPositionPlugin.class];
        if (plugin)
        {
            if (plugin.getEventIdentifier)
                [self.class removeParkingReminderFromCalendar];
            
            NSDate *pickupDate = [NSDate dateWithTimeIntervalSince1970:plugin.getParkingTime / 1000];
            event.startDate = pickupDate;
            event.endDate = pickupDate;
            
            [event addAlarm:[EKAlarm alarmWithRelativeOffset:-60.0 * 5.0]];
            [event setCalendar:[eventStore defaultCalendarForNewEvents]];
            NSError *err;
            [eventStore saveEvent:event span:EKSpanThisEvent error:&err];
            if (err)
            {
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil message:err.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_ok") style:UIAlertActionStyleCancel handler:nil]];
                [UIApplication.sharedApplication.mainWindow.rootViewController presentViewController:alert animated:YES completion:nil];
            }
            else
            {
                [plugin setEventIdentifier:[event.eventIdentifier copy]];

                NSDateFormatter *dateFormatter = [[NSDateFormatter alloc] init];
                [dateFormatter setDateStyle:NSDateFormatterNoStyle];
                [dateFormatter setTimeStyle:NSDateFormatterShortStyle];
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:OALocalizedString(@"calendar_new_event_title")
                                                                               message:[NSString stringWithFormat:OALocalizedString(@"calendar_new_event_message"),
                                                                                        [dateFormatter stringFromDate:pickupDate]]
                                                                        preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_ok") style:UIAlertActionStyleCancel handler:nil]];
                [UIApplication.sharedApplication.mainWindow.rootViewController presentViewController:alert animated:YES completion:nil];
            }
        }
    };
    
    void (^requestAccessCompletionHandler)(BOOL, NSError *) = ^(BOOL granted, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error)
            {
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:OALocalizedString(@"cannot_access_calendar") message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_ok") style:UIAlertActionStyleCancel handler:nil]];
                [UIApplication.sharedApplication.mainWindow.rootViewController presentViewController:alert animated:YES completion:nil];
            }
            else if (!granted)
            {
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:OALocalizedString(@"cannot_access_calendar") message:OALocalizedString(@"reminder_not_set_text") preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_ok") style:UIAlertActionStyleCancel handler:nil]];
                [UIApplication.sharedApplication.mainWindow.rootViewController presentViewController:alert animated:YES completion:nil];
            }
            else
            {
                createEvent();
            }
        });
    };
    
    if (@available(iOS 17.0, *))
        [eventStore requestWriteOnlyAccessToEventsWithCompletion:requestAccessCompletionHandler];
    else
        [eventStore requestAccessToEntityType:EKEntityTypeEvent completion:requestAccessCompletionHandler];
}

+ (void) removeParkingReminderFromCalendar
{
    OAParkingPositionPlugin *plugin = (OAParkingPositionPlugin *) [OAPluginsHelper getPlugin:OAParkingPositionPlugin.class];
    if (plugin)
    {
        if (plugin.getEventIdentifier)
        {
            EKEventStore *eventStore = [[EKEventStore alloc] init];
            EKEvent *event = [eventStore eventWithIdentifier:plugin.getEventIdentifier];
            NSError *error;
            if (![eventStore removeEvent:event span:EKSpanFutureEvents error:&error])
                NSLog(@"%@", [error localizedDescription]);
            else
                [plugin setEventIdentifier:nil];
        }
    }
}

+ (UIImage *) getCompositeIcon:(NSString *)icon backgroundIcon:(NSString *)backgroundIcon color:(UIColor *)color
{
    if (!icon)
        icon = DEFAULT_ICON_NAME_KEY;
    if (!backgroundIcon)
        backgroundIcon = DEFAULT_ICON_SHAPE_KEY;
    if (!color)
        color = [OADefaultFavorite getDefaultColor];
    
    UIImage *resultImg;
    NSString *backgrounfIconName = [@"bg_point_" stringByAppendingString:backgroundIcon];
    UIImage *backgroundImg = [UIImage imageNamed:backgrounfIconName];
    if (!backgroundImg)
        backgroundImg = [UIImage imageNamed:[@"bg_point_" stringByAppendingString:DEFAULT_ICON_SHAPE_KEY]];
    backgroundImg = [OAUtilities tintImageWithColor:backgroundImg color:color];

    NSString *iconName = icon;
    if (![iconName hasPrefix:@"mx_"])
        iconName = [@"mx_" stringByAppendingString:iconName];
    UIImage *iconImg = [OAUtilities getMxIcon:iconName];
    iconImg = [OAUtilities tintImageWithColor:iconImg color:UIColor.whiteColor];

    CGFloat centredIconOffset = (backgroundImg.size.width - iconImg.size.width) / 2.0;
    UIGraphicsBeginImageContextWithOptions(backgroundImg.size, NO, [UIScreen mainScreen].scale);
    [backgroundImg drawInRect:CGRectMake(0.0, 0.0, backgroundImg.size.width, backgroundImg.size.height)];
    [iconImg drawInRect:CGRectMake(centredIconOffset, centredIconOffset, iconImg.size.width, iconImg.size.height)];
    resultImg = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    
    return resultImg;
}

+ (BOOL) hasFavoriteAt:(CLLocationCoordinate2D)location
{
    for (OAFavoriteItem *item in _cachedFavoritePoints)
    {
        double lon = OsmAnd::Utilities::get31LongitudeX(item.favorite->getPosition31().x);
        double lat = OsmAnd::Utilities::get31LatitudeY(item.favorite->getPosition31().y);
        if ([OAUtilities isCoordEqual:lat srcLon:lon destLat:location.latitude destLon:location.longitude])
        {
            return YES;
        }
    }

    return NO;
}

+ (NSArray<OAFavoriteItem *> *)wptAsFavorites:(NSArray<OASWptPt *> *)points
                              defaultCategory:(NSString *)defaultCategory
{
    NSMutableArray<OAFavoriteItem *> *favorites = [NSMutableArray array];
    for (OASWptPt *point in points)
    {
        if (!point.name || point.name.length == 0)
            point.name = OALocalizedString(@"shared_string_waypoint");
        NSString *category = point.category ? point.category : defaultCategory;
        [favorites addObject:[OAFavoriteItem fromWpt:point category:category]];
    }
    return favorites;
}

@end

@interface OAFavoriteGroup ()

- (void)updateMissingAppearanceFromPoint:(OAFavoriteItem *)point;
- (void)applyMissingAppearanceToPoint:(OAFavoriteItem *)point;
+ (BOOL)isBaseFavoriteOrPersonalGroup:(NSString *)name;

@end

@implementation OAFavoriteGroup

- (instancetype)init
{
    self = [super init];
    if (self)
    {
        _points = [NSMutableArray array];
        _isVisible = YES;
    }
    return self;
}

- (BOOL)isEqual:(id)object {
    if (self == object) {
        return YES;
    }

    if (![object isKindOfClass:[OAFavoriteGroup class]]) {
        return NO;
    }

    OAFavoriteGroup *otherGroup = (OAFavoriteGroup *)object;
    return ([self.name isEqualToString:otherGroup.name] &&
            [self.color isEqual:otherGroup.color] &&
            self.isVisible == otherGroup.isVisible &&
            self.isPinned == otherGroup.isPinned &&
            [self.iconName isEqualToString:otherGroup.iconName] &&
            [self.backgroundType isEqualToString:otherGroup.backgroundType] &&
            [self.points isEqualToArray:otherGroup.points]);
}


- (instancetype)initWithPoint:(OAFavoriteItem *)point
{
    self = [self init];
    if (self)
    {
        _name = [point getCategory];
        _color = [point getInternalColor];
        _isVisible = [point isVisible];
        self.iconName = [point getInternalIcon];
        _backgroundType = [point getInternalBackgroundIcon];
    }
    return self;
}

- (instancetype) initWithName:(NSString *)name isVisible:(BOOL)isVisible color:(UIColor *)color
{
    self = [self init];
    if (self)
    {
        _name = name;
        _isVisible = isVisible;
        _color = color;
    }
    return self;
}

- (instancetype) initWithPoints:(NSArray<OAFavoriteItem *> *)points name:(NSString *)name isVisible:(BOOL)isVisible color:(UIColor *)color
{
    self = [self init];
    if (self)
    {
        [_points addObjectsFromArray:points];
        _name = name;
        _isVisible = isVisible;
        _color = color;
    }
    return self;
}

- (void) addPoint:(OAFavoriteItem *)point
{
    [self updateMissingAppearanceFromPoint:point];
    [_points addObject:point];
}

- (void)updateMissingAppearanceFromPoint:(OAFavoriteItem *)point
{
    UIColor *pointColor = [point getInternalColor];
    if ((_color == nil || [_color toRGBNumber] == 0) && pointColor)
        _color = pointColor;

    NSString *pointBackground = [point getInternalBackgroundIcon];
    if (_backgroundType.length == 0 && pointBackground.length > 0)
        _backgroundType = pointBackground;
}

- (void)applyMissingAppearanceToPoint:(OAFavoriteItem *)point
{
    if (_color != nil && [_color toRGBNumber] != 0 && ![point getInternalColor])
        [point setColor:_color];

    if (_iconName.length > 0 && [point getInternalIcon].length == 0)
        [point setIcon:_iconName];

    if (_backgroundType.length > 0 && [point getInternalBackgroundIcon].length == 0)
        [point setBackgroundIcon:_backgroundType];
}

- (BOOL)hasColor
{
    return _color != nil && [_color toRGBNumber] != 0;
}

- (void)setIconName:(NSString *)iconName
{
    _iconName = [self removePrefix:@"mx_" fromValue:iconName];
}

- (UIColor *) color
{
    if (_color != nil && [_color toRGBNumber] != 0)
        return [UIColor colorRGB:_color equalToColorRGB:UIColor.whiteColor] ? [OADefaultFavorite getDefaultColor] : _color;
    else
        return [OADefaultFavorite getDefaultColor];
}

- (BOOL) isPersonal
{
    return [OAFavoriteGroup isPersonal:self.name];
}

+ (BOOL) isPersonal:(NSString *)name
{
    return [name isEqualToString:kPersonalCategory];
}

+ (BOOL)isBaseFavoriteOrPersonalGroup:(NSString *)name
{
    return name.length == 0 || [self isPersonal:name];
}

+ (BOOL) isPersonalCategoryDisplayName:(NSString *)name
{
    return [name isEqualToString:OALocalizedString(@"personal_category_name")];
}

+ (NSString *) getDisplayName:(NSString *)name
{
    if ([OAFavoriteGroup isPersonal:name])
        return OALocalizedString(@"personal_category_name");
    else if (name.length == 0)
        return OALocalizedString(kDefaultCategoryKey);
    else
        return name;
}

+ (NSString *) convertDisplayNameToGroupIdName:(NSString *)name
{
    if ([self isPersonalCategoryDisplayName:name])
        return kPersonalCategory;
    else if ([name isEqualToString:OALocalizedString(kDefaultCategoryKey)])
        return @"";
    return name;
}

- (OASGpxUtilitiesPointsGroup *)toPointsGroup
{
    NSString *mxPrefix = @"mx_";
    NSString *iconName = [self removePrefix:mxPrefix fromValue:_iconName];
    OASBoolean *pinned = [OASBoolean numberWithBool:_isPinned];
    OASGpxUtilitiesPointsGroup *pointsGroup = [[OASGpxUtilitiesPointsGroup alloc] initWithName:_name iconName:iconName backgroundType:_backgroundType color:[self color].toARGBNumber hidden:!_isVisible pinned:pinned];
    NSMutableArray<OASWptPt *> *points = [NSMutableArray arrayWithCapacity:_points.count];
    
    for (OAFavoriteItem *point in _points)
    {
        OASWptPt *wpt = [point toWpt];
        // Normalize the exported icon without triggering favorite/map updates while saving.
        NSString *pointIconName = [wpt getIconName];
        if ([pointIconName hasPrefix:mxPrefix])
        {
            pointIconName = [self removePrefix:mxPrefix fromValue:pointIconName];
            [wpt setIconNameIconName:pointIconName.length > 0 ? pointIconName : DEFAULT_ICON_NAME_KEY];
        }
        [points addObject:wpt];
    }
    
    pointsGroup.points = points;
    return pointsGroup;
}

- (NSString *)removePrefix:(NSString *)prefix fromValue:(NSString *)value
{
    return value && [value hasPrefix:prefix] ? [value substringFromIndex:prefix.length] : value;
}

+ (OAFavoriteGroup *)fromPointsGroup:(OASGpxUtilitiesPointsGroup *)pointsGroup
{
    OAFavoriteGroup *favoriteGroup = [[OAFavoriteGroup alloc] init];
    favoriteGroup.name = pointsGroup.name;
    favoriteGroup.color = pointsGroup.color != 0 ? UIColorFromRGB(pointsGroup.color) : nil;
    favoriteGroup.iconName = pointsGroup.iconName;
    favoriteGroup.backgroundType = pointsGroup.backgroundType;
    favoriteGroup.isPinned = pointsGroup.isPinned ? pointsGroup.isPinned.boolValue : [self isBaseFavoriteOrPersonalGroup:favoriteGroup.name ?: @""];
    for (OASWptPt *point in pointsGroup.points)
    {
        OAFavoriteItem *favorite = [OAFavoriteItem fromWpt:point category:nil];
        [favoriteGroup applyMissingAppearanceToPoint:favorite];
        [favoriteGroup addPoint:favorite];
    }
    
    if (favoriteGroup.points && favoriteGroup.points.count > 0)
        favoriteGroup.isVisible = favoriteGroup.points[0].isVisible;
    
    return favoriteGroup;
}

#pragma mark NSCopying

- (id) copyWithZone:(NSZone *)zone
{
    OAFavoriteGroup *clone = [[OAFavoriteGroup alloc] initWithPoints:_points name:_name isVisible:_isVisible color:_color];
    clone.isPinned = _isPinned;
    clone.iconName = _iconName;
    clone.backgroundType = _backgroundType;
    return clone;
}

@end
