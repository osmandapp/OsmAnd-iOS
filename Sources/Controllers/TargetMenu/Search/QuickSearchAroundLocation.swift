//
//  QuickSearchAroundLocation.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit
import OsmAndShared

protocol QuickSearchAroundLocationDelegate: AnyObject {
    var searchAroundLocation: CLLocation { get }
    var searchAroundNearMapCenter: Bool { get }

    func searchAround(_ searchAround: QuickSearchAroundLocation, setLocation location: CLLocation, nearMapCenter: Bool, distanceFromMyLocation: Double?)
    func searchAround(_ searchAround: QuickSearchAroundLocation, updatePoiTypeLocation location: CLLocation)
    func searchAround(_ searchAround: QuickSearchAroundLocation, applySpatialLocation location: CLLocation)
    func searchAround(_ searchAround: QuickSearchAroundLocation, didChangeLocation location: CLLocation)
}

final class QuickSearchAroundLocation {
    struct SpatialSearchScope {
        let name: String
        let location: CLLocation
    }

    private static let searchAroundDistanceThreshold: CLLocationDistance = 70000
    private static let myLocationThreshold: CLLocationDistance = 50

    weak var delegate: QuickSearchAroundLocationDelegate?
    var openedNearMapCenter = false

    private(set) var spatialSearchScope: SpatialSearchScope?
    private(set) var useSpatialSearchLocation = false

    var selectedOption: QuickSearchChipsModel.SearchAroundOption {
        if useSpatialSearchLocation, spatialSearchScope != nil {
            return .spatialLocation
        }
        return delegate?.searchAroundNearMapCenter == true ? .mapCenter : .myLocation
    }

    var isMapCenterOptionAvailable: Bool {
        guard let distance = QuickSearchChipsModel.mapCenterDistanceFromMyLocation else { return false }
        return openedNearMapCenter || distance >= Self.searchAroundDistanceThreshold
    }

    var showsChip: Bool {
        spatialSearchScope != nil || isMapCenterOptionAvailable
    }

    static func isMapCenterAtMyLocation(_ mapCenter: CLLocation) -> Bool {
        guard let myLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation else { return false }
        if OAMapViewTrackingUtilities.instance()?.isMapLinkedToLocation() == true {
            return true
        }
        return myLocation.distance(from: mapCenter) < myLocationThreshold
    }

    static func setLocation(_ location: CLLocation, of result: OASearchResult?) {
        guard let result else { return }
        result.location = location
        result.sharedResult?.location = KLatLon(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
    }

    func searchNearMyLocation() {
        guard let myLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation else { return }
        useSpatialSearchLocation = false
        delegate?.searchAround(self, setLocation: myLocation, nearMapCenter: false, distanceFromMyLocation: 0)
        locationChanged(myLocation)
    }

    func searchNearMapCenter() {
        guard let mapCenter = OARootViewController.instance()?.mapPanel?.mapViewController.getMapLocation() else { return }
        var distanceFromMyLocation: Double?
        if let myLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation {
            distanceFromMyLocation = myLocation.distance(from: mapCenter)
        }
        useSpatialSearchLocation = false
        delegate?.searchAround(self, setLocation: mapCenter, nearMapCenter: true, distanceFromMyLocation: distanceFromMyLocation)
        locationChanged(mapCenter)
    }

    func searchNearSpatialLocation() {
        guard selectedOption != .spatialLocation, let spatialSearchScope else { return }
        useSpatialSearchLocation = true
        delegate?.searchAround(self, applySpatialLocation: spatialSearchScope.location)
        locationChanged(spatialSearchScope.location)
    }

    func applySpatialSearchScope(of searchResult: OASearchResult) {
        guard let reference = searchResult.spatialCategoryReference,
              let referenceName = searchResult.spatialCategoryReferenceName,
              let latLon = reference.getLocation() else { return }
        let location = CLLocation(latitude: latLon.latitude, longitude: latLon.longitude)
        spatialSearchScope = SpatialSearchScope(name: referenceName, location: location)
        useSpatialSearchLocation = true
        Self.setLocation(location, of: searchResult)
        delegate?.searchAround(self, applySpatialLocation: location)
    }

    func resetSpatialSearchScope() {
        let wasUsingSpatialSearchLocation = useSpatialSearchLocation
        spatialSearchScope = nil
        useSpatialSearchLocation = false
        guard wasUsingSpatialSearchLocation else { return }
        restoreDefaultSearchLocation()
    }

    func updateLocationAfterMapReturn() {
        guard !useSpatialSearchLocation,
              let mapCenter = OARootViewController.instance()?.mapPanel?.mapViewController.getMapLocation() else { return }
        let nearMapCenter = !Self.isMapCenterAtMyLocation(mapCenter)
        guard let location = nearMapCenter ? mapCenter : OsmAndApp.swiftInstance().locationServices?.lastKnownLocation else { return }
        updateLocation(location, nearMapCenter: nearMapCenter)
    }

    func moveMapToSearchLocation() {
        let location: CLLocationCoordinate2D
        if useSpatialSearchLocation, let spatialSearchScope {
            location = spatialSearchScope.location.coordinate
        } else if delegate?.searchAroundNearMapCenter == false, let myLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation {
            location = myLocation.coordinate
        } else {
            return
        }
        let position = Point31(x: KMapUtils.shared.get31TileNumberX(longitude: location.longitude),
                               y: KMapUtils.shared.get31TileNumberY(latitude: location.latitude))
        OARootViewController.instance().mapPanel.mapViewController.go(toPosition: position, animated: true)
    }

    private func locationChanged(_ location: CLLocation) {
        guard let delegate else { return }
        delegate.searchAround(self, updatePoiTypeLocation: location)
        delegate.searchAround(self, didChangeLocation: location)
    }

    private func restoreDefaultSearchLocation() {
        if let mapCenter = OARootViewController.instance()?.mapPanel?.mapViewController.getMapLocation(),
           !Self.isMapCenterAtMyLocation(mapCenter) {
            updateLocation(mapCenter, nearMapCenter: true)
        } else if let myLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation {
            updateLocation(myLocation, nearMapCenter: false)
        } else if let delegate {
            updateLocation(delegate.searchAroundLocation, nearMapCenter: delegate.searchAroundNearMapCenter)
        }
    }

    private func updateLocation(_ location: CLLocation, nearMapCenter: Bool) {
        guard let delegate else { return }
        delegate.searchAround(self, setLocation: location, nearMapCenter: nearMapCenter, distanceFromMyLocation: nil)
        delegate.searchAround(self, updatePoiTypeLocation: location)
    }
}
