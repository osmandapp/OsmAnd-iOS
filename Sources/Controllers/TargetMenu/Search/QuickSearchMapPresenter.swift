//
//  QuickSearchMapPresenter.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

protocol QuickSearchMapPresenterDelegate: AnyObject {
    var mapPresenterSearchText: String { get }

    func mapPresenterDismissSearch(completion: (() -> Void)?)
    func mapPresenterWillReturnToSearch()
    func mapPresenterOpenSearch(with filter: OAPOIUIFilter)
    func mapPresenterResetSearch()
}

final class QuickSearchMapPresenter: NSObject {
    weak var delegate: QuickSearchMapPresenterDelegate?

    private var searchToolbarViewController: OASearchToolbarViewController?
    private var restoresSearchFromMap = false
    private var filterToKeep: OAPOIUIFilter?
    private var clearsPoiFiltersOnToolbarClose = false
    private var showsSpatialResultsOnMap = false
    private var placesListContent: (filter: OAPOIUIFilter, searchResults: [OASearchResult]?)?
    private var placesListViewController: SearchPlacesOnMapViewController?
    private var viewControllersToRestore: [UIViewController] = []

    func takeViewControllersToRestore() -> [UIViewController] {
        let viewControllers = viewControllersToRestore
        viewControllersToRestore.removeAll()
        return viewControllers
    }

    func showToolbar(_ filter: OAPOIUIFilter?, restoresSearch: Bool, clearsPoiFiltersOnClose: Bool = false, allowsKeepingFilter: Bool = false) {
        hidePlacesList()
        restoresSearchFromMap = restoresSearch
        clearsPoiFiltersOnToolbarClose = clearsPoiFiltersOnClose
        if !restoresSearch {
            viewControllersToRestore.removeAll()
        }
        let toolbar: OASearchToolbarViewController
        if let searchToolbarViewController {
            toolbar = searchToolbarViewController
        } else {
            toolbar = OASearchToolbarViewController(nibName: "OASearchToolbarViewController", bundle: nil)
            toolbar.searchDelegate = self
            searchToolbarViewController = toolbar
        }
        toolbar.setFilter(filter)
        filterToKeep = allowsKeepingFilter ? filter : nil
        toolbar.keepButtonVisible = keepableFilter(filterToKeep) != nil
        if let filter, filter.filterId != BY_NAME_FILTER_ID {
            toolbar.toolbarTitle = filter.name
        } else {
            toolbar.toolbarTitle = (delegate?.mapPresenterSearchText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        OARootViewController.instance().mapPanel.showToolbar(toolbar)
    }

    private func keepableFilter(_ filter: OAPOIUIFilter?) -> OAPOIUIFilter? {
        guard let filter,
              filter.filterId != CUSTOM_FILTER_ID,
              filter.filterId != BY_NAME_FILTER_ID,
              !filter.isWikiFilter(),
              let filtersHelper = OAPOIFiltersHelper.sharedInstance(),
              let storedFilter = filtersHelper.getFilterById(filter.filterId),
              filter.filterByName == storedFilter.savedFilterByName,
              filter.baseType?.isAdditional() != true || filter.baseType === storedFilter.baseType,
              !filtersHelper.isPoiFilterSelected(storedFilter) else { return nil }
        return storedFilter
    }

    func hideToolbar() {
        restoresSearchFromMap = false
        filterToKeep = nil
        hidePlacesList()
        clearSpatialResultsOnMap()
        guard let searchToolbarViewController else { return }
        OARootViewController.instance().mapPanel.hideToolbar(searchToolbarViewController)
    }

    func showOnMap(filter: OAPOIUIFilter?, spatialResults: [OASearchResult]?, allowsKeepingFilter: Bool) {
        if let spatialResults {
            showSpatialResultsOnMap(spatialResults)
        } else {
            clearSpatialResultsOnMap()
            if let filter {
                OAPOIFiltersHelper.sharedInstance().replaceSelectedPoiFilters(filter)
            }
            OARootViewController.instance().mapPanel.mapViewController.updatePoiLayer()
        }
        showToolbar(filter, restoresSearch: true, allowsKeepingFilter: allowsKeepingFilter)
        if let filter {
            enablePlacesList(filter: filter, searchResults: spatialResults)
        }
        delegate?.mapPresenterDismissSearch(completion: nil)
    }

    func showPopularPlaces(_ results: [OASearchResult],
                           filter: OAPOIUIFilter,
                           coordinates: [CLLocationCoordinate2D],
                           viewControllersToRestore: [UIViewController]?) {
        if let viewControllersToRestore {
            self.viewControllersToRestore = viewControllersToRestore
        }
        showSpatialResultsOnMap(results)
        showToolbar(filter, restoresSearch: true)
        searchToolbarViewController?.toolbarTitle = localizedString("popular_places")
        enablePlacesList(filter: filter, searchResults: results)
        dismissSearchAndDisplayArea(coordinates, maxZoom: Float(PREFERRED_POI_ZOOM))
    }

    func dismissSearchAndDisplayArea(_ coordinates: [CLLocationCoordinate2D], maxZoom: Float) {
        var topLeft = CLLocationCoordinate2D(latitude: -90, longitude: 180)
        var bottomRight = CLLocationCoordinate2D(latitude: 90, longitude: -180)
        for coordinate in coordinates {
            topLeft.latitude = max(topLeft.latitude, coordinate.latitude)
            topLeft.longitude = min(topLeft.longitude, coordinate.longitude)
            bottomRight.latitude = min(bottomRight.latitude, coordinate.latitude)
            bottomRight.longitude = max(bottomRight.longitude, coordinate.longitude)
        }
        let mapPanel = OARootViewController.instance().mapPanel
        delegate?.mapPresenterDismissSearch {
            guard let mapPanel else { return }
            mapPanel.displayArea(onMap: topLeft, bottomRight: bottomRight, maxZoom: maxZoom, screenBBox: mapPanel.view.bounds.size, bottomInset: 0, leftInset: 0, topInset: 0)
        }
    }

    private func showSpatialResultsOnMap(_ results: [OASearchResult]) {
        showsSpatialResultsOnMap = true
        OARootViewController.instance().mapPanel.mapViewController.getMapPoiLayer().setCustomSearchResults(results)
    }

    private func clearSpatialResultsOnMap() {
        guard showsSpatialResultsOnMap else { return }
        showsSpatialResultsOnMap = false
        OARootViewController.instance().mapPanel.mapViewController.getMapPoiLayer().setCustomSearchResults(nil)
    }

    private func enablePlacesList(filter: OAPOIUIFilter, searchResults: [OASearchResult]?) {
        placesListContent = (filter, searchResults)
        searchToolbarViewController?.listButtonVisible = true
    }

    private func hidePlacesList() {
        placesListContent = nil
        searchToolbarViewController?.listButtonVisible = false
        guard let placesListViewController else { return }
        self.placesListViewController = nil
        let mapPanel = OARootViewController.instance().mapPanel
        if mapPanel?.scrollableHudViewController === placesListViewController {
            mapPanel?.hideScrollableHudViewController()
        }
    }
}

extension QuickSearchMapPresenter: OASearchToolbarViewControllerProtocol {
    func searchToolbarOpenSearch(_ filter: OAPOIUIFilter?) {
        if let filter, filter.filterId == BY_NAME_FILTER_ID {
            OAPOIFiltersHelper.sharedInstance().removeSelectedPoiFilter(filter)
        }
        let mapPanel = OARootViewController.instance().mapPanel
        if restoresSearchFromMap {
            hideToolbar()
            delegate?.mapPresenterWillReturnToSearch()
            mapPanel?.reopenSearch()
        } else if let filter {
            hideToolbar()
            delegate?.mapPresenterOpenSearch(with: filter)
        } else {
            mapPanel?.openSearch()
        }
    }

    func searchToolbarToggleList() {
        if let placesListViewController, placesListViewController.isListVisible {
            self.placesListViewController = nil
            placesListViewController.hide()
            return
        }
        guard let placesListContent else { return }
        let placesList = SearchPlacesOnMapViewController(filter: placesListContent.filter,
                                                         searchResults: placesListContent.searchResults,
                                                         toolbar: searchToolbarViewController)
        placesListViewController = placesList
        OARootViewController.instance().mapPanel.showScrollableHudViewController(placesList)
    }

    func searchToolbarKeepOnMap() {
        guard let filter = keepableFilter(filterToKeep) else { return }
        filter.removeUnsavedFilterByName()
        OAPOIFiltersHelper.sharedInstance().addSelectedPoiFilter(filter)
        searchToolbarClose()
        OAUtilities.showToast("",
                              details: String(format: localizedString("poi_filter_kept_on_map"), filter.getName()),
                              duration: 4,
                              in: OARootViewController.instance().view)
    }

    func searchToolbarClose() {
        viewControllersToRestore.removeAll()
        delegate?.mapPresenterResetSearch()
        let filtersHelper: OAPOIFiltersHelper = .sharedInstance()
        if clearsPoiFiltersOnToolbarClose {
            filtersHelper.clearGeneralSelectedPoiFilters()
        } else {
            filtersHelper.hidePoiFilters()
        }
        let mapPanel = OARootViewController.instance().mapPanel
        mapPanel?.mapViewController.updatePoiLayer()
        hideToolbar()
    }
}
