//
//  OACoreResourcesAmenityIconProvider.m
//  OsmAnd
//
//  Created by Alexey Kulish on 28/07/15.
//  Copyright (c) 2015 OsmAnd. All rights reserved.
//

#import "OACompoundIconUtils.h"

#include "OACoreResourcesAmenityIconProvider.h"

#include <OsmAndCore/ICoreResourcesProvider.h>
#include <OsmAndCore/Data/Amenity.h>
#include <OsmAndCore/Data/ObfPoiSectionInfo.h>
#include <OsmAndCore/SkiaUtilities.h>
#include <SkCGUtils.h>
#include <SkImage.h>

#import <Foundation/Foundation.h>
#import "OALog.h"
#import "OAPOIHelper.h"
#import "OAPOIType.h"
#import "OAPOI.h"
#import "OAUtilities.h"
#import "OANativeUtilities.h"
#import "OAColors.h"

const static float kTextSize = 13.0f;

OACoreResourcesAmenityIconProvider::OACoreResourcesAmenityIconProvider(
    const std::shared_ptr<const OsmAnd::ICoreResourcesProvider>& coreResourcesProvider_ /*= getCoreResourcesProvider()*/,
    const float displayDensityFactor_ /*= 1.0f*/,
    const float symbolsScaleFactor_ /*= 1.0f*/,
    const float textScaleFactor_ /*= 1.0f*/,
    const bool nightMode_ /*= false*/,
    const bool showCaptions_ /*= false*/,
    const QString lang_ /*= QString::null*/,
    const bool transliterate_ /*= false*/)
: coreResourcesProvider(coreResourcesProvider_)
, displayDensityFactor(displayDensityFactor_)
, symbolsScaleFactor(symbolsScaleFactor_)
, textScaleFactor(textScaleFactor_)
, nightMode(nightMode_)
, showCaptions(showCaptions_)
, lang(lang_)
, transliterate(transliterate_)
{
    textStyle
        .setWrapWidth(20)
        .setBold(false)
        .setItalic(false)
        .setColor(OsmAnd::ColorARGB(nightMode ? color_widgettext_night_argb : color_widgettext_day_argb))
        .setSize(textScaleFactor * kTextSize * displayDensityFactor)
        .setHaloColor(OsmAnd::ColorARGB(nightMode ? color_widgettext_shadow_night_argb : color_widgettext_shadow_day_argb))
        .setHaloRadius(5);
}

OACoreResourcesAmenityIconProvider::~OACoreResourcesAmenityIconProvider()
{
}

sk_sp<SkImage> OACoreResourcesAmenityIconProvider::getIcon(
    const std::shared_ptr<const OsmAnd::Amenity>& amenity,
    const OsmAnd::ZoomLevel zoomLevel,
    const bool largeIcon /*= false*/)
{
    @autoreleasepool
    {
        bool isSmallIcon = zoomLevel <= OsmAnd::ZoomLevel13;

        QList<OsmAnd::Amenity::DecodedCategory> decodedCategories = amenity->getDecodedCategories();
        if (decodedCategories.isEmpty() && !amenity->type.isEmpty() && !amenity->subType.isEmpty())
        {
            const auto subtypes = amenity->subType.split(';', Qt::SkipEmptyParts);
            for (const auto& subtype : OsmAnd::constOf(subtypes))
            {
                OsmAnd::Amenity::DecodedCategory decodedCategory;
                decodedCategory.category = amenity->type;
                decodedCategory.subcategory = subtype;
                decodedCategories.push_back(decodedCategory);
            }
        }

        for (const auto& decodedCategory : OsmAnd::constOf(decodedCategories))
        {
            NSString *category = decodedCategory.category.toNSString();
            NSString *subcategory = decodedCategory.subcategory.toNSString();
            
            OAPOIType *type = [[OAPOIHelper sharedInstance] getPoiTypeByCategory:category name:subcategory];
            
            if (!type)
                continue;
            
            const QString osmandPoiKey = amenity->getDecodedValue("osmand_poi_key");
            if (!osmandPoiKey.isEmpty())
            {
                NSString *key = osmandPoiKey.toNSString();
                if (key.length > 0)
                    type = [[OAPOIHelper sharedInstance] getPoiTypeByKey:key];
            }
    
            if (!type)
                continue;

            NSString *iconName = [[OAPOIHelper sharedInstance] getIconTagIconName:type hasValue:^BOOL(NSString *key) {
                return !amenity->getDecodedValue(QString::fromNSString(key)).isEmpty();
            }];
            if (!iconName || ![OAUtilities hasMapImage:iconName])
                iconName = type.iconName;
            const auto iconId = isSmallIcon ? QStringLiteral("small_ic") : QString::fromNSString(iconName) + QString("_%1").arg(textScaleFactor, 0, 'f', 2);
            return getCachedIcon(iconId, [this, iconName, isSmallIcon]() {
                return [OACompoundIconUtils createCompositeIconWithcolor:UIColorFromARGB(color_poi_orange) shapeName:@"circle" iconName:iconName isFullSize:!isSmallIcon icon:nil scale:textScaleFactor];
            });
        }

        const QString gpxIconName = amenity->getDecodedValue(QString::fromNSString(GPX_ICON));
        if (gpxIconName.isEmpty())
            return nullptr;

        const auto iconId = isSmallIcon ? QStringLiteral("small_ic") : gpxIconName + QString("_%1").arg(textScaleFactor, 0, 'f', 2);
        NSString *iconName = gpxIconName.toNSString();
        return getCachedIcon(iconId, [this, iconName, isSmallIcon]() {
            return [OACompoundIconUtils createCompositeIconWithcolor:UIColorFromARGB(color_poi_orange) shapeName:@"circle" iconName:iconName isFullSize:!isSmallIcon icon:[UIImage imageNamed:iconName] scale:textScaleFactor];
        });
    }
}

sk_sp<SkImage> OACoreResourcesAmenityIconProvider::getCachedIcon(const QString& iconId, const std::function<sk_sp<SkImage>()>& createIcon)
{
    {
        QReadLocker scopedLocker(&_iconsCacheLock);
        const auto bitmapIt = _iconsCache.constFind(iconId);
        if (bitmapIt != _iconsCache.constEnd())
            return bitmapIt.value();
    }
    const auto bitmap = createIcon();
    QWriteLocker scopedLocker(&_iconsCacheLock);
    _iconsCache[iconId] = bitmap;
    return bitmap;
}

OsmAnd::TextRasterizer::Style OACoreResourcesAmenityIconProvider::getCaptionStyle(
    const std::shared_ptr<const OsmAnd::Amenity>& amenity,
    const OsmAnd::ZoomLevel zoomLevel) const
{
    return textStyle;
}

QString OACoreResourcesAmenityIconProvider::getCaption(
    const std::shared_ptr<const OsmAnd::Amenity>& amenity,
    const OsmAnd::ZoomLevel zoomLevel) const
{
    return showCaptions && zoomLevel > OsmAnd::ZoomLevel10 ? amenity->getName(lang, transliterate) : QString();
}
