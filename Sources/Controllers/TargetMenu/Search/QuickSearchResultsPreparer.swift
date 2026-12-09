//
//  QuickSearchResultsPreparer.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import Foundation

final class QuickSearchResultsPreparer {
    typealias DeliverCallback = (_ results: [OASearchResult], _ addsEmptyResult: Bool, _ addsMoreButton: Bool) -> Void

    var searching = false
    var hidesTracks = false
    private(set) var preparingResults = false
    private(set) var resultPoiTypeNames: [String] = []
    private(set) var selectedPoiTypeNames: Set<String> = []
    private(set) var unfilteredResults: [OASearchResult] = []

    private let resultPreparationQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private var resultPresentationGeneration = 0
    private var pendingMoreButton = false
    private var pendingEmptyResult = false

    private static func poiTypeNames(for results: [OASearchResult]) -> [String] {
        var names: [String] = []
        var counts: [String: Int] = [:]
        for result in results {
            guard let name = OAQuickSearchTableController.poiTypeName(for: result), !name.isEmpty else { continue }
            if counts[name] == nil {
                names.append(name)
            }
            counts[name, default: 0] += 1
        }
        return names.indices.sorted { lhs, rhs in
            let lhsCount = counts[names[lhs], default: 0]
            let rhsCount = counts[names[rhs], default: 0]
            return lhsCount != rhsCount ? lhsCount > rhsCount : lhs < rhs
        }.map { names[$0] }
    }

    func cancel() {
        resultPresentationGeneration += 1
        resultPreparationQueue.cancelAllOperations()
        preparingResults = false
        pendingMoreButton = false
        pendingEmptyResult = false
    }

    func prepare(_ sharedCollection: OASharedSearchResultCollection,
                 canDeliver: @escaping () -> Bool,
                 deliver: @escaping DeliverCallback) {
        preparingResults = true
        let generation = resultPresentationGeneration
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak self, weak operation] in
            guard let operation else { return }
            guard let results = sharedCollection.prepareVisibleResults(cancellation: { operation.isCancelled }),
                  !operation.isCancelled else { return }
            DispatchQueue.main.async {
                guard let self,
                      !operation.isCancelled,
                      self.resultPresentationGeneration == generation,
                      canDeliver() else { return }
                self.preparingResults = false
                let addsEmptyResult = self.pendingEmptyResult
                let addsMoreButton = self.pendingMoreButton
                self.pendingEmptyResult = false
                self.pendingMoreButton = false
                deliver(results, addsEmptyResult, addsMoreButton)
            }
        }
        resultPreparationQueue.addOperation(operation)
    }

    func deferMoreButtonIfPreparing() -> Bool {
        guard preparingResults else { return false }
        pendingMoreButton = true
        return true
    }

    func deferEmptyResultIfPreparing() -> Bool {
        guard preparingResults else { return false }
        pendingEmptyResult = true
        return true
    }

    func setResults(_ results: [OASearchResult]) {
        unfilteredResults = results
        refreshResultPoiTypeNames()
    }

    func visibleResults() -> [OASearchResult] {
        visibleResults(unfilteredResults)
    }

    func visibleResults(_ results: [OASearchResult]) -> [OASearchResult] {
        let results = hidesTracks ? results.filter { $0.objectType != .gpxTrack } : results
        return selectedPoiTypeNames.isEmpty
            ? results
            : results.filter { OAQuickSearchTableController.poiTypeName(for: $0).map(selectedPoiTypeNames.contains) ?? false }
    }

    func startSearch(clearsSelectedPoiTypeNames: Bool) {
        if clearsSelectedPoiTypeNames {
            selectedPoiTypeNames.removeAll()
        }
        searching = true
    }

    func finishSearch() -> Bool {
        searching = false
        guard !preparingResults else { return false }
        let selectedNames = selectedPoiTypeNames
        refreshResultPoiTypeNames()
        return selectedNames != selectedPoiTypeNames
    }

    func reset() {
        searching = false
        unfilteredResults = []
        resultPoiTypeNames = []
        selectedPoiTypeNames.removeAll()
    }

    func togglePoiType(_ name: String) {
        if selectedPoiTypeNames.remove(name) == nil {
            selectedPoiTypeNames.insert(name)
        }
    }

    private func refreshResultPoiTypeNames() {
        guard !searching || resultPoiTypeNames.isEmpty else { return }
        resultPoiTypeNames = Self.poiTypeNames(for: unfilteredResults)
        if !searching {
            selectedPoiTypeNames.formIntersection(resultPoiTypeNames)
        }
    }
}
