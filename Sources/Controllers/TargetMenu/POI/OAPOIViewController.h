//
//  OAPOIViewController.h
//  OsmAnd
//
//  Created by Alexey Kulish on 29/05/16.
//  Copyright © 2016 OsmAnd. All rights reserved.
//

#import "OATransportStopsBaseController.h"

static NSString * OTHER_MAP_CATEGORY = @"Other";

@class OAPOI, OARenderedObject, OAMapObject;

@interface OAPOIViewController : OATransportStopsBaseController

@property (nonatomic) NSSet<NSString *> *genericRowKeys;

- (id) initWithPOI:(OAPOI *)poi;

- (void)setObject:(id)object;
- (void) setup:(OAPOI *)poi;
- (NSString *) getOsmUrl;
+ (NSString *) getNameStr:(OAPOI *)amenity lang:(NSString *)lang transliterate:(BOOL)transliterate;
+ (NSString *) getNameStr:(OAPOI *)amenity name:(NSString *)name;
+ (NSString *) getNameOrOperator:(NSString *)name subType:(NSString *)subType operatorName:(NSString *)operatorName;
+ (NSString *) getTypeStrFor:(OAPOI *)amenity;

- (BOOL)buildShortWikiDescription:(NSDictionary<NSString *, id> *)filteredInfo allowOnlineWiki:(BOOL)allowOnlineWiki rows:(NSMutableArray<OAAmenityInfoRow *> *)rows;

@end
