import CarPlay

@objc
protocol CarPlayActionDelegate: NSObjectProtocol {
    func showAlertWith(title: String, completion: (() -> Void)?, presentationFailure: (() -> Void)?)
    func showAlert(title: String, actions: [AlertActionConfig], presentationFailure: (() -> Void)?)
}

final class CarPlaySceneDelegate: UIResponder {
    
    private var carPlayMapController: OACarPlayMapViewController?
    private var carPlayDashboardController: OACarPlayDashboardInterfaceController?
    private var windowToAttach: CPWindow?
    private var carPlayInterfaceController: CPInterfaceController?
    private let listControllers = NSHashTable<OABaseCarPlayListController>.weakObjects()
    private var isForegroundScene = false
    /// Starting with iOS 18.5 (CarPlay simulator), a change in behavior was observed: sceneWillEnterForeground is now called before didConnect, whereas previously it was the other way around. To handle this, a variable isWaitingForConfiguration was introduced.
    private var isWaitingForConfiguration = false
    
    private var ownsCarPlayMap: Bool {
        guard let carPlayMapController else { return false }
        return isForegroundScene && windowToAttach?.rootViewController === carPlayMapController
            && OARootViewController.instance()?.mapPanel.mapViewController.parent === carPlayMapController
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        NSLog("[CarPlay] CarPlaySceneDelegate sceneWillEnterForeground")
        isForegroundScene = true
        configureScene()
    }
    
    func sceneWillResignActive(_ scene: UIScene) {
        NSLog("[CarPlay] CarPlaySceneDelegate sceneWillResignActive")
        NotificationCenter.default.removeObserver(self)
        removeListeners()
        carPlayMapController?.onMapAttached = nil
        CarPlaySceneLifecycleCoordinator.shared.releaseMap(owner: self)
        isForegroundScene = false
    }
    
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let url = URLContexts.first?.url,
              let action = CarPlayDashboardAction(url: url) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.handleDeepLink(action: action)
        }
    }
    
    private func handleDeepLink(action: CarPlayDashboardAction) {
        NSLog("[CarPlay] CarPlaySceneDelegate handling deep link action: \(action.rawValue)")
        
        switch action {
        case .search:
            carPlayDashboardController?.openSearch()
        case .navigation:
            carPlayDashboardController?.openNavigation()
        }
    }
    
    private func configureScene() {
        NotificationCenter.default.removeObserver(self)
        guard let carPlayInterfaceController, let windowToAttach else {
            isWaitingForConfiguration = true
            return
        }
        guard let appDelegate = UIApplication.shared.delegate as? OAAppDelegate else { return }
        appDelegate.initialize()
        
        if case .setupRoot = appDelegate.appLaunchEvent {
            // if CarPlay was open without a connected device
            if appDelegate.rootViewController == nil {
                appDelegate.rootViewController = OARootViewController()
            }
            presentInCarPlay(interfaceController: carPlayInterfaceController, window: windowToAttach)
            CarPlayService.shared.configure()
            if let carPlayMapController, windowToAttach.rootViewController === carPlayMapController {
                carPlayMapController.onMapAttached = { [weak self] in
                    self?.centerOnMyLocationWhenAttached()
                }
                centerOnMyLocationWhenAttached()
            }
        } else {
            // if the scene becomes active (sceneWillEnterForeground) before setting the root view controller
            NotificationCenter.default.addObserver(self, selector: #selector(appInitEventConfigureScene(notification:)), name: NSNotification.Name.OALaunchUpdateState, object: nil)
        }
    }
    
    private func centerOnMyLocationWhenAttached() {
        guard ownsCarPlayMap else { return }
        carPlayMapController?.onMapAttached = nil
        CarPlaySceneLifecycleCoordinator.shared.centerOnMyLocationIfNeeded(owner: self, ownsMap: { [weak self] in
            self?.ownsCarPlayMap == true
        })
    }

    private func presentInCarPlay(interfaceController: CPInterfaceController, window: CPWindow) {
        if OAIAPHelper.sharedInstance().isCarPlayAvailable() {
            var mapVc = OARootViewController.instance()?.mapPanel.mapViewController
            if mapVc == nil {
                mapVc = OAMapViewController()
                OARootViewController.instance()?.mapPanel.setMap(mapVc)
            }
            carPlayMapController = OACarPlayMapViewController(carPlay: window, mapViewController: mapVc)
            carPlayDashboardController = OACarPlayDashboardInterfaceController(interfaceController: interfaceController)
            carPlayDashboardController?.delegate = carPlayMapController
            carPlayMapController?.delegate = carPlayDashboardController
            window.rootViewController = carPlayMapController
            carPlayDashboardController?.present()
            OARootViewController.instance()?.mapPanel.onCarPlayConnected()
        } else {
            let vc = OACarPlayActiveViewController()
            vc.messageText = localizedString("carplay_available_in_sub_plans")
            vc.smallLogo = true
            let purchaseController = OACarPlayPurchaseViewController(carPlay: window, viewController: vc)
            window.rootViewController = purchaseController
            carPlayDashboardController = OACarPlayDashboardInterfaceController(interfaceController: interfaceController)
            carPlayDashboardController?.present()
            if let navigationController = OARootViewController.instance()?.navigationController {
                OAChoosePlanHelper.showChoosePlanScreen(with: OAFeature.carplay(), navController: navigationController)
            }
        }
        addListeners()
    }
    
    private func addListeners() {
        guard let carPlayDashboardController else { return }
        let routingHelper = OARoutingHelper.sharedInstance()
        
        // Register as a route information listener
        if let infoListener = carPlayDashboardController as? OARouteInformationListener {
            routingHelper.add(infoListener)
        }
        
        // Register for route calculation progress callbacks
        if let progressListener = carPlayDashboardController as? OARouteCalculationProgressCallback {
            routingHelper.add(progressListener)
        }
    }
    
    private func removeListeners() {
        guard let carPlayDashboardController else { return }
        let routingHelper = OARoutingHelper.sharedInstance()
        
        // Unregister as a route information listener
        if let infoListener = carPlayDashboardController as? OARouteInformationListener {
            routingHelper.remove(infoListener)
        }
        
        // Unregister route calculation progress callbacks
        if let progressListener = carPlayDashboardController as? OARouteCalculationProgressCallback {
            routingHelper.remove(progressListener)
        }
    }
    
    @objc private func appInitEventConfigureScene(notification: Notification) {
        NSLog("[CarPlay] CarPlaySceneDelegate appInitEventConfigureScene")
        guard let userInfo = notification.userInfo,
              let item = userInfo["event"] as? Int,
              let event = AppLaunchEvent(rawValue: item) else { return }
        if case .setupRoot = event {
            guard isForegroundScene else { return }
            NSLog("[CarPlay] CarPlaySceneDelegate appInitEventConfigureScene success")
            configureScene()
        }
    }
}

extension CarPlaySceneDelegate: CPTemplateApplicationSceneDelegate {
    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController, to window: CPWindow) {
        NSLog("[CarPlay] CarPlaySceneDelegate didConnect")
        CarPlaySceneLifecycleCoordinator.shared.sceneDidConnect(templateApplicationScene)
        
        windowToAttach = window
        carPlayInterfaceController = interfaceController
        interfaceController.delegate = self
        if isWaitingForConfiguration, isForegroundScene {
            isWaitingForConfiguration = false
            configureScene()
        }
    }
    
    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didDisconnect interfaceController: CPInterfaceController, from window: CPWindow) {
        NSLog("[CarPlay] CarPlaySceneDelegate didDisconnect")
        dismissListControllers()
        carPlayMapController?.onMapAttached = nil
        CarPlaySceneLifecycleCoordinator.shared.releaseMap(owner: self)
        interfaceController.delegate = nil
        
        CarPlaySceneLifecycleCoordinator.shared.sceneDidDisconnect(templateApplicationScene)
        CarPlayService.shared.disconnectScene(.app)
        guard let mapPanel = OARootViewController.instance()?.mapPanel else {
            NSLog("[CarPlay] CarPlaySceneDelegate rootViewController mapPanel is nil")
            return
        }
        
        mapPanel.onCarPlayDisconnected { [weak self] in
            guard let self else { return }
            NSLog("[CarPlay] CarPlaySceneDelegate onCarPlayDisconnected")
            carPlayMapController?.detachFromCarPlayWindow()
            carPlayDashboardController = nil
            carPlayMapController?.navigationController?.popViewController(animated: true)
            window.rootViewController = nil
            carPlayMapController = nil
            windowToAttach = nil
            carPlayInterfaceController = nil
        }
    }
}

extension CarPlaySceneDelegate: CPInterfaceControllerDelegate, OACarPlayListLifecycleDelegate {
    func register(_ controller: OABaseCarPlayListController) {
        guard controller.interfaceController === carPlayInterfaceController else { return }
        listControllers.add(controller)
    }

    func templateDidDisappear(_ aTemplate: CPTemplate, animated: Bool) {
        guard let carPlayInterfaceController else { return }
        let templates = carPlayInterfaceController.templates
        for controller in listControllers.allObjects {
            if let listTemplate = controller.listTemplate, templates.contains(listTemplate) {
                continue
            }
            listControllers.remove(controller)
            controller.dismissTemplate()
        }
    }

    @objc func dismissListControllers() {
        let controllers = listControllers.allObjects
        listControllers.removeAllObjects()
        for controller in controllers {
            controller.dismissTemplate()
        }
    }
}

// MARK: - OAWidgetListener

extension CarPlaySceneDelegate: OAWidgetListener {
    func widgetChanged(_ widget: OABaseWidgetView?) {
        if widget is SpeedometerView {
            carPlayMapController?.configureSpeedometer()
        }
    }
    
    func widgetVisibilityChanged(_ widget: OABaseWidgetView, visible: Bool) { }
    
    func widgetClicked(_ widget: OABaseWidgetView) { }
}

extension CarPlaySceneDelegate: CarPlayActionDelegate {
    func showAlertWith(title: String, completion: (() -> Void)? = nil, presentationFailure: (() -> Void)? = nil) {
        guard let carPlayInterfaceController else {
            presentationFailure?()
            return
        }
        
        let okAction = CPAlertAction(title: localizedString("shared_string_ok"), style: .default) { _ in
            carPlayInterfaceController.dismissTemplate(animated: true) { _, _ in
                completion?()
            }
        }
        let alertTemplate = CPAlertTemplate(titleVariants: [title], actions: [okAction])
        
        Task { @MainActor in
            do {
                try await carPlayInterfaceController.presentTemplate(alertTemplate, animated: true)
            } catch {
                presentationFailure?()
            }
        }
    }
    
    func showAlert(title: String, actions: [AlertActionConfig], presentationFailure: (() -> Void)? = nil) {
        guard let carPlayInterfaceController else {
            presentationFailure?()
            return
        }
        
        let cpActions = actions.map { config in
            CPAlertAction(title: config.title, style: config.carPlayAlertStyle) { _ in
                carPlayInterfaceController.dismissTemplate(animated: true) { _, _ in
                    config.handler?()
                }
            }
        }
        
        let alertTemplate = CPAlertTemplate(titleVariants: [title], actions: cpActions)
        
        Task { @MainActor in
            do {
                try await carPlayInterfaceController.presentTemplate(alertTemplate, animated: true)
            } catch {
                presentationFailure?()
            }
        }
    }
}
