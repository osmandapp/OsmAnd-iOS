//
//  ScreenOrientationHelper.swift
//  OsmAnd Maps
//
//  Created by Skalii on 30.10.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

import Foundation

@objc(OAScreenOrientationHelper)
@objcMembers
class ScreenOrientationHelper: NSObject {
    static let sharedInstance: ScreenOrientationHelper = ScreenOrientationHelper()
    static let screenOrientationChangedKey: String = "screenOrientationChangedKey"
    static let unfoldedScreenChangedKey: String = "unfoldedScreenChangedKey"
    
    private let settings = OAAppSettings.sharedManager()
    
    private weak var hingeWindow: UIWindow?
    private var cachedUserInterfaceOrientationMask: UIInterfaceOrientationMask = .all
    private var cachedCurrentInterfaceOrientation: UIInterfaceOrientation = .portrait
    private var applicationModeChangedObserver: OAAutoObserverProxy?
    private var hingeInteraction: UIInteraction?
    private var cachedIsUnfoldedScreen = false
    
    // MARK: Initialization
    
    override init() {
        super.init()
        updateCachedUserInterfaceOrientationMask()
        updateCachedCurrentInterfaceOrientation()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(onProfileSettingDidChange),
                                               name: NSNotification.Name(kNotificationSetProfileSetting),
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(onDeviceOrientationDidChange),
                                               name: UIDevice.orientationDidChangeNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(onSceneDidActivate),
                                               name: UIScene.didActivateNotification,
                                               object: nil)

        let app: OsmAndAppProtocol = OsmAndApp.swiftInstance()
        let applicationModeChangedSelector = #selector(onApplicationModeChanged as () -> Void)
        applicationModeChangedObserver = OAAutoObserverProxy(self, withHandler: applicationModeChangedSelector, andObserve: app.applicationModeChangedObservable)
    }
    
    deinit {
        applicationModeChangedObserver?.detach()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: Settings

    func isPortrait() -> Bool {
        cachedCurrentInterfaceOrientation.isPortrait
    }
    
    func isLandscape() -> Bool {
        cachedCurrentInterfaceOrientation.isLandscape
    }

    func isUnfoldedScreen() -> Bool {
        guard let windowScene = hingeWindow?.windowScene else { return false }
        // A bottom sheet can become the key window without changing the HUD's scene.
        return windowScene === UIApplication.shared.mainScene && cachedIsUnfoldedScreen
    }

    func isUnfoldedScreenHeldSideways() -> Bool {
        // On iPhone Duo, device orientation and the unfolded interface can have different axes.
        // Use the observed window's scene orientation to match the holding position shown in the previews.
        hingeWindow?.windowScene?.interfaceOrientation.isLandscape ?? false
    }

    func isLandscapeForWidgetLayout() -> Bool {
        // Widget geometry follows the visible screen, not the selected Portrait/Landscape configuration.
        if isUnfoldedScreen() {
            return isUnfoldedScreenHeldSideways()
        }
        let orientationMask = getUserInterfaceOrientationMask()
        if orientationMask == .portrait {
            return false
        } else if orientationMask == .landscape {
            return true
        }
        // After unlocking, use the restored scene without overwriting the heading/AR orientation cache.
        if let orientation = (UIApplication.shared.mainScene as? UIWindowScene)?.interfaceOrientation,
           orientation.isPortrait || orientation.isLandscape {
            return orientation.isLandscape
        }
        return isLandscape()
    }
    
    func getUserInterfaceOrientationMask() -> UIInterfaceOrientationMask {
        cachedUserInterfaceOrientationMask
    }
    
    func getCurrentInterfaceOrientation() -> UIInterfaceOrientation {
        cachedCurrentInterfaceOrientation
    }

    // MARK: Updates

    func observeUnfoldedScreen(in window: UIWindow) {
        guard OAUtilities.isPhoneDuo(), #available(iOS 27.1, *), hingeWindow !== window else {
            return
        }
        let previousWindow = hingeWindow
        hingeWindow = window
        if let hingeInteraction {
            previousWindow?.removeInteraction(hingeInteraction)
        }
        // Keep the last reported state until the new interaction delivers its actual state.
        let interaction = UIHingeInteraction { [weak self] interaction, update in
            guard let self, let window = self.hingeWindow, interaction.view === window else { return }
            // Select a widget set from the discrete state, not the hinge angle or
            // the window's intersection with the fold (which changes in Split View).
            let isUnfolded = update.hinge?.status == .fullyOpen || update.hinge?.status == .partiallyOpen
            self.updateUnfoldedScreen(isUnfolded)
        }
        hingeInteraction = interaction
        window.addInteraction(interaction)
    }

    func updateSettings() {
        updateCachedUserInterfaceOrientationMask()
        updateDeviceOrientation()
    }
    
    private func updateUnfoldedScreen(_ isUnfolded: Bool) {
        guard cachedIsUnfoldedScreen != isUnfolded else { return }
        cachedIsUnfoldedScreen = isUnfolded
        NotificationCenter.default.post(name: NSNotification.Name(Self.unfoldedScreenChangedKey), object: nil)
    }

    private func updateDeviceOrientation() {
        updateCachedCurrentInterfaceOrientation()
        NotificationCenter.default.post(name: NSNotification.Name(Self.screenOrientationChangedKey), object: nil)
    }

    private func updateCachedUserInterfaceOrientationMask() {
        let mapScreenOrientation: Int32 = settings.mapScreenOrientation.get()
        cachedUserInterfaceOrientationMask =
            mapScreenOrientation == EOAScreenOrientation.portrait.rawValue ? .portrait
            : mapScreenOrientation == EOAScreenOrientation.landscape.rawValue ? .landscape
            : .all
    }
    
    private func updateCachedCurrentInterfaceOrientation() {
        let userOrientation: UIInterfaceOrientationMask = getUserInterfaceOrientationMask()
        let systemOrientation: UIInterfaceOrientation = (UIApplication.shared.delegate as? OAAppDelegate)?.interfaceOrientation ?? .unknown
        if userOrientation != .all {
            if userOrientation == .landscape {
                cachedCurrentInterfaceOrientation = systemOrientation.isLandscape ? systemOrientation : .landscapeLeft
                return
            } else if userOrientation == .portrait {
                cachedCurrentInterfaceOrientation = systemOrientation.isPortrait ? systemOrientation : .portrait
                return
            }
        }

        let deviceOrientation: UIDeviceOrientation = UIDevice.current.orientation
        switch deviceOrientation {
        case .portraitUpsideDown:
            cachedCurrentInterfaceOrientation = .portraitUpsideDown
        case .landscapeLeft:
            cachedCurrentInterfaceOrientation = .landscapeLeft
        case .landscapeRight:
            cachedCurrentInterfaceOrientation = .landscapeRight
        case .portrait:
            cachedCurrentInterfaceOrientation = .portrait
        case .faceUp, .faceDown:
            return
        default:
            return
        }
    }
    
    // MARK: Selectors

    @objc private func onApplicationModeChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.updateSettings()
        }
    }

    @objc private func onProfileSettingDidChange(notification: Notification) {
        let preferenceKeys = notification.userInfo?[kPreferenceKeysUserInfoKey] as? Set<String>
        if let preferenceKeys, preferenceKeys.contains(settings.mapScreenOrientation.key) {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.updateCachedUserInterfaceOrientationMask()
                self.updateDeviceOrientation()
            }
        }
    }

    @objc private func onDeviceOrientationDidChange() {
        updateDeviceOrientation()
    }

    @objc private func onSceneDidActivate(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene,
              scene === UIApplication.shared.mainScene else { return }
        updateDeviceOrientation()
    }
}
