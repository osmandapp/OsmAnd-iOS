//
//  WaypointsGroupAppearance.swift
//  OsmAnd Maps
//
//  Created by Vitaliy Sova on 22.12.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

@objcMembers
final class WaypointsGroupAppearance: NSObject {
    var isEmpty: Bool {
        colorValue == nil && iconName == nil && backgroundIconName == nil
    }

    private let colorValue: Int32?
    private let iconName: String?
    private let backgroundIconName: String?

    init(color: UIColor?, iconName: String?, backgroundIconName: String?) {
        colorValue = color.map { Int32(truncatingIfNeeded: $0.toARGBNumber()) }
        self.iconName = iconName?.removePrefix("mx_")
        self.backgroundIconName = backgroundIconName
    }

    @objc(groupsForPoints:inGpxFile:)
    static func groups(for points: [WptPt], in gpxFile: GpxFile?) -> [GpxUtilities.PointsGroup] {
        guard let gpxFile else { return [] }
        return Set(points.map { $0.category ?? "" }).compactMap { gpxFile.pointsGroups.object(forKey: $0) as? GpxUtilities.PointsGroup }
    }

    @discardableResult
    func apply(toPoint point: WptPt) -> Bool {
        var changed = false
        if let colorValue, point.getColor() != colorValue {
            point.setColor(color: KotlinInt(int: colorValue))
            changed = true
        }
        if let iconName, point.getIconName() != iconName {
            point.setIconName(iconName: iconName)
            changed = true
        }
        if let backgroundIconName, point.getBackgroundType() != backgroundIconName {
            point.setBackgroundType(backType: backgroundIconName)
            changed = true
        }
        return changed
    }

    @discardableResult
    func apply(toGroup group: GpxUtilities.PointsGroup?) -> Bool {
        guard let group else { return false }
        var changed = false
        if let colorValue, group.color != colorValue {
            group.color = colorValue
            changed = true
        }
        if let iconName, group.iconName != iconName {
            group.iconName = iconName
            changed = true
        }
        if let backgroundIconName, group.backgroundType != backgroundIconName {
            group.backgroundType = backgroundIconName
            changed = true
        }
        return changed
    }

    @objc(applyToGroupsOfPoints:inGpxFile:)
    func applyToGroups(of points: [WptPt], in gpxFile: GpxFile?) {
        Self.groups(for: points, in: gpxFile).forEach { apply(toGroup: $0) }
    }
}
