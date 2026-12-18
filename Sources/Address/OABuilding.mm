//
//  OABuilding.m
//  OsmAnd
//
//  Created by Alexey Kulish on 30/01/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OABuilding.h"
#import "OAStreet.h"
#import "OACity.h"
#import "GeneratedAssetSymbols.h"
#import "OsmAndSharedWrapper.h"

@interface OABuilding ()

@property (nonatomic) EOAAddressType addressType;

@end

@implementation OABuilding
{
    OAStreet *_street;
    OACity *_city;
}

@dynamic addressType;

- (instancetype)init
{
    self = [super init];
    if (self)
    {
        self.addressType = ADDRESS_TYPE_BUILDING;
    }
    return self;
}

- (instancetype)initWithBuilding:(const std::shared_ptr<const OsmAnd::Building>&)building
{
    self = [super initWithAddress:building];
    if (self)
    {
        self.building = building;
    }
    return self;
}

- (instancetype)initWithSharedBuilding:(OASBuilding *)building
{
    self = [super initWithSharedAddress:building type:ADDRESS_TYPE_BUILDING];
    if (self)
    {
        _sharedBuilding = building;
    }
    return self;
}

- (OAStreet *) street
{
    if (_sharedBuilding)
        return nil;
    if (!_street && self.building->street)
    {
        _street = [[OAStreet alloc] initWithStreet:self.building->street];
    }
    return _street;
}

- (OACity *) city
{
    if (_sharedBuilding)
        return nil;
    if (!_city && self.building->streetGroup)
    {
        _city = [[OACity alloc] initWithCity:self.building->streetGroup];
    }
    return _city;
}

- (NSString *) postcode
{
    if (_sharedBuilding)
        return [_sharedBuilding getPostcode] ?: @"";
    return self.building->postcode.toNSString();
}

- (BOOL)isInterpolation
{
    if (_sharedBuilding)
        return [_sharedBuilding isInterpolation];
    return self.building && (self.building->interpolation != OsmAnd::Building::Interpolation::Disabled || self.building->interpolationInterval > 0);
}

- (NSString *) iconName
{
    return ACImageNameIcActionBuilding;
}

@end
