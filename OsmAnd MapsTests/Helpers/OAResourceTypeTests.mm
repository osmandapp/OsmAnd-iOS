#import <XCTest/XCTest.h>
#import <UIKit/UIKit.h>
#import "OAResourcesUISwiftHelper.h"
#include <OsmAndCore/ResourcesManager.h>

@interface OAResourceTypeTests : XCTestCase
@end

@implementation OAResourceTypeTests

- (void)testSwiftResourceTypesMatchCoreValues
{
    using CoreType = OsmAnd::ResourcesManager::ResourceType;
    using SwiftType = EOAOAResourceSwiftItemType;

    XCTAssertEqual(static_cast<SwiftType>(CoreType::Unknown), EOAOAResourceSwiftItemTypeUnknown);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::DeletedMap), EOAOAResourceSwiftItemTypeDeprecatedMap);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::MapRegion), EOAOAResourceSwiftItemTypeMapRegion);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::RoadMapRegion), EOAOAResourceSwiftItemTypeRoadMapRegion);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::SrtmMapRegion), EOAOAResourceSwiftItemTypeSrtmMapRegion);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::DepthContourRegion), EOAOAResourceSwiftItemTypeDepthContourRegion);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::DepthMapRegion), EOAOAResourceSwiftItemTypeDepthMapRegion);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::WikiMapRegion), EOAOAResourceSwiftItemTypeWikiMapRegion);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::HillshadeRegion), EOAOAResourceSwiftItemTypeHillshadeRegion);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::SlopeRegion), EOAOAResourceSwiftItemTypeSlopeRegion);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::HeightmapRegionLegacy), EOAOAResourceSwiftItemTypeHeightmapRegionLegacy);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::GeoTiffRegion), EOAOAResourceSwiftItemTypeGeoTiffRegion);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::LiveUpdateRegion), EOAOAResourceSwiftItemTypeLiveUpdateRegion);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::VoicePack), EOAOAResourceSwiftItemTypeVoicePack);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::MapStyle), EOAOAResourceSwiftItemTypeMapStyle);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::MapStylesPresets), EOAOAResourceSwiftItemTypeMapStylesPresets);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::OnlineTileSources), EOAOAResourceSwiftItemTypeOnlineTileSources);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::GpxFile), EOAOAResourceSwiftItemTypeGpxFile);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::SqliteFile), EOAOAResourceSwiftItemTypeSqliteFile);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::WeatherForecast), EOAOAResourceSwiftItemTypeWeatherForecast);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::Travel), EOAOAResourceSwiftItemTypeTravel);
    XCTAssertEqual(static_cast<SwiftType>(CoreType::StarMap), EOAOAResourceSwiftItemTypeStarMap);
}

@end
