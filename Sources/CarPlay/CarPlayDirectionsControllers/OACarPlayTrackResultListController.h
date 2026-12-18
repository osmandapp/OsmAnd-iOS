//
//  OACarPlayTrackResultListController.h
//  OsmAnd
//
//  Created by Skalii on 01.03.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

#import "OABaseCarPlayListController.h"

NS_ASSUME_NONNULL_BEGIN

@class OASTrackItem;

@interface OACarPlayTrackResultListController : OABaseCarPlayListController

- (instancetype)initWithInterfaceController:(CPInterfaceController *)interfaceController
                                 folderName:(NSString *)folderName
                                 trackItems:(NSArray<OASTrackItem *> *)trackItems
                          nearestToLocation:(nullable CLLocation *)location;

@end

NS_ASSUME_NONNULL_END
