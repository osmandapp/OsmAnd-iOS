//
//  QuickSearchAddressSearch.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit
import OsmAndShared

protocol QuickSearchAddressSearchDelegate: AnyObject {
    func addressSearchDidEnterModalInput(_ addressSearch: QuickSearchAddressSearch)
    func addressSearchDidRestoreInput(_ addressSearch: QuickSearchAddressSearch)
    func addressSearch(_ addressSearch: QuickSearchAddressSearch, didSelectCity city: OASearchResult)
    func addressSearch(_ addressSearch: QuickSearchAddressSearch, didRequestQuery text: String)
}

final class QuickSearchAddressSearch {
    private static let nearestCitiesLimit = 15

    weak var delegate: QuickSearchAddressSearchDelegate?
    weak var addressViewController: AddressViewController?
    var isActive = false
    var needsFreshResults = false

    private(set) var citiesLoaded = false
    private var citySearchedRect: QuadRect?
    private var storedOriginalLocation: CLLocation?
    private let searchRunner: QuickSearchRunner

    private var searchUICore: OASearchUICore? {
        searchRunner.searchUICore
    }

    init(searchRunner: QuickSearchRunner) {
        self.searchRunner = searchRunner
    }

    private static func objectTypes(_ types: [EOAObjectType]) -> [OAObjectType] {
        types.map { OAObjectType.withType($0) }
    }

    func restoreSearch() {
        if isActive {
            startAddressSearch()
        } else {
            stopAddressSearch()
        }
        if let storedOriginalLocation {
            searchUICore?.update(searchUICore?.getSearchSettings()?.setOriginalLocation(storedOriginalLocation))
            self.storedOriginalLocation = nil
        }
        delegate?.addressSearchDidRestoreInput(self)
    }

    func startAddressSearch() {
        let searchTypes = Self.objectTypes([.city, .village, .postcode, .house, .streetIntersection, .street, .location, .partialLocation])
        let settings = searchUICore?.getSearchSettings()?
            .setEmptyQueryAllowed(true)?
            .setAddressSearch(true)?
            .setSortByName(false)?
            .setSearch(searchTypes)?
            .setRadiusLevel(1)
        searchUICore?.update(settings)
    }

    func startCitySearch() {
        let settings = searchUICore?.getSearchSettings()?
            .setEmptyQueryAllowed(true)?
            .setAddressSearch(true)?
            .setSortByName(true)?
            .setSearch(Self.objectTypes([.city, .village]))?
            .setRadiusLevel(1)
        searchUICore?.update(settings)
        delegate?.addressSearchDidEnterModalInput(self)
    }

    func startPostcodeSearch() {
        let settings = searchUICore?.getSearchSettings()?
            .setSearch(Self.objectTypes([.postcode]))?
            .setEmptyQueryAllowed(false)?
            .setAddressSearch(true)?
            .setSortByName(true)?
            .setRadiusLevel(1)
        searchUICore?.update(settings)
        delegate?.addressSearchDidEnterModalInput(self)
    }

    func stopAddressSearch() {
        let settings = searchUICore?.getSearchSettings()?
            .resetSearchTypes()?
            .setEmptyQueryAllowed(false)?
            .setSortByName(false)?
            .setAddressSearch(false)?
            .setRadiusLevel(1)
        searchUICore?.update(settings)
    }

    func reloadCities() {
        if let citySearchedRect, let location = searchUICore?.getSearchSettings()?.getOriginalLocation() {
            let x = Double(KMapUtils.shared.get31TileNumberX(longitude: location.coordinate.longitude))
            let y = Double(KMapUtils.shared.get31TileNumberY(latitude: location.coordinate.latitude))
            if citySearchedRect.contains(x, top: y, right: x, bottom: y) {
                return
            }
        }
        startNearestCitySearch()
        searchRunner.search("", updateResult: false, searchMore: false, onSearchStarted: nil, onPublish: nil) { [weak self] phrase in
            guard let self else { return true }
            let resultCollection = self.searchRunner.currentResultCollection()
            let appSettings = OAAppSettings.sharedManager()
            self.citySearchedRect = phrase?.getRadiusBBox31(toSearch: 1000)

            var lastCity: OASearchResult?
            if let resultCollection {
                let results = resultCollection.getCurrentSearchResults() ?? []
                self.citiesLoaded = !results.isEmpty
                let lastCityId = appSettings.lastSearchedCity
                lastCity = results.first { $0.objectType == .city && ($0.object as? OAAddress)?.addrId == lastCityId }
            }

            let lastCityName = lastCity == nil ? appSettings.lastSearchedCityName : lastCity?.localeName
            let nearestCities = resultCollection?.getCurrentSearchResults() ?? []
            self.addressViewController?.setData(lastCity: lastCity, lastCityName: lastCityName, nearestCities: Array(nearestCities.prefix(Self.nearestCitiesLimit)))
            return true
        }
        restoreSearch()
    }

    func selectStreets(lastCity: OASearchResult?, lastCityName: String) {
        if let lastCity {
            delegate?.addressSearch(self, didSelectCity: lastCity)
        } else {
            let appSettings = OAAppSettings.sharedManager()
            let lastCityId = appSettings.lastSearchedCity
            if lastCityId != UInt64.max, let lastCityPoint = appSettings.lastSearchedPoint as CLLocation? {
                startLastCitySearch(lastCityPoint)
                var cityFound = false
                searchRunner.search("", updateResult: false, searchMore: false, onSearchStarted: { _ in }, onPublish: { [weak self] resultCollection, _ in
                    guard let result = resultCollection?.getCurrentSearchResults()?.first(where: {
                        $0.objectType == .city && ($0.object as? OAAddress)?.addrId == lastCityId
                    }) else { return }
                    cityFound = true
                    guard let self else { return }
                    self.delegate?.addressSearch(self, didSelectCity: result)
                }, onSearchFinished: { [weak self] _ in
                    if !cityFound, let self {
                        self.delegate?.addressSearch(self, didRequestQuery: lastCityName + " ")
                    }
                    return false
                })
                restoreSearch()
            } else {
                delegate?.addressSearch(self, didRequestQuery: lastCityName + " ")
            }
        }
    }

    func saveLastCity(_ result: OASearchResult) {
        guard result.objectType == .city, let city = result.object as? OAAddress else { return }
        let appSettings = OAAppSettings.sharedManager()
        appSettings.lastSearchedCity = city.addrId
        appSettings.lastSearchedCityName = result.localeName
        appSettings.lastSearchedPoint = CLLocation(latitude: city.latitude, longitude: city.longitude)
        addressViewController?.updateLastCity(result)
    }

    private func startNearestCitySearch() {
        let settings = searchUICore?.getSearchSettings()?
            .setEmptyQueryAllowed(true)?
            .setAddressSearch(true)?
            .setSortByName(false)?
            .setSearch(Self.objectTypes([.city]))?
            .setRadiusLevel(1)
        searchUICore?.update(settings)
    }

    private func startLastCitySearch(_ latLon: CLLocation) {
        let settings = searchUICore?.getSearchSettings()
        storedOriginalLocation = settings?.getOriginalLocation()
        let citySettings = settings?
            .setEmptyQueryAllowed(true)?
            .setAddressSearch(true)?
            .setSortByName(false)?
            .setSearch(Self.objectTypes([.city]))?
            .setOriginalLocation(latLon)?
            .setRadiusLevel(1)
        searchUICore?.update(citySettings)
    }
}
