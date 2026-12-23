//
//  SunDayTimelineTableViewCell.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

extension SunSkyPhase {
    var color: UIColor {
        switch self {
        case .night: UIColor(rgbValue: 0x0B1026)
        case .astronomicalTwilight: UIColor(rgbValue: 0x1D2B55)
        case .nauticalTwilight: UIColor(rgbValue: 0x34528F)
        case .civilTwilight: UIColor(rgbValue: 0x7FA4D8)
        case .day: UIColor(rgbValue: 0xF4C752)
        }
    }
}

final class SunDayTimelineTableViewCell: UITableViewCell {

    private let timelineView = SunDayTimelineView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupTimelineView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupTimelineView()
    }

    func configure(events: SunDayEvents, twilight: TwilightMode) {
        timelineView.configure(events: events, twilight: twilight)
    }

    private func setupTimelineView() {
        backgroundColor = .groupBg
        selectionStyle = .none
        accessibilityElementsHidden = true
        timelineView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(timelineView)
        let bottomConstraint = timelineView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        bottomConstraint.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            timelineView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            bottomConstraint,
            timelineView.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            timelineView.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor)
        ])
    }
}

private final class SunDayTimelineView: UIView {

    private enum Metrics {
        static let markerWidth: CGFloat = 8
        static let markerHeight: CGFloat = 6
        static let markerToBarGap: CGFloat = 2
        static let barHeight: CGFloat = 32
        static let barCornerRadius: CGFloat = 6
        static let barToLabelsGap: CGFloat = 4
        static let currentTimeLineWidth: CGFloat = 2
        static let currentTimeUpdateInterval: TimeInterval = 60
        static let hourLabels = [0, 6, 12, 18, 24]
    }

    private struct Segment {
        let start: CGFloat
        let end: CGFloat
        let color: UIColor
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric,
               height: Metrics.markerHeight + Metrics.markerToBarGap + Metrics.barHeight + Metrics.barToLabelsGap + ceil(labelFont.lineHeight))
    }

    private var events: SunDayEvents?
    private var segments = [Segment]()
    private var markerPositions = [CGFloat]()
    private var hourPositions = [(hour: Int, position: CGFloat)]()
    private var currentTimeTimer: Timer?

    private var labelFont: UIFont {
        .preferredFont(forTextStyle: .caption1)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    func configure(events: SunDayEvents, twilight: TwilightMode) {
        self.events = events
        segments = events.skySegments().map {
            Segment(start: CGFloat(events.position(of: $0.start)), end: CGFloat(events.position(of: $0.end)), color: $0.phase.color)
        }
        markerPositions = (events.dawns(twilight) + events.dusks(twilight)).map { CGFloat(events.position(of: $0)) }
        hourPositions = Metrics.hourLabels.map { ($0 == 0 ? events.dayStartHour : $0, CGFloat(events.position(ofHour: $0))) }
        invalidateIntrinsicContentSize()
        setNeedsDisplay()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        currentTimeTimer?.invalidate()
        currentTimeTimer = nil
        guard window != nil else { return }
        let timer = Timer(timeInterval: Metrics.currentTimeUpdateInterval, repeats: true) { [weak self] _ in
            self?.setNeedsDisplay()
        }
        timer.tolerance = Metrics.currentTimeUpdateInterval / 10
        RunLoop.main.add(timer, forMode: .common)
        currentTimeTimer = timer
        setNeedsDisplay()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            invalidateIntrinsicContentSize()
        }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let barRect = CGRect(x: 0, y: Metrics.markerHeight + Metrics.markerToBarGap, width: bounds.width, height: Metrics.barHeight)
        drawBar(in: barRect, context: context)
        drawMarkers(above: barRect)
        drawHourLabels(below: barRect)
    }

    private func setupView() {
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    private func drawBar(in barRect: CGRect, context: CGContext) {
        context.saveGState()
        UIBezierPath(roundedRect: barRect, cornerRadius: Metrics.barCornerRadius).addClip()
        for segment in segments {
            segment.color.setFill()
            let minX = barRect.minX + barRect.width * segment.start
            let maxX = barRect.minX + barRect.width * segment.end
            context.fill(CGRect(x: minX, y: barRect.minY, width: maxX - minX, height: barRect.height))
        }
        if let currentTimePosition = currentTimePosition() {
            UIColor.textColorActive.setFill()
            let x = barRect.minX + barRect.width * currentTimePosition
            context.fill(CGRect(x: x - Metrics.currentTimeLineWidth / 2, y: barRect.minY, width: Metrics.currentTimeLineWidth, height: barRect.height))
        }
        context.restoreGState()
    }

    private func currentTimePosition() -> CGFloat? {
        guard let events else { return nil }
        let now = Date()
        guard now >= events.dayStart, now < events.dayEnd else { return nil }
        return CGFloat(events.position(of: now))
    }

    private func drawMarkers(above barRect: CGRect) {
        UIColor.iconColorSecondary.setFill()
        for position in markerPositions {
            let x = barRect.minX + barRect.width * position
            let path = UIBezierPath()
            path.move(to: CGPoint(x: x - Metrics.markerWidth / 2, y: 0))
            path.addLine(to: CGPoint(x: x + Metrics.markerWidth / 2, y: 0))
            path.addLine(to: CGPoint(x: x, y: Metrics.markerHeight))
            path.close()
            path.fill()
        }
    }

    private func drawHourLabels(below barRect: CGRect) {
        let attributes: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: UIColor.textColorSecondary]
        for (hour, position) in hourPositions {
            let text = String(hour) as NSString
            let size = text.size(withAttributes: attributes)
            let x = barRect.minX + barRect.width * position
            let originX = min(max(x - size.width / 2, barRect.minX), barRect.maxX - size.width)
            text.draw(at: CGPoint(x: originX, y: barRect.maxY + Metrics.barToLabelsGap), withAttributes: attributes)
        }
    }

    deinit {
        currentTimeTimer?.invalidate()
    }
}
