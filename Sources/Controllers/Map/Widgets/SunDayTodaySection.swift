//
//  SunDayTodaySection.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import Foundation

@objcMembers
final class SunDayTodaySection: NSObject {

    static let eventsKey = "events"
    static let twilightKey = "twilight"
    static let valueKey = "value"
    static let skyPhaseKey = "sky_phase"
    static let selectedKey = "selected"

    private static let missingValue = "—"
    private static let dawnModes: [TwilightMode] = [.astronomical, .nautical, .civil, .sunriseSunset]

    static func addSection(to data: OATableDataModel, events: SunDayEvents, twilight: Int32) {
        let selectedMode = TwilightMode(rawValue: twilight) ?? .sunriseSunset
        let section = data.createNewSection()
        section.headerText = localizedString("today")

        let timelineRow = section.createNewRow()
        timelineRow.cellType = SunDayTimelineTableViewCell.reuseIdentifier
        timelineRow.setObj(events, forKey: eventsKey)
        timelineRow.setObj(NSNumber(value: selectedMode.rawValue), forKey: twilightKey)

        for mode in dawnModes {
            addEventRow(to: section, title: mode.dawnTitle, value: timesString(events.dawns(mode)), phase: mode.skyPhase, isSelectedTwilight: mode == selectedMode)
        }
        addEventRow(to: section, title: localizedString("map_widget_solar_noon"), value: timesString(events.solarNoons), phase: .day, isSelectedTwilight: false)
        for mode in dawnModes.reversed() {
            addEventRow(to: section, title: mode.duskTitle, value: timesString(events.dusks(mode)), phase: mode.skyPhase, isSelectedTwilight: mode == selectedMode)
        }
        addEventRow(to: section, title: localizedString("map_widget_day_length"), value: durationString(events.dayLength), phase: nil, isSelectedTwilight: false)
    }

    static func timeString(_ date: Date?) -> String {
        guard let date else { return missingValue }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func twilightTimesString(_ events: SunDayEvents, twilight: Int32) -> String {
        let mode = TwilightMode(rawValue: twilight) ?? .sunriseSunset
        let crossings = (events.dawns(mode).map { (date: $0, isDawn: true) } + events.dusks(mode).map { (date: $0, isDawn: false) })
            .sorted { $0.date < $1.date }
        guard !crossings.isEmpty else { return missingValue }
        var ranges = [String]()
        var openDawn: Date?
        for crossing in crossings {
            if crossing.isDawn {
                if let openDawn {
                    ranges.append("\(timeString(openDawn)) – \(missingValue)")
                }
                openDawn = crossing.date
            } else {
                ranges.append("\(timeString(openDawn)) – \(timeString(crossing.date))")
                openDawn = nil
            }
        }
        if let openDawn {
            ranges.append("\(timeString(openDawn)) – \(missingValue)")
        }
        return ranges.joined(separator: ", ")
    }

    private static func timesString(_ dates: [Date]) -> String {
        dates.isEmpty ? missingValue : dates.map { timeString($0) }.joined(separator: ", ")
    }

    private static func durationString(_ duration: TimeInterval) -> String {
        let minutes = Int((duration / 60).rounded())
        let value = String(format: "%02d:%02d", minutes / 60, minutes % 60)
        return String(format: localizedString("ltr_or_rtl_combine_via_space"), value, localizedString("int_hour"))
    }

    private static func addEventRow(to section: OATableSectionData, title: String, value: String, phase: SunSkyPhase?, isSelectedTwilight: Bool) {
        let row = section.createNewRow()
        row.cellType = SunDayEventTableViewCell.reuseIdentifier
        row.title = title
        row.setObj(value, forKey: valueKey)
        if let phase {
            row.setObj(NSNumber(value: phase.rawValue), forKey: skyPhaseKey)
        }
        row.setObj(NSNumber(value: isSelectedTwilight), forKey: selectedKey)
    }
}
