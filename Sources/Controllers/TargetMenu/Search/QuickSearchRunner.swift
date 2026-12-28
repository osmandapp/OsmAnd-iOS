//
//  QuickSearchRunner.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import Foundation

protocol QuickSearchRunnerDelegate: AnyObject {
    func searchRunnerWillStartSearch(_ runner: QuickSearchRunner, clearsSelectedPoiTypeNames: Bool)
    func searchRunner(_ runner: QuickSearchRunner, didUpdateResults resultCollection: OASearchResultCollection?)
    func searchRunnerWillFinishSearch(_ runner: QuickSearchRunner)
    func searchRunner(_ runner: QuickSearchRunner, didFinishSearch phrase: OASearchPhrase?, onPublish: QuickSearchRunner.PublishCallback?)
    func searchRunnerDidCompleteResults(_ runner: QuickSearchRunner)
}

final class QuickSearchRunner {
    typealias SearchStartedCallback = (OASearchPhrase?) -> Void
    typealias PublishCallback = (OASearchResultCollection?, Bool) -> Void
    typealias SearchFinishedCallback = (OASearchPhrase?) -> Bool

    weak var delegate: QuickSearchRunnerDelegate?
    var paused = false
    var interruptedSearch = false

    private(set) var searchHelper: OAQuickSearchHelper?
    private(set) var searchUICore: OASearchUICore?
    private(set) var cancelPrev = false
    private(set) var searchRequestNumber = 0

    func attach(_ searchHelper: OAQuickSearchHelper?) {
        self.searchHelper = searchHelper
        searchUICore = searchHelper?.getCore()
    }

    func observeSearchCore() {
        searchUICore?.onSearchStart = { [weak self] in
            self?.cancelPrev = false
        }
        searchUICore?.onResultsComplete = { [weak self] in
            DispatchQueue.main.async {
                guard let self, !self.paused else { return }
                self.delegate?.searchRunnerDidCompleteResults(self)
            }
        }
    }

    func setResultCollection(_ resultCollection: OASearchResultCollection?) {
        searchHelper?.setResultCollection(resultCollection)
    }

    func currentResultCollection() -> OASearchResultCollection? {
        searchHelper?.getResultCollection()
    }

    func resetRadiusLevel(_ settings: OASearchSettings?) {
        guard let settings, settings.getRadiusLevel() != 1 else { return }
        searchUICore?.update(settings.setRadiusLevel(1))
    }

    func isSearchMoreAvailable(_ phrase: OASearchPhrase?) -> Bool {
        currentResultCollection()?.hasMoreSpatialSearchResults() == true || searchUICore?.isSearchMoreAvailable(phrase) == true
    }

    func invalidateRequest() {
        searchRequestNumber += 1
    }

    func search(_ text: String,
                updateResult: Bool,
                searchMore: Bool,
                preserveSelectedPoiTypeNames: Bool = false,
                onSearchStarted: SearchStartedCallback?,
                onPublish: PublishCallback?,
                onSearchFinished: SearchFinishedCallback?) {
        if searchHelper?.updateSearchEngine(searchUICore?.getSearchSettings()?.getOriginalLocation()) == true, searchMore {
            resetRadiusLevel(searchUICore?.getSearchSettings())
            search(text,
                   updateResult: updateResult,
                   searchMore: false,
                   preserveSelectedPoiTypeNames: true,
                   onSearchStarted: onSearchStarted,
                   onPublish: onPublish,
                   onSearchFinished: onSearchFinished)
            return
        }
        delegate?.searchRunnerWillStartSearch(self, clearsSelectedPoiTypeNames: !searchMore && !preserveSelectedPoiTypeNames)
        interruptedSearch = false
        cancelPrev = true
        searchRequestNumber += 1
        let requestNumber = searchRequestNumber

        var regionResultCollection: OASearchResultCollection?
        var regionResultApi: NSObject?
        var results: [OASearchResult] = []

        let matcher = OAResultMatcher<OASearchResult>(publishFunc: { [weak self] object in
            guard let self, let result = object?.pointee as? OASearchResult else { return false }
            if result.objectType == .searchStarted {
                self.cancelPrev = false
            }
            if self.paused || self.cancelPrev {
                return false
            }
            switch result.objectType {
            case .searchStarted:
                if let onSearchStarted {
                    DispatchQueue.main.async {
                        guard !self.paused, requestNumber == self.searchRequestNumber else { return }
                        onSearchStarted(result.requiredSearchPhrase)
                    }
                }
            case .filterFinished:
                DispatchQueue.main.async {
                    guard !self.paused, requestNumber == self.searchRequestNumber else { return }
                    self.delegate?.searchRunner(self, didUpdateResults: self.searchUICore?.getCurrentSearchResult())
                }
            case .searchFinished:
                DispatchQueue.main.async {
                    guard !self.paused, requestNumber == self.searchRequestNumber else { return }
                    self.delegate?.searchRunnerWillFinishSearch(self)
                    guard onSearchFinished?(result.requiredSearchPhrase) ?? true else { return }
                    self.delegate?.searchRunner(self, didFinishSearch: result.requiredSearchPhrase, onPublish: onPublish)
                }
            case .searchApiFinished:
                let searchApi = result.object
                let regionCollection = regionResultCollection
                let hasRegionCollection = searchApi === regionResultApi && regionCollection != nil
                let apiResults = hasRegionCollection ? (regionCollection?.getCurrentSearchResults() ?? []) : results
                regionResultApi = nil
                regionResultCollection = nil
                results = []
                self.showApiResults(apiResults,
                                    phrase: result.requiredSearchPhrase,
                                    api: searchApi,
                                    hasRegionCollection: hasRegionCollection,
                                    requestNumber: requestNumber,
                                    onPublish: onPublish)
            case .searchApiRegionFinished:
                regionResultApi = result.object
                regionResultCollection = self.searchUICore?
                    .createResultCollection(for: result.requiredSearchPhrase, api: regionResultApi)?
                    .add(results, resortAll: true, removeDuplicates: true)
                self.showRegionResults(regionResultCollection, requestNumber: requestNumber, onPublish: onPublish)
            case .partialLocation:
                break
            default:
                results.append(result)
            }
            return true
        }, cancelledFunc: { [weak self] in
            guard let self else { return true }
            return self.paused || self.cancelPrev
        })

        searchUICore?.search(text, delayedExecution: updateResult, matcher: matcher)

        if !searchMore {
            setResultCollection(nil)
            if !updateResult {
                delegate?.searchRunner(self, didUpdateResults: nil)
            }
        }
    }

    func showApiResults(_ apiResults: [OASearchResult],
                        phrase: OASearchPhrase?,
                        api: NSObject?,
                        hasRegionCollection: Bool,
                        requestNumber: Int,
                        onPublish: PublishCallback?) {
        DispatchQueue.main.async {
            guard !self.paused && !self.cancelPrev && requestNumber == self.searchRequestNumber else { return }
            let append = self.currentResultCollection() != nil
            let apiCollection = self.searchUICore?.createResultCollection(for: phrase, api: api)
            apiCollection?.add(apiResults, resortAll: true, removeDuplicates: true)
            if append {
                self.setResultCollection(self.currentResultCollection()?.combine(with: apiCollection, resort: true, removeDuplicates: true))
            } else {
                self.setResultCollection(apiCollection)
            }
            if !hasRegionCollection, let onPublish {
                onPublish(self.currentResultCollection(), append)
            }
        }
    }

    private func showRegionResults(_ regionResultCollection: OASearchResultCollection?, requestNumber: Int, onPublish: PublishCallback?) {
        DispatchQueue.main.async {
            guard !self.paused && !self.cancelPrev, requestNumber == self.searchRequestNumber, let onPublish else { return }
            if let resultCollection = self.currentResultCollection() {
                onPublish(resultCollection.combine(with: regionResultCollection, resort: true, removeDuplicates: true), true)
            } else {
                onPublish(regionResultCollection, false)
            }
        }
    }
}
