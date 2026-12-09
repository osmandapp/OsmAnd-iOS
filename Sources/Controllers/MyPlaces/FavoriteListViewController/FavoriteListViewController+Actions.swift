//
//  FavoriteListViewController+Actions.swift
//  OsmAnd Maps
//
//  Created by Dmitry Svetlichny on 04.06.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import CoreLocation
import UniformTypeIdentifiers

extension FavoriteListViewController {
    func openFavoriteGroupAppearance(_ groupName: String) {
        guard let viewController = FavoriteGroupEditorViewController(group: OAFavoritesHelperBridge.shared().pointsGroup(forGroupName: groupName)) else { return }
        favoriteGroupAppearanceGroupName = groupName
        favoriteGroupAppearanceEditor = viewController
        viewController.delegate = self
        navigationController?.pushViewController(viewController, animated: true)
    }

    func openFavoriteItemsMove(_ favoriteItems: [Any]) {
        guard !favoriteItems.isEmpty, let navigationController else {
            return
        }
        let viewController = SelectFavoriteGroupViewController(selectedGroupName: parentGroupName,
                                                               favoriteGroupNames: OAFavoritesHelperBridge.shared().favoriteGroupNames(forMovingFavoriteItems: favoriteItems))
        favoriteItemsToMove = favoriteItems
        viewController.delegate = self
        navigationController.present(UINavigationController(rootViewController: viewController), animated: true)
    }

    func openFavoriteGroupAddToTrack(_ groupName: String) {
        guard OAFavoritesHelperBridge.shared().canUseGroup(withName: groupName), let navigationController, let viewController = OAOpenAddTrackViewController(screenType: .addToATrack) else { return }
        addToTrackGroupName = groupName
        addToTrackFavoriteItems = nil
        viewController.delegate = self
        navigationController.present(UINavigationController(rootViewController: viewController), animated: true)
    }

    func openFavoriteItemsAddToTrack(_ favoriteItems: [Any]) {
        guard !favoriteItems.isEmpty, let navigationController, let viewController = OAOpenAddTrackViewController(screenType: .addToATrack) else { return }
        addToTrackFavoriteItems = favoriteItems
        addToTrackGroupName = nil
        viewController.delegate = self
        navigationController.present(UINavigationController(rootViewController: viewController), animated: true)
    }

    func favoritePointRows(forGroupName groupName: String) -> [FavoritePointRow] {
        let sortMode = isSearchResultsMode ? searchFavoriteSortMode() : favoriteSortMode(entryId: groupName)
        let favorites = favoritePointRows(OAFavoritesHelperBridge.shared().favoritePoints(forGroupName: groupName), sortMode: sortMode)
        return FavoriteSortModeHelper.sortFavoritePointsWithMode(favorites, mode: sortMode)
    }

    func favoritePointRows(inFolder fullPath: String) -> [FavoritePointRow] {
        let groups: [OAFavoriteFolderBridgeItem]
        if let folder = FavoriteFolderProvider.shared.favoriteFolder(fullPath), folder.isRoot {
            groups = folder.group.map { [$0] } ?? []
        } else {
            groups = FavoriteFolderProvider.shared.favoriteGroupsInSubtree(fullPath)
        }
        let points = groups.flatMap { OAFavoritesHelperBridge.shared().favoritePoints(forGroupName: $0.groupName) }
        return favoritePointRows(points)
    }

    func makeActionsMenu() -> UIMenu {
        let selectAction = UIAction(title: localizedString("shared_string_select"), image: .icCustomSelectOutlined) { [weak self] _ in
            self?.selectButtonPressed()
        }
        let addFolderAction = UIAction(title: localizedString("add_new_folder"), image: .icCustomFolderAddOutlined) { [weak self] _ in
            self?.openNewFavoriteGroupEditor()
        }
        let importAction = UIAction(title: localizedString("shared_string_import"), image: .icCustomImportOutlined) { [weak self] _ in
            self?.openPickerToImport()
        }

        let selectSection = UIMenu(title: "", options: .displayInline, children: [selectAction])
        let addFolderSection = UIMenu(title: "", options: .displayInline, children: [addFolderAction])
        let importSection = UIMenu(title: "", options: .displayInline, children: [importAction])
        return UIMenu(title: "", children: [selectSection, addFolderSection, importSection])
    }

    func setEditing(_ isEditing: Bool) {
        let shouldHideSearch = isEditing && isSearchActive
        let shouldResetSearchSelection = !isEditing && isSelectionModeInSearch
        if shouldHideSearch {
            isSearchActive = false
            isSelectionModeInSearch = true
        }

        if !isEditing {
            collectionView.indexPathsForSelectedItems?.forEach { collectionView.deselectItem(at: $0, animated: false) }
            isSelectionModeInSearch = false
            isSearchActive = false
            searchText = ""
            selectionManager.deselectAll()
        } else {
            selectionManager = SelectionManager(allItems: selectableItems())
        }

        collectionView.isEditing = isEditing
        if shouldHideSearch {
            hideSearchController()
        } else if shouldResetSearchSelection {
            clearSearchControllerText()
            applySnapshot(animatingDifferences: false)
        }

        configureToolbar()
        navigationController?.setToolbarHidden(!isEditing, animated: true)
        myPlacesDelegate?.updateEditMode(isEditing)
        configureNavigation()
    }

    func showRenameAlert(for folder: FavoriteFolderRow) {
        let alert = UIAlertController(title: localizedString("shared_string_rename"), message: localizedString("enter_new_name"), preferredStyle: .alert)
        let applyAction = UIAlertAction(title: localizedString("shared_string_apply"), style: .default) { [weak self, weak alert] _ in
            guard let self, let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
            guard FavoriteFolderPath.shared.isValidSegment(segment: text) else {
                OAUtilities.showToast(String(format: localizedString("favorite_folder_invalid_name"), FavoriteFolderPath.shared.SUBFOLDER_PLACEHOLDER), details: nil, duration: 4, in: self.view)
                return
            }
            let oldGroupName = folder.fullPath
            let newGroupName = FavoriteFolderPath.shared.join(segments: FavoriteFolderPath.shared.split(fullPath: FavoriteFolderPath.shared.parentPath(fullPath: oldGroupName)) + [text])
            guard oldGroupName != newGroupName else { return }
            guard OAFavoritesHelperBridge.shared().renameFavoriteGroup(oldGroupName, newName: newGroupName) else {
                self.showErrorAlert(localizedString("folder_already_exsists"))
                return
            }

            self.renameFavoriteSortModeKeys(from: oldGroupName, to: newGroupName)
            self.applySnapshot(animatingDifferences: true)
        }

        alert.addAction(applyAction)
        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        alert.addTextField { textField in
            textField.placeholder = localizedString("enter_new_name")
            textField.text = folder.title
        }

        alert.preferredAction = applyAction
        present(alert, animated: true)
    }

    func showDeleteAlert(for folder: FavoriteFolderRow) {
        let title = deleteConfirmationTitle(for: [folder.fullPath])
        let message = deleteConfirmationMessage(for: [folder.fullPath])
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: localizedString("shared_string_delete"), style: .destructive) { [weak self] _ in
            guard OAFavoritesHelperBridge.shared().deleteFavoriteGroup(folder.fullPath) else { return }
            self?.clearFavoriteSortModes(forGroupNames: [folder.fullPath])
            self?.applySnapshot(animatingDifferences: true)
        })

        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        present(alert, animated: true)
    }

    func showFavoriteDeleteAlert(for favorite: FavoritePointRow) {
        let title = String(format: localizedString("delete_favorite_confirmation_title"), favorite.title)
        let alert = UIAlertController(title: title, message: localizedString("favorites_delete_confirmation_message"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: localizedString("shared_string_delete"), style: .destructive) { [weak self] _ in
            guard OAFavoritesHelperBridge.shared().deleteFavoritePoint(favorite.bridgeItem) else { return }
            self?.applySnapshot(animatingDifferences: true)
        })

        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        present(alert, animated: true)
    }

    func shareFavoritePoint(_ point: OAFavoritePointBridgeItem, sourceView: UIView) {
        pointToShare = point
        let items = favoritePointShareItems(for: point)
        guard !items.isEmpty else {
            pointToShare = nil
            return
        }
        showActivity(items,
                     applicationActivities: favoritePointShareActivities(),
                     excludedActivityTypes: nil,
                     sourceView: sourceView,
                     barButtonItem: nil) { [weak self] in
            self?.pointToShare = nil
        }
    }
    
    func selectedFavoritePointsCount(for selectedItems: [Any]) -> Int {
        let folderPointsCount = selectedItems.compactMap { $0 as? String }.reduce(0) { result, fullPath in
            guard let folder = FavoriteFolderProvider.shared.favoriteFolder(fullPath) else { return result }
            return result + (folder.isRoot ? folder.exactPointsCount : folder.subtreePointsCount)
        }

        let pointsCount = selectedItems.filter { $0 is OAFavoritePointBridgeItem }.count
        return folderPointsCount + pointsCount
    }

    func bridgeItems(for indexPaths: [IndexPath]) -> [Any] {
        indexPaths.compactMap { indexPath in
            guard let item = dataSource.itemIdentifier(for: indexPath) else { return nil }
            switch item {
            case .folder(let folder):
                return folder.fullPath
            case .favorite(let favorite):
                return favorite.bridgeItem
            default:
                return nil
            }
        }
    }

    func bridgeItems(for selectionItems: Set<FavoriteSelectionItem>) -> [Any] {
        guard !selectionItems.isEmpty else { return [] }
        var bridgeItems: [Any] = []
        for section in dataSource.snapshot().sectionIdentifiers {
            for item in dataSource.snapshot(for: section).items {
                guard let selectionItem = item.selectionItem, selectionItems.contains(selectionItem) else {
                    continue
                }

                switch item {
                case .folder(let folder):
                    bridgeItems.append(folder.fullPath)
                case .favorite(let favorite):
                    bridgeItems.append(favorite.bridgeItem)
                default:
                    break
                }
            }
        }

        return bridgeItems
    }

    func openFavoriteItemsAppearance() {
        guard !selectionManager.selectedItems.isEmpty else {
            let alert = UIAlertController(title: "", message: localizedString("fav_select"), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: localizedString("shared_string_ok"), style: .default))
            present(alert, animated: true)
            return
        }

        guard let navigationController else { return }
        var identifiers = Set<String>()
        let points = bridgeItems(for: selectionManager.selectedItems).flatMap { item -> [OAFavoritePointBridgeItem] in
            if let point = item as? OAFavoritePointBridgeItem { return [point] }
            if let folderPath = item as? String {
                return favoritePointRows(inFolder: folderPath).map { $0.bridgeItem }
            }
            return []
        }.filter { identifiers.insert($0.identifier).inserted }
        guard !points.isEmpty else { return }
        let controller = FavoritesChangeAppearanceViewController(points: points)
        controller.onApply = { color, iconName, backgroundIconName in
            OAFavoritesHelperBridge.shared().changeFavoritePoints(points, color: color, iconName: iconName, backgroundIconName: backgroundIconName)
        }
        controller.onClose = { [weak self] in
            guard let self else { return }
            self.setEditing(false)
            self.applySnapshot(animatingDifferences: true)
        }
        
        let modalNavigationController = UINavigationController(rootViewController: controller)
        modalNavigationController.modalPresentationStyle = .fullScreen
        navigationController.present(modalNavigationController, animated: true)
    }
    
    func updateSelection(at indexPath: IndexPath) {
        guard let selectionItem = dataSource.itemIdentifier(for: indexPath)?.selectionItem else { return }
        selectionManager.toggle(selectionItem)
    }

    func updateVisibleSelectionState(at indexPath: IndexPath) {
        guard collectionView.isEditing,
              let selectionItem = dataSource.itemIdentifier(for: indexPath)?.selectionItem else {
            return
        }

        let isSelected = selectionManager.selectedItems.contains(selectionItem)
        if isSelected {
            collectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
        } else {
            collectionView.deselectItem(at: indexPath, animated: false)
        }
    }

    func showSearchController() {
        if isRootFolder {
            myPlacesDelegate?.updateSearchEnabling(true)
        } else {
            if #available(iOS 26.0, *) {
                navigationItem.preferredSearchBarPlacement = .stacked
            }

            navigationItem.searchController = subfolderSearchController
            subfolderSearchController.isActive = true
        }
    }

    func hideSearchController() {
        cachedSearchFavoriteItems = nil
        if isRootFolder {
            let searchController = navigationController?.navigationBar.topItem?.searchController
            searchController?.isActive = false
            if isSelectionModeInSearch {
                searchController?.searchBar.text = ""
            }
            myPlacesDelegate?.updateSearchEnabling(false)
        } else {
            subfolderSearchController.isActive = false
            if isSelectionModeInSearch {
                subfolderSearchController.searchBar.text = ""
            }
            navigationItem.searchController = nil
        }
    }

    @objc func selectButtonPressed() {
        setEditing(true)
    }

    @objc func searchButtonPressed(_ sender: Any) {
        lastAppliedSearchState = nil
        cachedSearchFavoriteItems = nil
        isSearchActive = true
        showSearchController()
        configureNavigationButtons()
        configureToolbar()
        navigationController?.setToolbarHidden(shouldHideSearchToolbar(), animated: true)
    }

    @objc func searchSelectButtonPressed() {
        isCancellingSearch = true
        selectButtonPressed()
        isCancellingSearch = false
    }

    @objc func cancelButtonPressed() {
        setEditing(false)
    }

    @objc func selectAllButtonPressed() {
        if selectionManager.areAllSelected {
            selectionManager.deselectAll()
        } else {
            selectionManager.selectAll()
        }

        collectionView.reloadData()
        updateSelectionUI()
    }

    @objc func favoriteDataDidChange() {
        DispatchQueue.main.async { [weak self] in
            self?.cachedSearchFavoriteItems = nil
            self?.applySnapshot(animatingDifferences: true)
        }
    }

    @objc func productPurchased() {
        DispatchQueue.main.async { [weak self] in
            self?.applySnapshot(animatingDifferences: true)
        }
    }

    @objc func shareButtonClicked(_ sender: UIBarButtonItem) {
        shareItems(from: sender)
    }

    @objc func moveButtonClicked(_ sender: Any) {
        let selectedBridgeItems = bridgeItems(for: selectionManager.selectedItems)
        guard !selectedBridgeItems.isEmpty else {
            let alert = UIAlertController(title: "", message: localizedString("fav_select"), preferredStyle: .alert)
            let defaultAction = UIAlertAction(title: localizedString("shared_string_ok"), style: .default)
            alert.addAction(defaultAction)
            present(alert, animated: true)
            return
        }

        openFavoriteItemsMove(selectedBridgeItems)
    }

    @objc func deleteButtonClicked(_ sender: Any) {
        let selectedBridgeItems = bridgeItems(for: selectionManager.selectedItems)
        if selectedBridgeItems.isEmpty {
            let alert = UIAlertController(title: nil, message: localizedString("fav_select_remove"), preferredStyle: .alert)
            let defaultAction = UIAlertAction(title: localizedString("ok"), style: .default)
            alert.addAction(defaultAction)
            present(alert, animated: true)
            return
        }

        let title = deleteConfirmationTitle(for: selectedBridgeItems)
        let message = deleteConfirmationMessage(for: selectedBridgeItems)

        let alert = UIAlertController(
            title: title,
            message: message,
            preferredStyle: .alert
        )

        let deleteButton = UIAlertAction(
            title: localizedString("shared_string_delete"),
            style: .destructive
        ) { [weak self] _ in
            self?.removeSelectedFavoriteItems(selectedBridgeItems)
        }

        let cancelButton = UIAlertAction(
            title: localizedString("shared_string_cancel"),
            style: .cancel,
            handler: nil
        )

        alert.addAction(deleteButton)
        alert.addAction(cancelButton)

        present(alert, animated: true, completion: nil)
    }

    @objc func importButtonClicked(_ sender: Any) {
        openPickerToImport()
    }

    @objc func clearSearchButtonClicked(_ sender: Any) {
        searchText = ""
        clearSearchControllerText()
        configureToolbar()
        navigationController?.setToolbarHidden(shouldHideSearchToolbar(), animated: true)
        applySnapshot(animatingDifferences: false)
    }
    
    @objc func updateDistanceAndDirection() {
        updateDistanceAndDirection(false)
    }

    private func selectableItems() -> [FavoriteSelectionItem] {
        dataSource.snapshot().sectionIdentifiers.flatMap { section in
            dataSource.snapshot(for: section).items.compactMap(\.selectionItem)
        }
    }
    
    private func openNewFavoriteGroupEditor() {
        guard let navigationController, let viewController = FavoriteGroupEditorViewController(new: ()) else { return }
        viewController.parentGroupName = parentGroupName
        viewController.delegate = self
        let modalNavigationController = UINavigationController(rootViewController: viewController)
        navigationController.present(modalNavigationController, animated: true)
    }

    private func showErrorAlert(_ text: String) {
        let alert = UIAlertController(title: text, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: localizedString("shared_string_ok"), style: .cancel))
        present(alert, animated: true)
    }
    
    private func favoritePointShareItems(for point: OAFavoritePointBridgeItem) -> [Any] {
        var items: [Any] = []
        let sharingText = NSMutableString()
        appendFavoritePointShareLine(point.title, to: sharingText)
        appendFavoritePointShareLine(point.displayGroupName, to: sharingText)
        appendFavoritePointShareLine(point.itemDescription, to: sharingText)
        appendFavoritePointCoordinatesAndURL(to: sharingText, point: point)
        if let url = URL(string: OAFavoritesHelperBridge.shared().sharePoiURLString(forFavoritePoint: point)) {
            items.append(ShareLinkItem(url: url, title: point.title, icon: point.icon()))
        }
        if sharingText.length > 0 {
            items.append(sharingText)
        }
        return items
    }

    private func appendFavoritePointShareLine(_ line: String?, to sharingText: NSMutableString) {
        guard let line, !line.isEmpty else { return }
        if sharingText.length > 0 {
            sharingText.append("\n")
        }
        sharingText.append(line)
    }
    
    private func appendFavoritePointCoordinatesAndURL(to sharingText: NSMutableString, point: OAFavoritePointBridgeItem) {
        let geoURLString = OAFavoritesHelperBridge.shared().geoURLString(forFavoritePoint: point)
        if !geoURLString.isEmpty {
            sharingText.append("\n\(localizedString("shared_string_location")): \(geoURLString)")
        }

        let shareURLString = OAFavoritesHelperBridge.shared().sharePoiURLString(forFavoritePoint: point)
        if !shareURLString.isEmpty {
            sharingText.append("\n\(shareURLString)")
        }
    }

    private func favoritePointShareActivities() -> [UIActivity] {
        let activities: [OAShareMenuActivityType] = [.clipboard, .copyAddress, .copyPOIName, .copyCoordinates, .geo]
        return activities.compactMap { type in
            let activity = OAShareMenuActivity(type: type)
            activity?.delegate = self
            return activity
        }
    }
    
    private func shareItems(from barButtonItem: UIBarButtonItem) {
        let selectedBridgeItems = bridgeItems(for: selectionManager.selectedItems)
        guard !selectedBridgeItems.isEmpty else {
            let alert = UIAlertController(
                title: "",
                message: localizedString("fav_export_select"),
                preferredStyle: .alert
            )

            let defaultAction = UIAlertAction(
                title: localizedString("shared_string_ok"),
                style: .default,
                handler: nil
            )

            alert.addAction(defaultAction)
            present(alert, animated: true, completion: nil)
            return
        }

        guard let favoritesUrl = OAFavoritesHelperBridge.shared().shareFavoriteItems(selectedBridgeItems) else { return }
        showActivity(
            [favoritesUrl],
            sourceView: collectionView,
            barButtonItem: barButtonItem,
            completionHandler: { [weak self] completed in
                try? FileManager.default.removeItem(at: favoritesUrl)
                if completed {
                    self?.setEditing(false)
                    self?.applySnapshot()
                }
            }
        )
    }

    private func removeSelectedFavoriteItems(_ items: [Any]) {
        let groupNames = items.compactMap { $0 as? String }
        if OAFavoritesHelperBridge.shared().deleteFavoriteItems(items) {
            clearFavoriteSortModes(forGroupNames: groupNames)
        }

        setEditing(false)
        applySnapshot(animatingDifferences: true)
    }
    
    private func deleteConfirmationTitle(for selectedItems: [Any]) -> String {
        let foldersCount = selectedItems.filter { $0 is String }.count
        let pointsCount = selectedItems.filter { $0 is OAFavoritePointBridgeItem }.count
        let itemsCount = foldersCount + pointsCount
        guard itemsCount > 0 else { return localizedString("shared_string_delete") }

        if foldersCount > 0 && pointsCount == 0 {
            return String.localizedStringWithFormat(NSLocalizedString("folders_delete_confirmation_title", comment: ""), foldersCount, NumberFormatter.localizedCount(foldersCount))
        } else if pointsCount > 0 && foldersCount == 0 {
            return String.localizedStringWithFormat(NSLocalizedString("favorites_delete_confirmation_title", comment: ""), pointsCount, NumberFormatter.localizedCount(pointsCount))
        } else {
            return String.localizedStringWithFormat(NSLocalizedString("items_delete_confirmation_title", comment: ""), itemsCount, NumberFormatter.localizedCount(itemsCount))
        }
    }

    private func deleteConfirmationMessage(for selectedItems: [Any]) -> String {
        let folders = selectedItems.compactMap { $0 as? String }
        let points = selectedItems.compactMap { $0 as? OAFavoritePointBridgeItem }
        if folders.isEmpty {
            return localizedString("favorites_delete_confirmation_message")
        }

        let folderPointsCount = folders.reduce(0) { result, fullPath in
            guard let folder = FavoriteFolderProvider.shared.favoriteFolder(fullPath) else { return result }
            return result + (folder.isRoot ? folder.exactPointsCount : folder.subtreePointsCount)
        }
        let pointsCount = folderPointsCount + points.count
        return String.localizedStringWithFormat(NSLocalizedString("folders_favorites_delete_message", comment: ""), folders.count, NumberFormatter.localizedCount(folders.count), pointsCount, NumberFormatter.localizedCount(pointsCount))
    }
    
    private func openPickerToImport() {
        let gpxType = UTType(importedAs: "com.topografix.gpx", conformingTo: .xml)
        let documentPicker = UIDocumentPickerViewController(forOpeningContentTypes: [gpxType], asCopy: true)
        documentPicker.allowsMultipleSelection = false
        documentPicker.delegate = self
        present(documentPicker, animated: true)
    }
}
