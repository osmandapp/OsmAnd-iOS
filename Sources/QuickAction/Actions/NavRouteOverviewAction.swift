//
//  NavRouteOverviewAction.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

@objcMembers
final class NavRouteOverviewAction: OAQuickAction {
    private static let type = QuickActionType(id: QuickActionIds.navRouteOverviewActionId.rawValue, stringId: "nav.route.overview", cl: NavRouteOverviewAction.self)
        .name(localizedString("quick_action_route_overview"))
        .nameAction(localizedString("quick_action_verb_show_hide"))
        .iconName("ic_custom_center_on_track")
        .nonEditable()
        .category(QuickActionTypeCategory.navigation.rawValue)
    
    override class func getType() -> QuickActionType {
        type
    }

    override init() {
        super.init(actionType: Self.getType())
    }
    
    override init(actionType type: QuickActionType) {
        super.init(actionType: type)
    }
    
    override init(action: OAQuickAction) {
        super.init(action: action)
    }
    
    override func getText() -> String? {
        localizedString("quick_action_route_overview_descr")
    }
    
    override func getStateName() -> String? {
        localizedString(isActionWithSlash() ? "quick_action_route_overview_hide" : "quick_action_route_overview_show")
    }
    
    override func isActionWithSlash() -> Bool {
        OAMapViewTrackingUtilities.instance().isRouteOverviewShown()
    }
    
    override func execute() {
        guard let tracking = OAMapViewTrackingUtilities.instance() else { return }
        if tracking.isRouteOverviewShown() {
            tracking.backToLocationImpl()
        } else if OARoutingHelper.sharedInstance().isRouteCalculated() {
            tracking.showRouteOverview()
        } else {
            OAUtilities.showToast(localizedString("quick_action_route_overview_no_route"), details: nil, duration: 4, in: OARootViewController.instance().view)
        }
    }
}
