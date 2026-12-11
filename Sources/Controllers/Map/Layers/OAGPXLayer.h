//
//  OAGPXLayer.h
//  OsmAnd
//
//  Created by Alexey Kulish on 11/06/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OABaseVectorLinesLayer.h"
#import "OAContextMenuProvider.h"

#include <OsmAndCore/Map/VectorLinesCollection.h>
#include <OsmAndCore/Map/MapMarkersCollection.h>

#define kCurrentTrack @"current_track"

@class OASGpxFile;

@interface OAGPXLayer : OABaseVectorLinesLayer<OAContextMenuProvider, OAMoveObjectProvider>

@property (nonatomic) std::shared_ptr<OsmAnd::VectorLinesCollection> linesCollection;

- (void)refreshGpxTracks:(NSDictionary<NSString *, OASGpxFile *> *)gpxFiles reset:(BOOL)reset;
- (BOOL)isDisplayingGpxFiles:(NSDictionary<NSString *, OASGpxFile *> *)gpxFiles;
- (void)refreshGpxWaypoints;
- (CGFloat)getLineWidth:(NSString *)gpxWidth;
- (void)updateCachedGpxItem:(NSString *)filePath;

// Draws the track with another coloring type (e.g. a road attribute "routeInfo_surface") while a screen needs it,
// without changing the saved track appearance. Pass nil to go back to the saved coloring.
// Call -[OAMapViewController refreshGpxTracks] afterwards.
- (void)setTemporaryColoringType:(NSString *)coloringType forTrack:(NSString *)filePath;
// With a route info coloring, keeps only the parts of this value in color and greys out the rest.
- (void)setTemporaryHighlightedValue:(NSString *)propertyName forTrack:(NSString *)filePath;

@end
