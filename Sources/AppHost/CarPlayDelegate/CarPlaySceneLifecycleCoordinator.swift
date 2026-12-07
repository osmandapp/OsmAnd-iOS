import CarPlay

final class CarPlaySceneLifecycleCoordinator {
    static let shared = CarPlaySceneLifecycleCoordinator()

    private var connectedScenes: Set<ObjectIdentifier> = []
    private var shouldCenterOnMyLocation = true

    private init() {}

    func sceneDidConnect(_ scene: UIScene) {
        if connectedScenes.isEmpty {
            shouldCenterOnMyLocation = true
        }
        connectedScenes.insert(ObjectIdentifier(scene))
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        connectedScenes.remove(ObjectIdentifier(scene))
    }

    func centerOnMyLocationIfNeeded(pendingRoute: CarPlayConnectionRoute, ownsMap: @escaping () -> Bool, showRouteOverview: (() -> Void)? = nil) {
        guard shouldCenterOnMyLocation,
              let app = OsmAndApp.swiftInstance(),
              let locationServices = app.locationServices else { return }
        shouldCenterOnMyLocation = false

        let routingHelper = OARoutingHelper.sharedInstance()
        if (routingHelper.isRouteCalculated() || routingHelper.isNavigationRouteBeingCalculated()) && !routingHelper.isFollowingMode() {
            pendingRoute.observe(ownsMap: ownsMap, showRouteOverview: showRouteOverview)
        } else if !locationServices.denied {
            app.mapMode = .positionTrack
        }
        if !locationServices.denied, locationServices.status == .suspended {
            locationServices.resume()
        }
    }
}

final class CarPlayConnectionRoute: NSObject, OARouteInformationListener {
    private var ownsMap: (() -> Bool)?
    private var showRouteOverview: (() -> Void)?

    var isPending: Bool {
        ownsMap != nil
    }

    func observe(ownsMap: @escaping () -> Bool, showRouteOverview: (() -> Void)?) {
        self.ownsMap = ownsMap
        self.showRouteOverview = showRouteOverview
        OARoutingHelper.sharedInstance().add(self)
        showOverviewIfCalculated()
    }

    func cancel() {
        guard isPending else { return }
        ownsMap = nil
        showRouteOverview = nil
        OARoutingHelper.sharedInstance().remove(self)
    }

    func newRouteIsCalculated(_ newRoute: Bool) {
        showOverviewIfCalculated()
    }

    func routeWasUpdated() {}

    func routeWasCancelled() {
        if OARoutingHelper.sharedInstance().getFinalLocation() == nil {
            followLocationIfNeeded()
        }
    }

    func routeWasFinished() {
        cancel()
    }

    func routeCalculationFailed() {
        let routingHelper = OARoutingHelper.sharedInstance()
        guard !routingHelper.isNavigationRouteBeingCalculated() else { return }
        if routingHelper.isRouteCalculated() {
            showOverviewIfCalculated()
        } else {
            followLocationIfNeeded()
        }
    }

    private func showOverviewIfCalculated() {
        let routingHelper = OARoutingHelper.sharedInstance()
        guard routingHelper.isRouteCalculated() else { return }
        guard let showRouteOverview, !routingHelper.isFollowingMode() else {
            cancel()
            return
        }
        showRouteOverview()
    }

    private func followLocationIfNeeded() {
        let ownsMap = ownsMap
        cancel()
        guard ownsMap?() == true, !OARoutingHelper.sharedInstance().isFollowingMode(),
              let app = OsmAndApp.swiftInstance(), let locationServices = app.locationServices,
              !locationServices.denied else { return }
        app.mapMode = .positionTrack
        if locationServices.status == .suspended {
            locationServices.resume()
        }
    }
}
