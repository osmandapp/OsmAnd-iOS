//
//  QuickSearchChipsModel.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

protocol QuickSearchChipsModelDelegate: AnyObject {
    func chipsModel(_ chipsModel: QuickSearchChipsModel, didSelectSortOption option: QuickSearchChipsModel.SortOption)
    func chipsModel(_ chipsModel: QuickSearchChipsModel, didSelectSearchAroundOption option: QuickSearchChipsModel.SearchAroundOption)
    func chipsModel(_ chipsModel: QuickSearchChipsModel, didTogglePoiType name: String)
    func chipsModelDidRequestFilters(_ chipsModel: QuickSearchChipsModel)
}

final class QuickSearchChipsModel {
    enum SearchAroundOption {
        case myLocation
        case mapCenter
        case spatialLocation
    }

    enum SortOption: CaseIterable {
        case nearest
        case relevance

        var id: String {
            self == .nearest ? "nearest" : "relevance"
        }

        var title: String {
            localizedString(self == .nearest ? "shared_string_nearest" : "sort_by_relevance")
        }

        var sortType: OASearchSortType {
            self == .nearest ? .onlyByDistance : .byRelevance
        }
    }

    struct ChipsState: Equatable {
        let sortOption: SortOption
        let nearestSortOnly: Bool
        let searchAroundOption: SearchAroundOption
        let showsSearchAround: Bool
        let showsMapCenterOption: Bool
        let spatialScopeName: String?
        let showsFilters: Bool
        let appliedFiltersCount: Int
        let filtersApplied: Bool
    }

    struct PoiTypeChipsState: Equatable {
        let names: [String]
        let selectedNames: Set<String>
        let isEnabled: Bool
    }

    private static let chipIconSize: CGFloat = 20
    private static let sortIconPointSize: CGFloat = 15
    private static let sortGroupId = "sort"
    private static let searchAroundGroupId = "search_around"
    private static let filtersGroupId = "filters"
    private static let nearMeOptionId = "near_me"
    private static let mapCenterOptionId = "map_center"
    private static let spatialLocationOptionId = "spatial_location"

    static var mapCenterDistanceFromMyLocation: CLLocationDistance? {
        guard let myLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation,
              let mapCenter = OARootViewController.instance()?.mapPanel?.mapViewController.getMapLocation() else { return nil }
        return myLocation.distance(from: mapCenter)
    }

    weak var delegate: QuickSearchChipsModelDelegate?
    var selectedSortOption: SortOption = .relevance

    private var sortContextId: String?
    private var chipsState: ChipsState?
    private var poiTypeChipsState: PoiTypeChipsState?
    private weak var chipsView: SortFilterChipsView?
    private weak var poiTypeChipsView: SortFilterChipsView?

    static func isNearestPoiSearch(_ word: OASearchWord?) -> Bool {
        guard let word, word.getType() == .poiType, let filter = word.result?.object as? OACustomSearchPoiFilter else { return false }
        return filter.getDefaultSearchType() == .onlyByDistance
    }

    private static func searchFilterId(for word: OASearchWord?) -> String? {
        guard let word, word.getType() == .poiType else { return nil }
        switch word.result?.object {
        case let filter as OACustomSearchPoiFilter:
            return filter.getId()
        case let filter as OATopIndexFilter:
            return filter.getId()
        case let poiType as OAPOIBaseType:
            return STD_PREFIX + poiType.name
        default:
            return nil
        }
    }

    private static func chipImage(_ image: UIImage?) -> UIImage? {
        guard let image else { return nil }
        if image.isSymbolImage {
            return image.applyingSymbolConfiguration(UIImage.SymbolConfiguration(textStyle: .subheadline))
        }
        return image.resizedTemplateImage(with: chipIconSize)
    }

    func attach(chipsView: SortFilterChipsView, poiTypeChipsView: SortFilterChipsView) {
        chipsView.dataSource = self
        chipsView.delegate = self
        poiTypeChipsView.dataSource = self
        poiTypeChipsView.delegate = self
        self.chipsView = chipsView
        self.poiTypeChipsView = poiTypeChipsView
    }

    func update(_ state: ChipsState) {
        guard state != chipsState else { return }
        chipsState = state
        chipsView?.reloadData()
    }

    func update(_ state: PoiTypeChipsState) {
        guard state != poiTypeChipsState else { return }
        poiTypeChipsState = state
        poiTypeChipsView?.reloadData()
    }

    func resetChipsState() {
        chipsState = nil
    }

    func updateDefaultSortOption(for word: OASearchWord?) {
        let contextId = Self.searchFilterId(for: word)
        if Self.isNearestPoiSearch(word) {
            sortContextId = contextId
            selectedSortOption = .nearest
        } else if sortContextId != contextId {
            sortContextId = contextId
            selectedSortOption = .relevance
        }
    }

    func selectSortOption(_ option: SortOption, nearestSortOnly: Bool) -> Bool {
        guard !nearestSortOnly || option == .nearest, option != selectedSortOption else { return false }
        selectedSortOption = option
        return true
    }

    private func sortChipGroup(_ chipsState: ChipsState) -> SortFilterChipGroup {
        let options = SortOption.allCases.map { option in
            SortFilterChipOption(id: option.id,
                                 title: option.title,
                                 image: nil,
                                 originalSizeImage: nil,
                                 isSelected: option == chipsState.sortOption,
                                 isEnabled: !chipsState.nearestSortOnly || option == .nearest)
        }
        return SortFilterChipGroup(id: Self.sortGroupId,
                                   chipTitle: chipsState.sortOption.title,
                                   chipImage: UIImage(systemName: "arrow.up.arrow.down",
                                                      withConfiguration: UIImage.SymbolConfiguration(pointSize: Self.sortIconPointSize)),
                                   selectionMode: .single,
                                   sections: [SortFilterChipSection(options: options)],
                                   menuTitle: localizedString("sort_by"))
    }

    private func poiTypeChipGroups() -> [SortFilterChipGroup] {
        guard let poiTypeChipsState else { return [] }
        return poiTypeChipsState.names.map { name in
            SortFilterChipGroup(id: name,
                                chipTitle: name,
                                chipImage: nil,
                                selectionMode: .toggle,
                                isToggleOn: poiTypeChipsState.selectedNames.contains(name),
                                isEnabled: poiTypeChipsState.isEnabled)
        }
    }

    private func searchAroundChipGroup(_ chipsState: ChipsState) -> SortFilterChipGroup {
        var options: [SortFilterChipOption] = []
        if chipsState.showsMapCenterOption {
            var mapCenterDescription: String?
            if let distance = Self.mapCenterDistanceFromMyLocation {
                let formattedDistance = OAOsmAndFormatter.getFormattedDistance(Float(distance)) ?? ""
                mapCenterDescription = String(format: localizedString("search_around_map_center_description"), formattedDistance)
            }
            options.append(SortFilterChipOption(id: Self.mapCenterOptionId,
                                                title: localizedString("shared_string_map_center"),
                                                image: nil,
                                                originalSizeImage: UIImage(systemName: "map"),
                                                isSelected: chipsState.searchAroundOption == .mapCenter,
                                                subtitle: mapCenterDescription))
        }
        options.append(SortFilterChipOption(id: Self.nearMeOptionId,
                                            title: localizedString("search_near_me"),
                                            image: nil,
                                            originalSizeImage: UIImage(systemName: "location.fill"),
                                            isSelected: chipsState.searchAroundOption == .myLocation,
                                            subtitle: localizedString("search_around_my_location_description")))
        if let spatialScopeName = chipsState.spatialScopeName {
            options.append(SortFilterChipOption(id: Self.spatialLocationOptionId,
                                                title: spatialScopeName.isEmpty ? localizedString("shared_string_location") : spatialScopeName,
                                                image: nil,
                                                originalSizeImage: UIImage.icCustomLocationMarker.withRenderingMode(.alwaysTemplate),
                                                isSelected: chipsState.searchAroundOption == .spatialLocation))
        }
        let selectedOption = options.first(where: \.isSelected) ?? options[0]
        return SortFilterChipGroup(id: Self.searchAroundGroupId,
                                   chipTitle: selectedOption.title,
                                   chipImage: Self.chipImage(selectedOption.originalSizeImage),
                                   selectionMode: .single,
                                   sections: [SortFilterChipSection(options: options)])
    }
}

extension QuickSearchChipsModel: SortFilterChipsDataSource, SortFilterChipsDelegate {
    func chipGroups(for chipsView: SortFilterChipsView) -> [SortFilterChipGroup] {
        if chipsView === poiTypeChipsView {
            return poiTypeChipGroups()
        }
        guard let chipsState else { return [] }
        var groups: [SortFilterChipGroup] = []
        if chipsState.showsFilters {
            let count = chipsState.appliedFiltersCount
            groups.append(SortFilterChipGroup(id: Self.filtersGroupId,
                                              chipTitle: count > 0
                                                        ? String(format: localizedString("ltr_or_rtl_combine_with_brackets"), localizedString("shared_string_filters"), String(count))
                                                        : localizedString("shared_string_filters"),
                                              chipImage: UIImage.icCustomFilter.resizedTemplateImage(with: Self.chipIconSize),
                                              selectionMode: .toggle,
                                              isToggleOn: chipsState.filtersApplied))
        }
        groups.append(sortChipGroup(chipsState))
        if chipsState.showsSearchAround {
            groups.append(searchAroundChipGroup(chipsState))
        }
        return groups
    }

    func chipsView(_ chipsView: SortFilterChipsView, didSelectOption optionId: String, inGroup groupId: String) {
        if groupId == Self.sortGroupId {
            if let option = SortOption.allCases.first(where: { $0.id == optionId }) {
                delegate?.chipsModel(self, didSelectSortOption: option)
            }
            return
        }
        guard groupId == Self.searchAroundGroupId else { return }
        if optionId == Self.nearMeOptionId {
            delegate?.chipsModel(self, didSelectSearchAroundOption: .myLocation)
        } else if optionId == Self.mapCenterOptionId {
            delegate?.chipsModel(self, didSelectSearchAroundOption: .mapCenter)
        } else if optionId == Self.spatialLocationOptionId {
            delegate?.chipsModel(self, didSelectSearchAroundOption: .spatialLocation)
        }
    }

    func chipsView(_ chipsView: SortFilterChipsView, didToggleGroup groupId: String, isOn: Bool) {
        if chipsView === poiTypeChipsView {
            delegate?.chipsModel(self, didTogglePoiType: groupId)
        } else if groupId == Self.filtersGroupId {
            delegate?.chipsModelDidRequestFilters(self)
        }
    }
}
