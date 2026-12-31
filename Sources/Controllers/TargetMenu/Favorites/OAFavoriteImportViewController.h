//
//  OAFavoriteImportViewController.h
//  OsmAnd
//
//  Created by Alexey on 2/6/15.
//  Copyright (c) 2015 OsmAnd. All rights reserved.
//

#import "OABaseNavbarViewController.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const OAFavoriteImportViewControllerDidDismissNotification;

@class OASGpxFile;

@interface OAFavoriteImportViewController : OABaseNavbarViewController

@property (nonatomic, readonly) BOOL handled;

- (instancetype)initFor:(NSURL *)url;
- (instancetype)initWithURL:(NSURL *)url gpxFile:(nullable OASGpxFile *)gpxFile;

@end

NS_ASSUME_NONNULL_END

