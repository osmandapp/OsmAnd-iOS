//
//  OAOsmEditsExport.m
//  OsmAnd
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//
//  OsmAnd/src/net/osmand/plus/plugins/osmedit/asynctasks/ShareOsmPointsAsyncTask.java

#import "OAOsmEditsExport.h"
#import "OAOsmPoint.h"
#import "OAOpenStreetMapPoint.h"
#import "OAOsmNotePoint.h"
#import "OANode.h"
#import "OAWay.h"
#import "OAAppVersion.h"
#import "OsmAndSharedWrapper.h"

@implementation OAOsmEditsExport
{
    NSArray<OAOsmPoint *> *_points;
}

- (instancetype)initWithPoints:(NSArray<OAOsmPoint *> *)points
{
    self = [super init];
    if (self)
        _points = points;
    return self;
}

- (BOOL)hasPoiEdits
{
    return [self hasGroup:EOAGroupPoi];
}

- (BOOL)hasOscEdits
{
    for (OAOsmPoint *point in _points)
    {
        if ([self isOscEdit:point])
            return YES;
    }
    return NO;
}

// The edits database keeps no node list of a way, and a way without nodes would lose
// its geometry on upload, so OSC gets node edits only (as on Android).
- (BOOL)isOscEdit:(OAOsmPoint *)point
{
    return [point isKindOfClass:OAOpenStreetMapPoint.class] && [[(OAOpenStreetMapPoint *) point getEntity] isKindOfClass:OANode.class];
}

- (BOOL)hasGroup:(EOAGroup)group
{
    for (OAOsmPoint *point in _points)
    {
        if ([point getGroup] == group)
            return YES;
    }
    return NO;
}

- (nullable NSURL *)writeFile:(EOAOsmEditsFileType)type
{
    NSString *fileName = [[self fileName] stringByAppendingPathExtension:type == EOAOsmEditsFileTypeOsc ? @"osc" : @"gpx"];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:fileName];
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    if (type == EOAOsmEditsFileTypeOsc)
    {
        if (![[self oscContent] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil])
            return nil;
    }
    else
    {
        OASKFile *file = [[OASKFile alloc] initWithFilePath:path];
        if ([[OASGpxUtilities shared] writeGpxFileFile:file gpxFile:[self gpxFile]])
            return nil;
    }
    return [NSURL fileURLWithPath:path];
}

- (NSString *)fileName
{
    if (![self hasGroup:EOAGroupBug])
        return @"osm_edits_modification";
    return [self hasPoiEdits] ? @"osm_modification" : @"osm_notes_modification";
}

#pragma mark - OSC

- (NSString *)oscContent
{
    NSMutableString *xml = [NSMutableString stringWithString:@"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"];
    [xml appendFormat:@"<osmChange version=\"0.6\" generator=\"%@\">\n", [self escape:[OAAppVersion getFullVersionWithAppName]]];
    // reopen is an action of notes only: POI edits are create, modify or delete
    for (NSNumber *action in @[@(CREATE), @(MODIFY), @(DELETE)])
    {
        NSString *actionName = [OAOsmPoint getStringAction][action];
        NSMutableString *entities = [NSMutableString string];
        for (OAOsmPoint *point in _points)
        {
            if ([self isOscEdit:point] && [point getAction] == action.integerValue)
                [entities appendString:[self entityXml:[(OAOpenStreetMapPoint *) point getEntity] withTags:action.integerValue != DELETE]];
        }
        if (entities.length > 0)
            [xml appendFormat:@"  <%@>\n%@  </%@>\n", actionName, entities, actionName];
    }
    [xml appendString:@"</osmChange>\n"];
    return xml;
}

- (NSString *)entityXml:(OAEntity *)entity withTags:(BOOL)withTags
{
    NSMutableString *attrs = [NSMutableString stringWithFormat:@"id=\"%lld\"", [entity getId]];
    // the edits database keeps no version: it is known only right after an online edit
    if ([entity getVersion] > 0)
        [attrs appendFormat:@" version=\"%ld\"", (long) [entity getVersion]];
    [attrs appendFormat:@" lat=\"%.7f\" lon=\"%.7f\"", [entity getLatitude], [entity getLongitude]];

    NSMutableString *body = [NSMutableString string];
    if (withTags)
    {
        NSDictionary<NSString *, NSString *> *tags = [entity getTags];
        for (NSString *key in [self validTagKeys:entity])
            [body appendFormat:@"      <tag k=\"%@\" v=\"%@\"/>\n", [self escape:key], [self escape:tags[key]]];
    }
    if (body.length == 0)
        return [NSString stringWithFormat:@"    <node %@/>\n", attrs];
    return [NSString stringWithFormat:@"    <node %@>\n%@    </node>\n", attrs, body];
}

// Skips empty values, removed tags and the internal poi_type_tag.
- (NSArray<NSString *> *)validTagKeys:(OAEntity *)entity
{
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (NSString *key in [[entity getTags].allKeys sortedArrayUsingSelector:@selector(compare:)])
    {
        if (![entity isNotValid:key])
            [keys addObject:key];
    }
    return keys;
}

- (NSString *)escape:(NSString *)text
{
    NSString *res = [text stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"];
    res = [res stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"];
    res = [res stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
    res = [res stringByReplacingOccurrencesOfString:@"\"" withString:@"&quot;"];
    return [res stringByReplacingOccurrencesOfString:@"'" withString:@"&apos;"];
}

#pragma mark - GPX

- (OASGpxFile *)gpxFile
{
    OASGpxFile *gpx = [[OASGpxFile alloc] initWithAuthor:[OAAppVersion getFullVersionWithAppName]];
    for (OAOsmPoint *point in _points)
    {
        NSString *name;
        NSString *kind;
        if ([point isKindOfClass:OAOpenStreetMapPoint.class])
        {
            OAEntity *entity = [(OAOpenStreetMapPoint *) point getEntity];
            NSDictionary<NSString *, NSString *> *tags = [entity getTags];
            NSMutableArray<NSString *> *pairs = [NSMutableArray array];
            for (NSString *key in [self validTagKeys:entity])
                [pairs addObject:[NSString stringWithFormat:@"%@ : %@;", key, tags[key]]];
            name = [pairs componentsJoinedByString:@" "];
            kind = [entity isKindOfClass:OAWay.class] ? @"way" : @"node";
        }
        else if ([point isKindOfClass:OAOsmNotePoint.class])
        {
            name = [(OAOsmNotePoint *) point getText];
            kind = @"note";
        }
        else
        {
            continue;
        }
        NSString *desc = [NSString stringWithFormat:@"id: %lld %@ %@", [point getId], kind, [point getActionString]];
        OASWptPt *wpt = [[OASWptPt alloc] initWithLat:[point getLatitude] lon:[point getLongitude]];
        wpt.name = name;
        wpt.desc = desc;
        [gpx addPointPoint:wpt];
    }
    return gpx;
}

@end
