// Copyright © 2026 OsmAnd. All rights reserved.

import XCTest
@testable import OsmAnd_Maps

private final class StubDownloadTask: NSObject, OADownloadTask {
    var originalRequest: URLRequest? { nil }
    var currentRequest: URLRequest? { nil }
    var response: URLResponse? { nil }
    var targetPath: String? { nil }
    var key: String?
    var name: String?
    var title: String?
    var hidden: Bool { false }
    var downloadTime: TimeInterval { 0 }
    var fileSize: CGFloat { 0 }
    var resourceItem: Any?
    var creationTime: Date?
    var state: OADownloadTaskState { .running }
    var progressCompletedObservable: OAObservable? { nil }
    var progressCompleted: Float { 0 }
    var completedObservable: OAObservable? { nil }
    var error: Error? { nil }
    var installResourceRetry: Int32 = 0
    var silentInstall: Bool = false

    func resume() {}
    func pause() {}
    func stop() {}
    func cancel() {}
}

private final class StubResourceSwiftItem: OAResourceSwiftItem {
    var stubTitle: String?
    var stubResourceId: String?
    var stubType = "Map"
    var stubResourceType: EOAOAResourceSwiftItemType = .unknown
    var stubRegion: OAWorldRegion?
    var stubTask: OADownloadTask?
    var stubSizePkg: Int64 = 1024
    var stubFormattedSizePkg = "1 KB"

    override init() {
        super.init(item: NSObject())
    }

    override func title() -> String! { stubTitle }
    override func resourceId() -> String! { stubResourceId }
    override func type() -> String! { stubType }
    override func resourceType() -> EOAOAResourceSwiftItemType { stubResourceType }
    override func worldRegion() -> OAWorldRegion! { stubRegion }
    override func downloadTask() -> OADownloadTask! { stubTask }
    override func sizePkg() -> Int64 { stubSizePkg }
    override func formatedSizePkg() -> String! { stubFormattedSizePkg }
    override func iconName() -> String! { "ic_custom_map" }
    override func isInstalled() -> Bool { false }
    override func getDate() -> String! { nil }
    override func refreshDownloadTask() {}
}

@MainActor
final class DownloadingCellResourceHelperTests: XCTestCase {

    override func setUpWithError() throws {
        try super.setUpWithError()
        let app = try XCTUnwrap(OsmAndApp.swiftInstance())
        let deadline = Date(timeIntervalSinceNow: 60)
        while (!app.initialized || app.downloadsManager == nil) && deadline.timeIntervalSinceNow > 0 {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        XCTAssertTrue(app.initialized, "the app did not finish starting")
        XCTAssertNotNil(app.downloadsManager)
    }

    func testSetupCellHandlesNilTitleOfResourceTypeWithTaskTitleAndNameFallbacks() throws {
        let helper = DownloadingCellResourceHelper()

        let taskWithTitle = StubDownloadTask()
        taskWithTitle.title = "Custom Pack"
        taskWithTitle.name = "custom_pack.obf"
        let itemWithTaskTitle = StubResourceSwiftItem()
        itemWithTaskTitle.stubResourceType = .depthMapRegion
        itemWithTaskTitle.stubResourceId = "nautical_depth.obf"
        itemWithTaskTitle.stubTask = taskWithTitle

        let cellWithTaskTitle = try XCTUnwrap(helper.getOrCreateCell("nautical_depth.obf", swiftResourceItem: itemWithTaskTitle))
        XCTAssertEqual(cellWithTaskTitle.titleLabel.text, "Custom Pack")

        let taskWithName = StubDownloadTask()
        taskWithName.name = "World seamarks"
        let itemWithTaskName = StubResourceSwiftItem()
        itemWithTaskName.stubResourceType = .unknown
        itemWithTaskName.stubResourceId = "world_seamarks.obf"
        itemWithTaskName.stubTask = taskWithName

        let cellWithTaskName = try XCTUnwrap(helper.getOrCreateCell("world_seamarks.obf", swiftResourceItem: itemWithTaskName))
        XCTAssertEqual(cellWithTaskName.titleLabel.text, "World seamarks")
    }

    func testSetupCellFallsBackToRegionNameAndResourceIdWhenTitleOfResourceTypeIsNil() throws {
        let helper = DownloadingCellResourceHelper()

        let regionItem = StubResourceSwiftItem()
        regionItem.stubResourceType = .travel
        regionItem.stubRegion = OAWorldRegion(id: "europe_france", andLocalizedName: "France")
        regionItem.stubResourceId = "france.travel.obf"

        let regionCell = try XCTUnwrap(helper.getOrCreateCell("france.travel.obf", swiftResourceItem: regionItem))
        XCTAssertEqual(regionCell.titleLabel.text, "France")

        let idOnlyItem = StubResourceSwiftItem()
        idOnlyItem.stubResourceType = .voicePack
        idOnlyItem.stubResourceId = "en_tts.voice"

        let idOnlyCell = try XCTUnwrap(helper.getOrCreateCell("en_tts.voice", swiftResourceItem: idOnlyItem))
        XCTAssertEqual(idOnlyCell.titleLabel.text, "en_tts.voice")
    }

    func testSearchDownloadingCellHandlesNilTitleOfResourceType() throws {
        let helper = SearchDownloadingCellResourceHelper()

        let item = StubResourceSwiftItem()
        item.stubResourceType = .unknown
        item.stubResourceId = "sample_region.obf"

        let cell = try XCTUnwrap(helper.getOrCreateCell("sample_region.obf", swiftResourceItem: item))
        XCTAssertEqual(cell.titleLabel.text, "sample_region.obf")
    }

    func testTitleOfResourceTypeMapsMapRegionAndDeprecatedMapDistinctly() {
        let region = OAWorldRegion(id: "europe_france", andLocalizedName: "France")
        let mapTitle = OAResourcesUISwiftHelper.title(ofResourceType: .mapRegion,
                                                     in: region,
                                                     withRegionName: true,
                                                     withResourceType: true)
        let deprecatedTitle = OAResourcesUISwiftHelper.title(ofResourceType: .deprecatedMap,
                                                            in: region,
                                                            withRegionName: true,
                                                            withResourceType: true)

        XCTAssertEqual(mapTitle, "France - \(localizedString("download_regular_maps"))")
        XCTAssertEqual(deprecatedTitle, "France - \(localizedString("unsupported_maps"))")
        XCTAssertNil(OAResourcesUISwiftHelper.title(ofResourceType: .unknown,
                                                   in: region,
                                                   withRegionName: true,
                                                   withResourceType: true))
    }
}
