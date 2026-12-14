//
//  OAOsmEditsExport.h
//  OsmAnd
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//
//  OsmAnd/src/net/osmand/plus/plugins/osmedit/asynctasks/ShareOsmPointsAsyncTask.java

#import <Foundation/Foundation.h>

@class OAOsmPoint;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EOAOsmEditsFileType)
{
    EOAOsmEditsFileTypeOsc = 0,
    EOAOsmEditsFileTypeGpx
};

// Writes local OSM edits into a file to share: OSC (osmChange) with the node edits,
// or GPX with a waypoint per POI edit and note.
@interface OAOsmEditsExport : NSObject

- (instancetype)initWithPoints:(NSArray<OAOsmPoint *> *)points;

// OSC has no notes and no ways, so it is offered only when there are node edits.
- (BOOL)hasOscEdits;

// Writes the file into the temporary folder and returns its URL, or nil if writing failed.
- (nullable NSURL *)writeFile:(EOAOsmEditsFileType)type;

@end

NS_ASSUME_NONNULL_END
