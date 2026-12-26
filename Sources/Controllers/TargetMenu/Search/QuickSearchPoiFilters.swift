//
//  QuickSearchPoiFilters.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

protocol QuickSearchPoiFiltersDelegate: AnyObject {
    func poiFilters(_ poiFilters: QuickSearchPoiFilters, didApply filter: OAPOIUIFilter, nameFilter: String?)
    func poiFilters(_ poiFilters: QuickSearchPoiFilters, didSelect filter: OAPOIUIFilter, showsSave: Bool)
    func poiFiltersDidChangeCustomFilters(_ poiFilters: QuickSearchPoiFilters)
    func poiFiltersDidRemoveSelectedFilter(_ poiFilters: QuickSearchPoiFilters)
    func poiFiltersDidSaveFilter(_ poiFilters: QuickSearchPoiFilters)
}

final class QuickSearchPoiFilters: NSObject {
    weak var delegate: QuickSearchPoiFiltersDelegate?
    var poiFilterApplied = false
    var currentCategoryFilterParams: String?

    private let searchRunner: QuickSearchRunner

    private var lastSelectedWord: OASearchWord? {
        searchRunner.searchUICore?.getPhrase()?.getLastSelectedWord()
    }

    init(searchRunner: QuickSearchRunner) {
        self.searchRunner = searchRunner
        super.init()
    }

    func appliedFiltersCount() -> Int {
        guard let filter = lastSelectedWord?.result?.object as? OAPOIUIFilter else { return 0 }
        var params = filter.filterByName.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !params.isEmpty else { return 0 }
        for savedParam in filter.savedFilterByName.split(whereSeparator: \.isWhitespace) {
            if let index = params.firstIndex(of: String(savedParam)) {
                params.remove(at: index)
            }
        }
        let openingHoursParams = ["shared_string_is_open", "shared_string_is_open_24_7"].map {
            localizedString($0).replacingOccurrences(of: " ", with: "_").lowercased()
        }
        var count = 0
        var hasNameFilter = false
        for param in params {
            let key = param.replacingOccurrences(of: "_", with: ":").lowercased()
            if filter.hasPoiAdditional(param) || filter.hasPoiAdditional(key) || openingHoursParams.contains(param) {
                count += 1
            } else {
                hasNameFilter = true
            }
        }
        return hasNameFilter ? count + 1 : count
    }

    func filterToEdit() -> (filter: OAPOIUIFilter, filterByName: String?)? {
        guard let searchPhrase = searchRunner.searchUICore?.getPhrase(),
              searchPhrase.isLastWord(.poiType) else { return nil }

        let filterByName = searchPhrase.getUnknownSearchPhrase()?.trimmingCharacters(in: .whitespacesAndNewlines)
        let object = searchPhrase.getLastSelectedWord()?.result?.object
        if let model = object as? OAPOIUIFilter {
            if !model.savedFilterByName.isEmpty {
                model.filterByName = model.savedFilterByName
            }
            return (model, filterByName)
        } else if let abstractPoiType = object as? OAPOIBaseType {
            guard let custom = OAPOIFiltersHelper.sharedInstance().getFilterById(STD_PREFIX + abstractPoiType.name) else { return nil }
            custom.clear()
            custom.updateTypes(toAccept: abstractPoiType)
            return (custom, filterByName)
        } else if let topIndexFilter = object as? OATopIndexFilter {
            guard let custom = createPOIUIFilter(with: topIndexFilter) else { return nil }
            custom.filterByKey = ""
            custom.filterByName = ""
            return (custom, filterByName)
        }
        return nil
    }

    func createPOIUIFilter(with topIndexFilter: OATopIndexFilter) -> OAPOIUIFilter? {
        guard let filtersHelper = OAPOIFiltersHelper.sharedInstance() else { return nil }
        if let filter = filtersHelper.getFilterById(topIndexFilter.getId()) {
            return filter
        }
        guard let resultCollection = searchRunner.searchHelper?.getResultCollection() else { return nil }
        let acceptedTypes = NSMapTable<OAPOICategory, NSMutableSet>.strongToStrongObjects()
        for result in resultCollection.getCurrentSearchResults() ?? [] {
            guard let poi = result.object as? OAPOI, let poiCategory = poi.type?.category else { continue }
            let subtypes: NSMutableSet
            if let existingSubtypes = acceptedTypes.object(forKey: poiCategory) {
                subtypes = existingSubtypes
            } else {
                subtypes = NSMutableSet()
                acceptedTypes.setObject(subtypes, forKey: poiCategory)
            }
            if let subType = poi.subType {
                subtypes.add(subType)
            }
        }
        return filtersHelper.getFilter(topIndexFilter, acceptedTypes: acceptedTypes)
    }

    func resetAppliedFilter() {
        if let params = currentCategoryFilterParams,
           !params.trimmingCharacters(in: .whitespaces).isEmpty,
           let filter = lastSelectedWord?.result?.object as? OAPOIUIFilter {
            filter.removeUnsavedFilterByName()
        }
        currentCategoryFilterParams = nil
    }

    private func createAndRefreshCustomFilter(_ newFilter: OAPOIUIFilter, newName: String?) {
        guard let newName, !newName.isEmpty else { return }
        let filterToSave = OAPOIUIFilter(name: newName, filterId: nil, acceptedTypes: newFilter.getAcceptedTypes())
        if let topIndexFilter = newFilter.additionalFilter {
            filterToSave.setTopIndexFilterWithTag(topIndexFilter.getTag(), value: topIndexFilter.getValue())
        }
        if !newFilter.filterByName.isEmpty {
            filterToSave.savedFilterByName = newFilter.filterByName
        }
        guard OAPOIFiltersHelper.sharedInstance().createPoiFilter(filterToSave) else { return }
        searchRunner.searchHelper?.refreshCustomPoiFilters()
        guard let delegate else { return }
        delegate.poiFilters(self, didApply: filterToSave, nameFilter: "")
        delegate.poiFiltersDidChangeCustomFilters(self)
        delegate.poiFiltersDidSaveFilter(self)
    }
}

extension QuickSearchPoiFilters: OAPOIFilterViewDelegate {
    func update(_ filter: OAPOIUIFilter, nameFilter: String) -> Bool {
        searchRunner.searchHelper?.refreshCustomPoiFilters()
        delegate?.poiFilters(self, didApply: filter, nameFilter: nameFilter)
        return true
    }

    func remove(_ filter: OAPOIUIFilter) -> Bool {
        guard remove([filter]) else { return false }
        delegate?.poiFiltersDidRemoveSelectedFilter(self)
        return true
    }

    func createSaveFilterDialog(_ filter: OAPOIUIFilter, customSaveAction: Bool) -> UIAlertController {
        let saveDialog = UIAlertController(title: localizedString("access_hint_enter_name"),
                                           message: localizedString("new_filter_desc"),
                                           preferredStyle: .alert)
        saveDialog.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        if !customSaveAction {
            saveDialog.addAction(UIAlertAction(title: localizedString("shared_string_save"), style: .default) { [weak self, weak saveDialog] _ in
                self?.search(by: filter, newName: saveDialog?.textFields?.first?.text, willSaved: true)
            })
        }
        saveDialog.addTextField { textField in
            textField.text = filter.name
        }
        return saveDialog
    }

    func search(by filter: OAPOIUIFilter, newName: String?, willSaved: Bool) {
        currentCategoryFilterParams = nil
        delegate?.poiFilters(self, didSelect: filter, showsSave: !willSaved)
        if willSaved {
            createAndRefreshCustomFilter(filter, newName: newName)
        }
    }
}

extension QuickSearchPoiFilters: OAPOIFiltersRemoveDelegate {
    func remove(_ filters: [OAPOIUIFilter]) -> Bool {
        guard let filtersHelper = OAPOIFiltersHelper.sharedInstance() else { return false }
        var allRemoved = true
        var anyRemoved = false
        for filter in filters {
            guard filtersHelper.removePoiFilter(filter) else {
                allRemoved = false
                continue
            }
            filtersHelper.removeSelectedPoiFilter(filter)
            filtersHelper.removeReplacedPoiFilter(filter)
            anyRemoved = true
        }
        if anyRemoved {
            searchRunner.searchHelper?.refreshCustomPoiFilters()
            delegate?.poiFiltersDidChangeCustomFilters(self)
            OARootViewController.instance().mapPanel.mapViewController.updatePoiLayer()
        }
        return allRemoved
    }
}
