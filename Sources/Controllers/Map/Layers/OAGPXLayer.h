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
- (void)setSelectedTrackPath:(NSString *)path;
- (void)applySelectedTrackToPreparedFrame;

@end
