//
//  UnfoldedScreenDiagramView.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

final class UnfoldedScreenDiagramView: UIView {
    private var isHeldSideways = false
    private var panelsLayoutMode: PanelsLayoutMode = .wide
    private var enabledPanels: [WidgetsPanel] = []

    private let canvasSize: CGFloat = 140
    private let centerAlignmentRatio: CGFloat = 0.5
    private let uprightDeviceFrame = CGRect(x: 16, y: 8, width: 108, height: 124)
    private let sidewaysDeviceFrame = CGRect(x: 8, y: 16, width: 124, height: 108)
    private let deviceCornerRadius: CGFloat = 20
    private let screenInset: CGFloat = 4
    private let screenCornerRadius: CGFloat = 16

    private let compactUprightTopPanelFrame = CGRect(x: 54, y: 20, width: 32, height: 22)
    private let compactSidewaysTopPanelFrame = CGRect(x: 46, y: 28, width: 48, height: 22)
    private let compactUprightBottomPanelFrame = CGRect(x: 44, y: 110, width: 41, height: 10)
    private let compactSidewaysBottomPanelFrame = CGRect(x: 36, y: 102, width: 58, height: 10)
    private let compactUprightRightPanelFrame = CGRect(x: 88, y: 20, width: 28, height: 9)
    private let compactSidewaysRightPanelFrame = CGRect(x: 100, y: 28, width: 20, height: 9)
    private let compactPanelCornerRadius: CGFloat = 2
    private let wideTopPanelHeight: CGFloat = 28
    private let wideBottomPanelHeight: CGFloat = 16
    private let wideSidePanelSize = CGSize(width: 26, height: 8)
    private let wideSidePanelTopInset: CGFloat = 34
    private let wideSidePanelCornerRadius: CGFloat = 1

    private let buttonDiameter: CGFloat = 9
    private let buttonCenterSpacing: CGFloat = 13
    private let topButtonsLeadingInset: CGFloat = 10.5
    private let compactTopButtonsInset: CGFloat = 12.5
    private let wideTopButtonsInset: CGFloat = 38.5
    private let bottomButtonsTrailingInset: CGFloat = 11.5
    private let compactBottomButtonsInset: CGFloat = 13
    private let wideBottomButtonsInset: CGFloat = 26
    private let leftPanelButtonSpacing: CGFloat = 4
    private let menuLeadingInset: CGFloat = 7
    private let compactMenuBottomInset: CGFloat = 18
    private let wideMenuBottomInset: CGFloat = 30
    private let compactMenuSize = CGSize(width: 8, height: 10)
    private let wideMenuSize = CGSize(width: 8, height: 8)
    private let menuCornerRadius: CGFloat = 1

    private let foldLineWidth: CGFloat = 1.25
    private let foldLineDash: CGFloat = 3
    private let foldLineOpacity: CGFloat = 0.24

    private var buttonRadius: CGFloat { buttonDiameter / 2 }

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isAccessibilityElement = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            setNeedsDisplay()
        }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(),
              bounds.width > .zero, bounds.height > .zero else { return }

        // Coordinates and colors match the original 140 × 140 day/night illustrations.
        let isSideways = isHeldSideways
        let isCompact = panelsLayoutMode == .compact
        let deviceFrame = isSideways ? sidewaysDeviceFrame : uprightDeviceFrame
        let screenFrame = deviceFrame.insetBy(dx: screenInset, dy: screenInset)
        let isDark = traitCollection.userInterfaceStyle == .dark
        let frameColor = UIColor.unfoldedScreenFrame.resolvedColor(with: traitCollection)
        let screenColor = UIColor.unfoldedScreenBg.resolvedColor(with: traitCollection)
        let widgetColor = UIColor.unfoldedScreenWidget.resolvedColor(with: traitCollection)
        let buttonColor = UIColor.unfoldedScreenButton.resolvedColor(with: traitCollection)
        let foldColor = (isDark ? buttonColor : frameColor).withAlphaComponent(foldLineOpacity)

        context.saveGState()
        defer { context.restoreGState() }
        let scale = min(bounds.width, bounds.height) / canvasSize
        context.translateBy(x: (bounds.width - canvasSize * scale) * centerAlignmentRatio,
                            y: (bounds.height - canvasSize * scale) * centerAlignmentRatio)
        context.scaleBy(x: scale, y: scale)
        fill(deviceFrame, radius: deviceCornerRadius, color: frameColor, context: context)
        fill(screenFrame, radius: screenCornerRadius, color: screenColor, context: context)
        context.addPath(CGPath(roundedRect: screenFrame, cornerWidth: screenCornerRadius,
                               cornerHeight: screenCornerRadius, transform: nil))
        context.clip()

        let topPanelFrame: CGRect
        let bottomPanelFrame: CGRect
        let rightPanelFrame: CGRect
        if isCompact {
            topPanelFrame = isSideways ? compactSidewaysTopPanelFrame : compactUprightTopPanelFrame
            bottomPanelFrame = isSideways ? compactSidewaysBottomPanelFrame : compactUprightBottomPanelFrame
            rightPanelFrame = isSideways ? compactSidewaysRightPanelFrame : compactUprightRightPanelFrame
        } else {
            topPanelFrame = CGRect(x: screenFrame.minX, y: screenFrame.minY,
                                   width: screenFrame.width, height: wideTopPanelHeight)
            bottomPanelFrame = CGRect(x: screenFrame.minX, y: screenFrame.maxY - wideBottomPanelHeight,
                                      width: screenFrame.width, height: wideBottomPanelHeight)
            rightPanelFrame = CGRect(x: screenFrame.maxX - wideSidePanelSize.width,
                                     y: screenFrame.minY + wideSidePanelTopInset,
                                     width: wideSidePanelSize.width, height: wideSidePanelSize.height)
        }
        let leftPanelFrame = CGRect(x: canvasSize - rightPanelFrame.maxX, y: rightPanelFrame.minY,
                                    width: rightPanelFrame.width, height: rightPanelFrame.height)
        let panelFrames: [(WidgetsPanel, CGRect)] = [
            (.topPanel, topPanelFrame), (.bottomPanel, bottomPanelFrame),
            (.leftPanel, leftPanelFrame), (.rightPanel, rightPanelFrame)
        ]
        for (panel, frame) in panelFrames where enabledPanels.contains(panel) {
            let radius = isCompact ? compactPanelCornerRadius : (panel.isPanelVertical ? .zero : wideSidePanelCornerRadius)
            fill(frame, radius: radius, color: widgetColor, context: context)
        }

        let leftButtonsOffset = enabledPanels.contains(.leftPanel)
            ? leftPanelFrame.height + leftPanelButtonSpacing : .zero
        let topButtonsY = screenFrame.minY + (isCompact ? compactTopButtonsInset : wideTopButtonsInset) + leftButtonsOffset
        let bottomButtonsY = screenFrame.maxY - (isCompact ? compactBottomButtonsInset : wideBottomButtonsInset)
        let buttonCenters = [
            CGPoint(x: screenFrame.minX + topButtonsLeadingInset, y: topButtonsY),
            CGPoint(x: screenFrame.minX + topButtonsLeadingInset + buttonCenterSpacing, y: topButtonsY),
            CGPoint(x: screenFrame.minX + topButtonsLeadingInset, y: topButtonsY + buttonCenterSpacing),
            CGPoint(x: screenFrame.maxX - bottomButtonsTrailingInset - buttonCenterSpacing, y: bottomButtonsY),
            CGPoint(x: screenFrame.maxX - bottomButtonsTrailingInset, y: bottomButtonsY),
            CGPoint(x: screenFrame.maxX - bottomButtonsTrailingInset, y: bottomButtonsY - buttonCenterSpacing)
        ]
        context.setFillColor(buttonColor.cgColor)
        for center in buttonCenters {
            context.fillEllipse(in: CGRect(x: center.x - buttonRadius, y: center.y - buttonRadius,
                                           width: buttonDiameter, height: buttonDiameter))
        }
        let menuSize = isCompact ? compactMenuSize : wideMenuSize
        let menuFrame = CGRect(x: screenFrame.minX + menuLeadingInset,
                               y: screenFrame.maxY - (isCompact ? compactMenuBottomInset : wideMenuBottomInset),
                               width: menuSize.width, height: menuSize.height)
        fill(menuFrame, radius: menuCornerRadius, color: buttonColor, context: context)

        context.setStrokeColor(foldColor.cgColor)
        context.setLineWidth(foldLineWidth)
        context.setLineDash(phase: .zero, lengths: [foldLineDash, foldLineDash])
        context.move(to: isSideways
                     ? CGPoint(x: screenFrame.midX, y: screenFrame.minY)
                     : CGPoint(x: screenFrame.minX, y: screenFrame.midY))
        context.addLine(to: isSideways
                        ? CGPoint(x: screenFrame.midX, y: screenFrame.maxY)
                        : CGPoint(x: screenFrame.maxX, y: screenFrame.midY))
        context.strokePath()
    }
    
    func configure(isHeldSideways: Bool, panelsLayoutMode: PanelsLayoutMode, enabledPanels: [WidgetsPanel]) {
        self.isHeldSideways = isHeldSideways
        self.panelsLayoutMode = panelsLayoutMode
        self.enabledPanels = enabledPanels
        setNeedsDisplay()
    }

    private func fill(_ rect: CGRect, radius: CGFloat, color: UIColor, context: CGContext) {
        context.setFillColor(color.cgColor)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }
}
