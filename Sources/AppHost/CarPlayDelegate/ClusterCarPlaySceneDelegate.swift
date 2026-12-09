import CarPlay

/**
 * Shows OsmAnd's own map on the instrument cluster of cars that ask CarPlay navigation apps for one.
 */
final class ClusterCarPlaySceneDelegate: UIResponder {

    // CPInstrumentClusterController, available from iOS 15.4
    private var clusterController: AnyObject?
    private var mapVC: OACarPlayClusterMapViewController?
    private var window: UIWindow?
    private var isForegroundScene = false

    func sceneWillEnterForeground(_ scene: UIScene) {
        NSLog("[CarPlay] ClusterCarPlaySceneDelegate sceneWillEnterForeground")
        isForegroundScene = true
        configureScene()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        NSLog("[CarPlay] ClusterCarPlaySceneDelegate sceneDidEnterBackground")
        isForegroundScene = false
    }

    private func configureScene() {
        NotificationCenter.default.removeObserver(self)
        guard let window, mapVC == nil else { return }
        guard let appDelegate = UIApplication.shared.delegate as? OAAppDelegate else { return }
        appDelegate.initialize()

        guard case .setupRoot = appDelegate.appLaunchEvent, OARootViewController.instance()?.mapPanel.mapViewController != nil else {
            // The main map, whose data the cluster draws, is not set up yet
            NotificationCenter.default.addObserver(self, selector: #selector(appInitEventConfigureScene(notification:)), name: NSNotification.Name.OALaunchUpdateState, object: nil)
            return
        }
        let mapVC = OACarPlayClusterMapViewController(screenScale: window.screen.scale)
        window.rootViewController = mapVC
        self.mapVC = mapVC
    }

    private func releaseMap() {
        NotificationCenter.default.removeObserver(self)
        mapVC?.detach()
        mapVC = nil
        window?.rootViewController = nil
        window = nil
    }

    @objc private func appInitEventConfigureScene(notification: Notification) {
        guard let userInfo = notification.userInfo,
              let item = userInfo["event"] as? Int,
              let event = AppLaunchEvent(rawValue: item),
              case .setupRoot = event,
              isForegroundScene else { return }
        NSLog("[CarPlay] ClusterCarPlaySceneDelegate appInitEventConfigureScene")
        configureScene()
    }
}

@available(iOS 15.4, *)
extension ClusterCarPlaySceneDelegate: CPTemplateApplicationInstrumentClusterSceneDelegate {

    func templateApplicationInstrumentClusterScene(_ templateApplicationInstrumentClusterScene: CPTemplateApplicationInstrumentClusterScene,
                                                   didConnect instrumentClusterController: CPInstrumentClusterController) {
        NSLog("[CarPlay] ClusterCarPlaySceneDelegate didConnect")
        clusterController = instrumentClusterController
        instrumentClusterController.delegate = self
    }

    func templateApplicationInstrumentClusterScene(_ templateApplicationInstrumentClusterScene: CPTemplateApplicationInstrumentClusterScene,
                                                   didDisconnect instrumentClusterController: CPInstrumentClusterController) {
        NSLog("[CarPlay] ClusterCarPlaySceneDelegate didDisconnect")
        releaseMap()
        clusterController = nil
    }
}

@available(iOS 15.4, *)
extension ClusterCarPlaySceneDelegate: CPInstrumentClusterControllerDelegate {

    func instrumentClusterControllerDidConnect(_ instrumentClusterWindow: UIWindow) {
        NSLog("[CarPlay] Cluster window connected \(instrumentClusterWindow.bounds) scale \(instrumentClusterWindow.screen.scale)")
        window = instrumentClusterWindow
        configureScene()
    }

    func instrumentClusterControllerDidDisconnectWindow(_ instrumentClusterWindow: UIWindow) {
        NSLog("[CarPlay] Cluster window disconnected")
        releaseMap()
    }

    func instrumentClusterControllerDidZoom(in instrumentClusterController: CPInstrumentClusterController) {
        NSLog("[CarPlay] Cluster zoom in")
        mapVC?.zoomIn()
    }

    func instrumentClusterControllerDidZoomOut(_ instrumentClusterController: CPInstrumentClusterController) {
        NSLog("[CarPlay] Cluster zoom out")
        mapVC?.zoomOut()
    }

    func instrumentClusterController(_ instrumentClusterController: CPInstrumentClusterController, didChangeCompassSetting compassSetting: CPInstrumentClusterSetting) {
        NSLog("[CarPlay] Cluster compass setting \(compassSetting.rawValue)")
    }

    func instrumentClusterController(_ instrumentClusterController: CPInstrumentClusterController, didChangeSpeedLimitSetting speedLimitSetting: CPInstrumentClusterSetting) {
        NSLog("[CarPlay] Cluster speed limit setting \(speedLimitSetting.rawValue)")
    }
}