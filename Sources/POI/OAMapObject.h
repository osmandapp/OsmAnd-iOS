//
//  OAMapObject.h
//  OsmAnd
//
//  Created by Max Kojin on 09/12/24.
//  Copyright © 2024 OsmAnd. All rights reserved.
//

#import <Foundation/Foundation.h>

static const NSInteger AMENITY_ID_RIGHT_SHIFT = 1;
static const NSInteger NON_AMENITY_ID_RIGHT_SHIFT = 7;

NS_ASSUME_NONNULL_BEGIN

@interface OAMapObject : NSObject

@property (nonatomic) uint64_t obfId;

@property (nonatomic, nullable) NSString *name;
@property (nonatomic) NSString *enName;
@property (nonatomic, nullable) NSString *nameLocalized;
@property (nonatomic) NSMutableDictionary<NSString *, NSString *> *localizedNames;

@property (nonatomic, assign) double latitude;
@property (nonatomic, assign) double longitude;
@property (nonatomic) NSMutableArray<NSNumber *> *x;
@property (nonatomic) NSMutableArray<NSNumber *> *y;

- (CLLocation *) getLocation;

- (BOOL)hasLocation;
- (void)addLocation:(int)x y:(int)y;
- (void)setName:(NSString * _Nullable)lang name:(NSString * _Nonnull)name;

- (void)copyNames:(NSString *)otherName otherEnName:(NSString *)otherEnName otherNames:(NSDictionary<NSString *, NSString *> *)otherNames overwrite:(BOOL)overwrite;
- (void)copyNames:(NSString *)otherName otherEnName:(NSString *)otherEnName otherNames:(NSDictionary<NSString *, NSString *> *)otherNames;
- (void)copyNames:(OAMapObject *)s copyName:(BOOL)copyName copyEnName:(BOOL)copyEnName overwrite:(BOOL)overwrite;
- (void)copyNames:(OAMapObject *)s;
- (int64_t) getSignedId;

- (BOOL) isValidObfId;
+ (uint64_t) getInvalidObfId;

+ (BOOL)isNameLangTag:(NSString *)tag;

+ (void)parseNamesJSON:(NSString *)json
                object:(OAMapObject *)object;
- (nullable NSString *)getName:(nullable NSString *)lang transliterate:(BOOL)transliterate;
- (NSString *)getEnName:(BOOL)transliterate;
// OBF section or map file the object was read from, for the transliteration rules of its country
- (nullable NSString *)getTransliterationRegion;

@end

NS_ASSUME_NONNULL_END
