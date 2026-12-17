//
//  OAFavoriteItem.m
//  OsmAnd
//
//  Created by Anton Rogachevskiy on 07.11.14.
//  Copyright (c) 2014 OsmAnd. All rights reserved.
//

#import "OAFavoriteItem.h"
#import "OAPointDescription.h"
#import "Localization.h"
#import "OADefaultFavorite.h"
#import "OsmAndApp.h"
#import "OAColors.h"
#import "OAFavoritesHelper.h"
#import "OAGPXDocumentPrimitives.h"
#import "OAPlugin.h"
#import "OAParkingPositionPlugin.h"
#import "OAPOI.h"
#import "OAPluginsHelper.h"
#import "OsmAndSharedWrapper.h"
#import "OsmAnd_Maps-Swift.h"

#include <OsmAndCore.h>
#include <OsmAndCore/IFavoriteLocation.h>
#include <OsmAndCore/IFavoriteLocationsCollection.h>
#include <OsmAndCore/Utilities.h>

#define kDelimiter @"__"

@implementation OASpecialPointType
{
    NSString *_typeName;
    NSString * _resId;
    NSString *_iconName;
    UIColor *_iconColor;
}

static OASpecialPointType* _home = [[OASpecialPointType alloc] initWithTypeName:@"home" resId:@"favorite_home_category" iconName:@"special_house"];
static OASpecialPointType* _work = [[OASpecialPointType alloc] initWithTypeName:@"work" resId:@"work_button" iconName:@"special_building"];
static OASpecialPointType* _parking = [[OASpecialPointType alloc] initWithTypeName:@"parking" resId:@"map_widget_parking" iconName:@"parking"];
static NSArray<OASpecialPointType *> *_values = @[_home, _work, _parking];

- (instancetype)initWithTypeName:(NSString *)typeName resId:(NSString *)resId iconName:(NSString *)iconName
{
    self = [super init];
    if (self) {
        _typeName = typeName;
        _resId = resId;
        _iconName = iconName;
    }
    return self;
}

+ (OASpecialPointType *) HOME
{
    return _home;
}

+ (OASpecialPointType *) WORK
{
    return _work;
}

+ (OASpecialPointType *) PARKING
{
    return _parking;
}

+ (NSArray<OASpecialPointType *> *) VALUES
{
    return _values;
}

- (NSString *) getCategory
{
    return kPersonalCategory;
}

- (NSString *) getName
{
    return _typeName;
}

- (NSString *) getIconName
{
    if (self == _parking)
    {
        OAParkingPositionPlugin *plugin = (OAParkingPositionPlugin *)[OAPluginsHelper getPlugin:OAParkingPositionPlugin.class];
        if (plugin && plugin.getParkingType)
            return @"special_parking_time_limited";
        else
            return @"amenity_parking";
    }
    return _iconName;
}

- (UIColor *) getIconColor
{
    if (self == _parking)
        return ((OAFavoriteColor *)[OADefaultFavorite builtinColors][0]).color;
    else
        return ((OAFavoriteColor *)[OADefaultFavorite builtinColors][2]).color;
}

- (NSString *) getHumanString
{
    return OALocalizedString(_resId);
}

@end



@implementation OAFavoriteItem
{
    NSString *_key;
    NSString *_name;
    NSString *_description;
    NSString *_address;
    NSString *_icon;
    NSString *_backgroundIcon;
    UIColor *_color;
    NSString *_amenityOriginName;
    NSString *_comment;
    OAPOI *_amenity;
    NSString *_category;
    NSString *_categoryDisplayName;
    NSDate *_timestamp;
    NSDate *_pickupTime;
}

- (instancetype)initWithFavorite:(std::shared_ptr<OsmAnd::IFavoriteLocation>)favorite
{
    self = [super init];
    if (self) {
        _favorite = favorite;
        [self initPersonalType];
    }
    return self;
}

- (instancetype)initWithLat:(double)lat lon:(double)lon name:(NSString *)name category:(NSString *)category
{
    self = [super init];
    if (self) {
        _favorite = [self createFavoritePointWithLat:lat lon:lon altitude:0 timestamp:NSDate.date name:name description:nil address:nil category:category iconName:nil backgroundIconName:nil color:nil visible:YES];
        
        if (!name)
            [self setName:name];
        
        [self setTimestamp:[NSDate date]];
        [self initPersonalType];
    }
    return self;
}

- (instancetype)initWithLat:(double)lat lon:(double)lon name:(NSString *)name category:(NSString *)category altitude:(double)altitude timestamp:(long)timestamp
{
    self = [super init];
    if (self) {
        _favorite = [self createFavoritePointWithLat:lat lon:lon altitude:altitude timestamp:[NSDate dateWithTimeIntervalSince1970:timestamp / 1000.0] name:name description:nil address:nil category:category iconName:nil backgroundIconName:nil color:nil visible:YES];

        if (!name)
            [self setName:name];
        
        if (timestamp > 0)
            [self setTimestamp:[NSDate dateWithTimeIntervalSince1970:timestamp / 1000.0]];
        else
            [self setTimestamp:[NSDate date]];
        
        [self setAltitude:altitude];
        
        [self initPersonalType];
    }
    return self;
}

- (std::shared_ptr<OsmAnd::IFavoriteLocation>) createFavoritePointWithLat:(double)lat lon:(double)lon altitude:(double)altitude timestamp:(NSDate *)timestamp name:(NSString *)name description:(NSString *)description address:(NSString *)address category:(NSString *)category iconName:(NSString *)iconName backgroundIconName:(NSString *)backgroundIconName color:(UIColor *)color visible:(BOOL)visible
{
    OsmAnd::LatLon locationPoint(lat, lon);

    QString qElevation = altitude > 0 ? QString::fromNSString([self toStringAltitude:altitude]) : QString();
    QString qTime = timestamp ? QString::fromNSString([self.class toStringDate:timestamp]) : QString();
    QString qPickupTime;
    
    QString qName = name ? QString::fromNSString(name) : QString();
    QString qDescription = description ? QString::fromNSString(description) : QString();
    QString qAddress = address ? QString::fromNSString(address) : QString();
    QString qCategory = category ? QString::fromNSString(category) : QStringLiteral("");
    QString qIconName = iconName ? QString::fromNSString(iconName) : QString();
    QString qBackgroundIconName = backgroundIconName ? QString::fromNSString(backgroundIconName) : QString();
    
    UIColor *iconColor = color ? color : [OADefaultFavorite getDefaultColor];
    CGFloat r,g,b,a;
    [iconColor getRed:&r
                green:&g
                blue:&b
                alpha:&a];

    std::shared_ptr<OsmAnd::IFavoriteLocation> favorite = [OAFavoritesHelper getFavoritesCollection]->createFavoriteLocation(locationPoint,
                                                                     qElevation,
                                                                     qTime,
                                                                     qPickupTime,
                                                                     qName,
                                                                     qDescription,
                                                                     qAddress,
                                                                     qCategory,
                                                                     qIconName,
                                                                     qBackgroundIconName,
                                                                     OsmAnd::FColorARGB(a,r,g,b));
    
    favorite->setIsHidden(!visible);
    return favorite;
}

- (void) initPersonalType
{
    if ([OAFavoriteGroup isPersonal:[self getCategory]])
    {
        for (OASpecialPointType *pointType in [OASpecialPointType VALUES])
        {
            if ([[pointType getName] isEqualToString:[self getName]])
            {
                self.specialPointType = pointType;
                return;
            }
        }
    }
    self.specialPointType = nil;
}

- (double) getLatitude
{
    return self.favorite->getLatLon().latitude;
}

- (double) getLongitude
{
    return self.favorite->getLatLon().longitude;
}

- (void) setLat:(double)lat lon:(double)lon
{
    self.favorite = [self createFavoritePointWithLat:lat
                                                 lon:lon
                                            altitude:[self getAltitude]
                                           timestamp:[self getTimestamp]
                                                name:[self getName]
                                         description:[self getDisplayName]
                                             address:[self getAddress]
                                            category:[self getCategory]
                                            iconName:[self getIcon]
                                  backgroundIconName:[self getBackgroundIcon]
                                               color:[self getColor]
                                             visible:[self isVisible]];
}

- (BOOL) isSpecialPoint
{
    return self.specialPointType;
}

- (OAPointDescription *) getPointDescription
{
    return [[OAPointDescription alloc] initWithType:POINT_TYPE_FAVORITE name:self.favorite->getTitle().toNSString()];
}

- (NSUInteger) hash
{
    return self.favorite->hash();
}

- (BOOL) isEqual:(id)obj
{
    if (self == obj)
        return YES;
    
    if (!obj)
        return NO;
    
    if (![self isKindOfClass:[obj class]])
        return NO;
    
    OAFavoriteItem *other = (OAFavoriteItem *) obj;
    if (!self.favorite)
    {
        if (other.favorite)
            return NO;
    }
    else if (!self.favorite->isEqual(other.favorite.get()))
    {
        return NO;
    }
    return YES;
}

- (NSString *) getOverlayIconName
{
    if ([self isSpecialPoint])
        return [self.specialPointType getIconName];
    return [self getIcon];
}

- (NSString *) getDisplayName
{
    if ([self isSpecialPoint])
        return [self.specialPointType getHumanString];
    return [self getName];
}

- (BOOL) isAddressSpecified
{
    NSString *address = [self getAddress];
    return address && address.length > 0;
}

#pragma mark - Getters and setters

- (NSString *) getKey
{
    if (_key)
        return _key;
    
    _key = [NSString stringWithFormat:@"%@%@%@", [self getName], kDelimiter, [self getCategory]];
    return _key;
}

- (NSString *) getName
{
    if (_name)
        return _name;
    
    QString title = self.favorite->getTitle();
    _name = title.isNull() ? @"" : title.toNSString();
    return _name;
}

- (void) setName:(NSString *)name
{
    self.favorite->setTitle(QString::fromNSString(name));
    [self initPersonalType];
    _name = nil;
    _key = nil;
}

- (NSString *) getDescription
{
    if (_description)
        return _description;
    
    if (!self.favorite->getDescription().isNull())
        _description = self.favorite->getDescription().toNSString();
    else
        _description = @"";
    return _description;
}

- (void) setDescription:(NSString *)description
{
    self.favorite->setDescription(QString::fromNSString(description));
    _description = nil;
}

- (NSString *) getAddress
{
    if (_address)
        return _address;
    
    if (!self.favorite->getAddress().isNull())
        _address = self.favorite->getAddress().toNSString();
    else
        _address = @"";
    return _address;
}

- (void) setAddress:(NSString *)address
{
    self.favorite->setAddress(QString::fromNSString(address));
    _address = nil;
}

- (NSString *) getInternalIcon
{
    if (!self.favorite->getIcon().isNull())
        return self.favorite->getIcon().toNSString();
    return nil;
}

- (NSString *) getIcon
{
    if (_icon)
        return _icon;
    
    if (!self.favorite->getIcon().isNull())
        _icon = self.favorite->getIcon().toNSString();
    else
        _icon = DEFAULT_ICON_NAME_KEY;
    return _icon;
}

- (void) setIcon:(NSString *)icon
{
    NSString *mxPrefix = @"mx_";
    if ([icon hasPrefix:mxPrefix])
    {
        icon = [icon substringFromIndex:mxPrefix.length];
        if (icon.length == 0)
            icon = DEFAULT_ICON_NAME_KEY;
    }
    self.favorite->setIcon(QString::fromNSString(icon));
    _icon = nil;
}

- (NSString *) getInternalBackgroundIcon
{
    if (!self.favorite->getBackground().isNull())
        return self.favorite->getBackground().toNSString();
    return nil;
}

- (NSString *) getBackgroundIcon
{
    if (_backgroundIcon)
        return _backgroundIcon;
    if (!self.favorite->getBackground().isNull())
    {
        NSString *iconName = self.favorite->getBackground().toNSString();
        if ([[OAFavoritesHelper getFlatBackgroundIconNamesList] containsObject:iconName])
        {
            _backgroundIcon = iconName;
            return _backgroundIcon;
        }
    }
    _backgroundIcon = DEFAULT_ICON_SHAPE_KEY;
    return _backgroundIcon;
}

- (void) setBackgroundIcon:(NSString *)backgroundIcon
{
    self.favorite->setBackground(QString::fromNSString(backgroundIcon));
    _backgroundIcon = nil;
}

- (UIColor *) getInternalColor
{
    const auto color = self.favorite->getColor();
    if (color.argb != 0)
    {
        _color = [UIColor colorWithRed:color.r/255.0 green:color.g/255.0 blue:color.b/255.0 alpha:color.a/255.0];
    }
    else
    {
        _color = nil;
    }

    return _color;
}

- (UIColor *) getColor
{
    if (_color)
        return _color;
    
    const auto color = self.favorite->getColor();
    if (color.argb != 0)
    {
        _color = [UIColor colorWithRed:color.r/255.0
                               green:color.g/255.0
                                blue:color.b/255.0
                               alpha:color.a/255.0];
        
    }
    else
    {
        _color = [OADefaultFavorite getDefaultColor];
    }
    return _color;
}

- (void) setColor:(UIColor *)color
{
    CGFloat r,g,b,a;
    [color getRed:&r
            green:&g
             blue:&b
            alpha:&a];
    
    self.favorite->setColor(OsmAnd::FColorARGB(a,r,g,b));
    _color = nil;
}

- (NSString *) getAmenityOriginName
{
    if (_amenityOriginName)
        return _amenityOriginName;
    
    if (!self.favorite->getAmenityOriginName().isNull())
    {
        _amenityOriginName = self.favorite->getAmenityOriginName().toNSString();
        return _amenityOriginName;
    }
    return nil;
}

- (void) setAmenityOriginName:(NSString *)amenityOriginName
{
    self.favorite->setAmenityOriginName(QString::fromNSString(amenityOriginName));
    _amenityOriginName = nil;
}

- (NSString *) getComment
{
    if (_comment)
        return _comment;
    
    if (!self.favorite->getAmenityOriginName().isNull())
    {
        _comment = self.favorite->getComment().toNSString();
        return _comment;
    }
    return nil;
}

- (void) setComment:(NSString *)comment
{
    self.favorite->setComment(QString::fromNSString(comment));
    _comment = nil;
}

- (OAPOI *) getAmenity
{
    if (_amenity)
        return _amenity;
    
    const QHash<QString, QString> extensionsToRead = self.favorite->getExtensions();
    if (!extensionsToRead.empty())
    {
        NSMutableDictionary<NSString *, NSString *> *extensions = [NSMutableDictionary dictionary];
        for (const auto& extension : OsmAnd::rangeOf(extensionsToRead))
            extensions[extension.key().toNSString()] = extension.value().toNSString();

        _amenity = [OAPOI fromTagValue:extensions privatePrefix:AMENITY_PREFIX osmPrefix:OSM_PREFIX_KEY];
        return _amenity;
    }
    return nil;
}

- (void) setAmenity:(OAPOI *)amenity
{
    if (amenity)
    {
        NSDictionary<NSString *, NSString *> *extensions = [amenity toTagValue:AMENITY_PREFIX osmPrefix:OSM_PREFIX_KEY];
        [extensions enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NSString * _Nonnull value, BOOL * _Nonnull stop) {
            self.favorite->setExtension(QString::fromNSString(key), QString::fromNSString(value));
        }];
    }
    _amenity = nil;
}

- (void) setExtensions:(NSDictionary<NSString *, NSString *> *)extensions
{
    [extensions enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NSString * _Nonnull value, BOOL * _Nonnull stop) {
        self.favorite->setExtension(QString::fromNSString(key), QString::fromNSString(value));
    }];
    _amenity = nil;
}

- (BOOL) isVisible
{
    return !self.favorite->isHidden();
}

- (void) setVisible:(BOOL)isVisible
{
    self.favorite->setIsHidden(!isVisible);
}

- (NSString *) getCategory
{
    if (_category)
        return _category;
    
    if (!self.favorite->getGroup().isEmpty())
        _category = self.favorite->getGroup().toNSString();
    else
        _category = @"";
    return _category;
}

- (NSString *) getCategoryDisplayName
{
    if (_categoryDisplayName)
        return _categoryDisplayName;
    
    _categoryDisplayName = [OAFavoriteGroup getDisplayName:[self getCategory]];
    return _categoryDisplayName;
}


- (void) setCategory:(NSString *)category
{
    self.favorite->setGroup(QString::fromNSString(category));
    [self initPersonalType];
    _category = nil;
    _categoryDisplayName = nil;
    _key = nil;
}

- (void) initAltitude
{
    //TODO: implement
    [self setAltitude:0];
}

- (double) getAltitude
{
    if (!self.favorite->getElevation().isNull())
    {
        NSString *storedString = self.favorite->getElevation().toNSString();
        return [storedString doubleValue];
    }
    else
    {
        return 0;
    }
}

- (void) setAltitude:(double)altitude
{
    NSString *savingString = [self toStringAltitude:altitude];
    self.favorite->setElevation(QString::fromNSString(savingString));
}

- (NSString *) toStringAltitude:(double)altitude
{
    return [NSString stringWithFormat:@"%.1lf", altitude];
}

- (NSDate *) getTimestamp
{
    if (_timestamp)
        return _timestamp;
    
    if (!self.favorite->getTime().isNull())
    {
        NSString *timeString = self.favorite->getTime().toNSString();
        _timestamp = [[OAFavoriteItem ISO8601DateFormatter] dateFromString:timeString];
        return _timestamp;
    }
    else
    {
        return nil;
    }
}

- (void) setTimestamp:(NSDate *)timestamp
{
    NSString *savingString = [self.class toStringDate:timestamp];
    if (savingString)
        self.favorite->setTime(QString::fromNSString(savingString));
    else
        self.favorite->setTime(QString());

    _timestamp = nil;
}

- (NSDate *) getPickupTime
{
    if (_pickupTime)
        return _pickupTime;
    
    if (!self.favorite->getPickupTime().isNull())
    {
        NSString *timeString = self.favorite->getPickupTime().toNSString();
        _pickupTime = [[OAFavoriteItem ISO8601DateFormatter] dateFromString:timeString];
        return _pickupTime;
    }
    else
    {
        return nil;
    }
}

- (void) setPickupTime:(NSDate *)timestamp
{
    NSString *savingString = [self.class toStringDate:timestamp];
    if (savingString)
        self.favorite->setPickupTime(QString::fromNSString(savingString));
    else
        self.favorite->setPickupTime(QString());

    _pickupTime = nil;
}

- (bool) getCalendarEvent
{
    return self.favorite->getCalendarEvent();
}
- (void) setCalendarEvent:(BOOL)calendarEvent
{
    self.favorite->setCalendarEvent(calendarEvent);
}

- (OASWptPt *) toWpt
{
    OASWptPt *pt = [[OASWptPt alloc] initWithLat:self.getLatitude lon:self.getLongitude];
    if (self.getAltitude > 0)
        pt.ele = self.getAltitude;

    pt.time = (long)(self.getTimestamp ? self.getTimestamp.timeIntervalSince1970 * 1000.0 : 0.0);

    OASMutableDictionary *exts = pt.getExtensionsToWrite;
    if (!self.isVisible)
        exts[EXTENSION_HIDDEN] = @"true";

    if (self.isAddressSpecified)
        exts[ADDRESS_EXTENSION_KEY] = self.getAddress;

    if (self.getPickupTime)
        exts[PICKUP_DATE_EXTENSION] = self.favorite->getPickupTime().toNSString();

    if (self.getIcon)
        exts[ICON_NAME_EXTENSION_KEY] = self.getIcon;

    if (self.getBackgroundIcon)
        exts[BACKGROUND_TYPE_EXTENSION_KEY] = self.getBackgroundIcon;

    if (self.getColor)
        exts[COLOR_NAME_EXTENSION_KEY] = [self.getColor toHexARGBString].lowercaseString;

    if (self.getCalendarEvent)
        exts[CALENDAR_EXTENSION] = @"true";

    const QHash<QString, QString> storedExtensions = self.favorite->getExtensions();
    for (const auto& extension : OsmAnd::rangeOf(storedExtensions))
    {
        NSString *key = extension.key().toNSString();
        if ([key hasPrefix:AMENITY_PREFIX] || [key hasPrefix:OSM_PREFIX_KEY] || [key hasPrefix:COLLAPSABLE_PREFIX])
            exts[key] = extension.value().toNSString();
    }

    NSString *osmUrlKey = OASGpxUtilities.shared.OSM_URL_EXTENSION;
    NSString *osmUrl = self.favorite->getExtensions().value(QString::fromNSString(osmUrlKey)).toNSString();
    if (osmUrl.length > 0)
        exts[osmUrlKey] = osmUrl;

    pt.name = self.getName;
    NSString *description = self.getDescription;
    pt.desc = description.length > 0 ? description : nil;
    if (self.getCategory.length > 0)
        pt.category = self.getCategory;

    if (self.getAmenityOriginName.length > 0)
        [pt setAmenityOriginNameOriginName:self.getAmenityOriginName];

    return pt;
}

+ (OAFavoriteItem *)fromWpt:(OASWptPt *)pt category:(NSString *)category
{
    NSString *name = pt.name;
    NSString *categoryName = category != nil ? category : (pt.category != nil ? pt.category : @"");
    if (!name)
        name = @"";
    OAFavoriteItem *fp = [[OAFavoriteItem alloc] initWithLat:pt.position.latitude
                                                         lon:pt.position.longitude
                                                        name:name
                                                    category:categoryName
                                                    altitude:pt.ele
                                                   timestamp:pt.time];
    [fp setDescription:pt.desc];
    [fp setComment:pt.comment];
    [fp setAmenityOriginName:pt.getAmenityOriginName];
    NSDictionary<NSString *, NSString *> *extensions = [pt getExtensionsToRead];
    if (extensions.count > 0)
        [fp setExtensions:extensions];
    
    // TODO: sync with Android

//    NSString *visitedDateExt = [pt getExtensionsToRead][VISITED_TIME_EXTENSION];
//    if (visitedDateExt)
//    {
//        NSDateFormatter *dateFormatter = [[NSDateFormatter alloc] init];
//        [dateFormatter setDateFormat:@"yyyy-MM-dd'T'HH:mm:ss'Z'"];
//        [dateFormatter setTimeZone:[NSTimeZone timeZoneWithAbbreviation:@"UTC"]];
//        [fp setVisitedTime:[dateFormatter dateFromString:visitedDateExt]];
//    }

    NSString *creationDateExt = extensions[CREATION_TIME_EXTENSION];
    if (creationDateExt)
    {
        [fp setPickupTime:[[OAFavoriteItem ISO8601DateFormatter] dateFromString:creationDateExt]];
    }

    NSString *calendarExt = extensions[CALENDAR_EXTENSION];
    if (calendarExt)
        [fp setCalendarEvent:[calendarExt isEqualToString:@"true"]];

    [fp setColor:UIColorFromARGB([pt getColor])];
    NSString *hiddenExt = extensions[EXTENSION_HIDDEN];
    [fp setVisible:hiddenExt ? ![hiddenExt isEqualToString:@"true"] : YES];

    [fp setAddress:[pt getAddress]];
    [fp setIcon:[pt getIconName]];
    [fp setBackgroundIcon:[pt getBackgroundType]];

    return fp;
}

+ (NSISO8601DateFormatter *)ISO8601DateFormatter {
    static NSISO8601DateFormatter *isoFormatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        isoFormatter = [NSISO8601DateFormatter new];
        isoFormatter.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    });
    return isoFormatter;
}

+ (NSString *)toStringDate:(NSDate *)date
{
    if (!date || [date timeIntervalSince1970] <= 0)
        return nil;
    return [[self ISO8601DateFormatter] stringFromDate:date];
}

- (UIImage *) getCompositeIcon
{
    return [OAFavoritesHelper getCompositeIcon:[self getIcon] backgroundIcon:[self getBackgroundIcon] color:[self getColor]];
}

@end
