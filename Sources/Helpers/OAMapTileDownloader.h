//
//  OAMapTileDownloader.h
//  OsmAnd
//
//  Created by Paul on 26.06.2020.
//  Copyright © 2020 OsmAnd. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class OAResourceItem;

typedef NS_ENUM (NSInteger, EOATileRequestType)
{
    EOATileRequestTypeUndefined = 0,
    EOATileRequestTypeFile,
    EOATileRequestTypeSqlite
};

@protocol OATileDownloadDelegate <NSObject>

- (void)onTileDownloaded:(BOOL)updateUI;
- (void)onTileFailed;

@end

@interface OAMapTileDownloader : NSObject

@property (nonatomic, weak) id<OATileDownloadDelegate> delegate;

- (instancetype) initWithItem:(OAResourceItem *)item minZoom:(int)minZoom maxZoom:(int)maxZoom;
// Downloads only the tiles of the given 31-bit area (left, top, right, bottom), e.g. the selection frame
- (instancetype) initWithItem:(OAResourceItem *)item minZoom:(int)minZoom maxZoom:(int)maxZoom left31:(int)left31 top31:(int)top31 right31:(int)right31 bottom31:(int)bottom31;

- (OAMapTileDownloader *)downloaderForRetry;
- (void)startDownload;
- (void)cancellAllRequests;

@end

NS_ASSUME_NONNULL_END
