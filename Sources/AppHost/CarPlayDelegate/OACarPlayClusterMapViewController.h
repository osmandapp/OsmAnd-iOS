//
//  OACarPlayClusterMapViewController.h
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * A map of its own for the CarPlay instrument cluster, drawn next to the map of the main CarPlay screen:
 * it follows my location heading up, zooms by speed and shows the route ahead.
 */
@interface OACarPlayClusterMapViewController : UIViewController

- (instancetype)initWithScreenScale:(CGFloat)screenScale;

- (void)zoomIn;
- (void)zoomOut;
- (void)detach;

@end

NS_ASSUME_NONNULL_END