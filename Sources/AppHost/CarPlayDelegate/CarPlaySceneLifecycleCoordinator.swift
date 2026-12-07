import CarPlay

final class CarPlaySceneLifecycleCoordinator {
    static let shared = CarPlaySceneLifecycleCoordinator()

    private let pendingRoute = CarPlayConnectionRoute()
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
        if connectedScenes.isEmpty {
            pendingRoute.cancel()
        }
    }

    func centerOnMyLocationIfNeeded(owner: AnyObject, ownsMap: @escaping () -> Bool, showRouteOverview: (() -> Void)? = nil) {
        if pendingRoute.isPending {
            pendingRoute.attach(owner: owner, ownsMap: ownsMap, showRouteOverview: showRouteOverview)
            return
        }
        guard shouldCenterOnMyLocation,
              let app = OsmAndApp.swiftInstance(),
              let locationServices = app.locationServices else { return }
        shouldCenterOnMyLocation = false

        let routingHelper = OARoutingHelper.sharedInstance()
        if (routingHelper.isRouteCalculated() || routingHelper.isNavigationRouteBeingCalculated()) && !routingHelper.isFollowingMode() {
            pendingRoute.observe(owner: owner, ownsMap: ownsMap, showRouteOverview: showRouteOverview)
        } else if !locationServices.denied {
            app.mapMode = .positionTrack
        }
        if !locationServices.denied, locationServices.status == .suspended {
            locationServices.resume()
        }
    }

    func releaseMap(owner: AnyObject) {
        pendingRoute.detach(owner: owner)
    }

    func isRouteOverviewPending(owner: AnyObject) -> Bool {
        pendingRoute.isOwned(by: owner)
    }

    func finishRouteOverview(owner: AnyObject) {
        guard pendingRoute.isOwned(by: owner) else { return }
        pendingRoute.cancel()
    }
}

final class CarPlayConnectionRoute: NSObject {
    private(set) var isPending = false
    private weak var owner: AnyObject?
    private var ownsMap: (() -> Bool)?
    private var showRouteOverview: (() -> Void)?

    func observe(owner: AnyObject, ownsMap: @escaping () -> Bool, showRouteOverview: (() -> Void)?) {
        isPending = true
        OARoutingHelper.sharedInstance().add(self)
        attach(owner: owner, ownsMap: ownsMap, showRouteOverview: showRouteOverview)
    }

    func attach(owner: AnyObject, ownsMap: @escaping () -> Bool, showRouteOverview: (() -> Void)?) {
        self.owner = owner
        self.ownsMap = ownsMap
        self.showRouteOverview = showRouteOverview
        let routingHelper = OARoutingHelper.sharedInstance()
        if routingHelper.isRouteCalculated() {
            showOverviewIfCalculated()
        } else if !routingHelper.isNavigationRouteBeingCalculated() {
            followLocationIfNeeded()
        }
    }

    func detach(owner: AnyObject) {
        guard isOwned(by: owner) else { return }
        clearOwner()
    }

    func isOwned(by owner: AnyObject) -> Bool {
        isPending && self.owner === owner
    }

    func cancel() {
        guard isPending else { return }
        isPending = false
        OARoutingHelper.sharedInstance().remove(self)
        clearOwner()
    }

    private func clearOwner() {
        owner = nil
        ownsMap = nil
        showRouteOverview = nil
    }

    private func showOverviewIfCalculated() {
        let routingHelper = OARoutingHelper.sharedInstance()
        guard isPending, ownsMap?() == true, routingHelper.isRouteCalculated() else { return }
        guard let showRouteOverview, !routingHelper.isFollowingMode() else {
            cancel()
            return
        }
        showRouteOverview()
    }

    private func followLocationIfNeeded() {
        guard isPending, ownsMap?() == true else { return }
        cancel()
        guard !OARoutingHelper.sharedInstance().isFollowingMode(),
              let app = OsmAndApp.swiftInstance(), let locationServices = app.locationServices,
              !locationServices.denied else { return }
        app.mapMode = .positionTrack
        if locationServices.status == .suspended {
            locationServices.resume()
        }
    }
}

extension CarPlayConnectionRoute: OARouteInformationListener {
    func newRouteIsCalculated(_ newRoute: Bool) {
        showOverviewIfCalculated()
    }

    func routeWasUpdated() {}

    func routeWasCancelled() {
        guard OARoutingHelper.sharedInstance().getFinalLocation() == nil else { return }
        followLocationIfNeeded()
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
}
