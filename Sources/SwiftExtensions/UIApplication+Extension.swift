//
//  UIApplication+Extension.swift
//  OsmAnd Maps
//
//  Created by Oleksandr Panchenko on 28.07.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

extension UIApplication {
    fileprivate enum Constants {
        static let defaultConfiguration = "Default Configuration"
        static let carPlayConfiguration = "CarPlay Configuration"
        static let carPlayDashboardConfiguration = "CarPlay-Dashboard Configuration"
    }
    
    @objc var mainWindow: UIWindow? {
        (mainScene as? UIWindowScene)?.keyWindow
    }
    
    @objc var mainScene: UIScene? {
        let scenes = connectedScenes.filter { $0.session.configuration.name == Constants.defaultConfiguration }
        let activeScenes = scenes.filter { $0.activationState == .foregroundActive }
        // Multiple scenes can be foreground-active, and connectedScenes has no focus order.
        // Prefer the scene that currently hosts the shared root controller over a placeholder window.
        if activeScenes.count > 1,
           let navigationController = (delegate as? OAAppDelegate)?.rootViewController?.navigationController,
           let owner = activeScenes.compactMap({ $0 as? UIWindowScene }).first(where: { scene in
               scene.windows.contains { $0.rootViewController === navigationController }
           }) {
            return owner
        }
        return activeScenes.first
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
    }
}

// MARK: - CarPlay
extension UIApplication {
    
    /// Returns the active CarPlay window, if available.
    ///
    ///   - If the CarPlay Dashboard is active, this returns `carPlayDashboardWindow`.
    ///   - If a standard CarPlay app is active, this returns `carPlayAppWindow`.
    ///   - Returns `nil` if no CarPlay scene is active.
    @objc var carPlayActiveWindow: UIWindow? {
        if isCarPlayDashboardActive {
            return carPlayDashboardWindow
        }
        if isCarPlayAppActive {
            return carPlayAppWindow
        }
        return nil
    }
    
    /// Returns the main CarPlay app window from `CPTemplateApplicationScene`.
    ///
    /// This window can be used to access `safeAreaInsets` and other window-related properties.
    /// Returns `nil` if CarPlay is not active or the scene cannot be found.
    @objc var carPlayAppWindow: CPWindow? {
        connectedScenes
            .compactMap { $0 as? CPTemplateApplicationScene }
            .first?
            .carWindow
    }
    
    /// Returns the CarPlay Dashboard window from `CPTemplateApplicationDashboardScene`.
    ///
    /// This window can be used to access `safeAreaInsets` and other window-related properties.
    /// Returns `nil` if the Dashboard is not active or the scene cannot be found.
    @objc var carPlayDashboardWindow: UIWindow? {
        connectedScenes
            .compactMap { $0 as? CPTemplateApplicationDashboardScene }
            .first?
            .dashboardWindow
    }
    
    /// Returns `true` if the app currently has any CarPlay-related scene connected.
    /// This includes both the main CarPlay app scene and the CarPlay Dashboard scene.
    ///
    /// Does **not** require the scene to be active on screen — only connected.
    @objc var isCarPlayConnected: Bool {
        carPlaySceneState().isConnected
    }
    
    /// Returns `true` if the main CarPlay application scene is currently active (`foregroundActive`).
    ///
    /// This means the app is visible and interactable on the CarPlay display.
    @objc var isCarPlayAppActive: Bool {
        carPlaySceneState().isAppActive
    }
    
    /// Returns `true` if the CarPlay Dashboard scene is currently active (`foregroundActive`).
    ///
    /// This indicates that the Dashboard UI is being shown on the CarPlay display.
    @objc var isCarPlayDashboardActive: Bool {
        carPlaySceneState().isDashboardActive
    }
    
    /// Returns `true` if **any** CarPlay scene (App or Dashboard) is currently active.
    ///
    /// This combines `isCarPlayAppActive` and `isCarPlayDashboardActive`
    /// and can be used to check whether the app is currently displayed on CarPlay
    /// in any form.
    @objc var isAnyCarPlaySceneActive: Bool {
        carPlaySceneState().isAnySceneActive
    }
    
    @objc var carPlaySceneDelegate: CarPlaySceneDelegate? {
        guard let scene = connectedScenes.first(where: { $0.session.configuration.name == Constants.carPlayConfiguration && $0.activationState == .foregroundActive }) else {
            return nil
        }
        return scene.delegate as? CarPlaySceneDelegate
    }

    static func setCarPlayAppConnected(_ connected: Bool) {
        updateCarPlaySceneState { state in
            state.isAppConnected = connected
            if !connected {
                state.isAppActive = false
            }
        }
        if !connected {
            refreshCarPlaySceneStateAsync()
        }
    }

    static func setCarPlayAppActive(_ active: Bool) {
        updateCarPlaySceneState { state in
            state.isAppActive = active
            if active {
                state.isAppConnected = true
            }
        }
        if !active {
            refreshCarPlaySceneStateAsync()
        }
    }

    static func setCarPlayDashboardConnected(_ connected: Bool) {
        updateCarPlaySceneState { state in
            state.isDashboardConnected = connected
            if !connected {
                state.isDashboardActive = false
            }
        }
        if !connected {
            refreshCarPlaySceneStateAsync()
        }
    }

    static func setCarPlayDashboardActive(_ active: Bool) {
        updateCarPlaySceneState { state in
            state.isDashboardActive = active
            if active {
                state.isDashboardConnected = true
            }
        }
        if !active {
            refreshCarPlaySceneStateAsync()
        }
    }

    private static func updateCarPlaySceneState(_ update: (inout CarPlaySceneState) -> Void) {
        carPlaySceneStateLock.lock()
        update(&cachedCarPlaySceneState)
        carPlaySceneStateLock.unlock()
    }

    private static func refreshCarPlaySceneStateAsync() {
        DispatchQueue.main.async {
            _ = UIApplication.shared.carPlaySceneState()
        }
    }

    private func carPlaySceneState() -> CarPlaySceneState {
        if Thread.isMainThread {
            var state = CarPlaySceneState()
            for scene in connectedScenes {
                let name = scene.session.configuration.name
                if name == Constants.carPlayConfiguration {
                    state.isAppConnected = true
                    if scene.activationState == .foregroundActive {
                        state.isAppActive = true
                    }
                } else if name == Constants.carPlayDashboardConfiguration {
                    state.isDashboardConnected = true
                    if scene.activationState == .foregroundActive {
                        state.isDashboardActive = true
                    }
                }
            }
            carPlaySceneStateLock.lock()
            cachedCarPlaySceneState = state
            carPlaySceneStateLock.unlock()
            return state
        }
        carPlaySceneStateLock.lock()
        defer { carPlaySceneStateLock.unlock() }
        return cachedCarPlaySceneState
    }
}

private struct CarPlaySceneState {
    var isAppConnected = false
    var isDashboardConnected = false
    var isAppActive = false
    var isDashboardActive = false

    var isConnected: Bool { isAppConnected || isDashboardConnected }
    var isAnySceneActive: Bool { isAppActive || isDashboardActive }
}

private let carPlaySceneStateLock = NSLock()
private var cachedCarPlaySceneState = CarPlaySceneState()

// MARK: - Scheme URL
extension UIApplication {
    @discardableResult
    @objc func openWunderLINQ() -> Bool {
        guard let url = URL(string: "wunderlinq://datagrid"), UIApplication.shared.canOpenURL(url) else {
            return false
        }
        UIApplication.shared.open(url)
        return true
    }
}
