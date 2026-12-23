//
//  UnfoldedScreenPreviewCell.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

final class UnfoldedScreenPreviewCell: UITableViewCell {
    struct Configuration {
        let isHeldSideways: Bool
        let panelsLayoutMode: PanelsLayoutMode
        let enabledPanels: [WidgetsPanel]
        let title: String
        let badgeTitle: String
    }

    @IBOutlet private weak var leftPreviewColumnView: UIView!
    @IBOutlet private weak var rightPreviewColumnView: UIView!
    @IBOutlet private weak var leftDiagramContainer: UIView!
    @IBOutlet private weak var rightDiagramContainer: UIView!
    @IBOutlet private weak var leftTitleLabel: UILabel!
    @IBOutlet private weak var rightTitleLabel: UILabel!
    @IBOutlet private weak var leftBadgeLabel: UILabel!
    @IBOutlet private weak var rightBadgeLabel: UILabel!

    private let badgeFontSize: CGFloat = 12
    private let leftDiagram = UnfoldedScreenDiagramView()
    private let rightDiagram = UnfoldedScreenDiagramView()

    override func awakeFromNib() {
        super.awakeFromNib()
        backgroundConfiguration = .clear()
        let badgeFont = UIFontMetrics(forTextStyle: .caption1)
            .scaledFont(for: .systemFont(ofSize: badgeFontSize, weight: .semibold))
        leftBadgeLabel.font = badgeFont
        rightBadgeLabel.font = badgeFont
        leftDiagramContainer.addSubview(leftDiagram)
        leftDiagram.bindFrameToSuperview()
        rightDiagramContainer.addSubview(rightDiagram)
        rightDiagram.bindFrameToSuperview()

        isAccessibilityElement = false
        let previewColumnViews: [UIView] = [leftPreviewColumnView, rightPreviewColumnView]
        for column in previewColumnViews {
            column.isAccessibilityElement = true
            column.accessibilityTraits = .staticText
        }
        accessibilityElements = previewColumnViews
    }

    func configure(left: Configuration, right: Configuration) {
        leftDiagram.configure(isHeldSideways: left.isHeldSideways,
                              panelsLayoutMode: left.panelsLayoutMode,
                              enabledPanels: left.enabledPanels)
        rightDiagram.configure(isHeldSideways: right.isHeldSideways,
                               panelsLayoutMode: right.panelsLayoutMode,
                               enabledPanels: right.enabledPanels)
        leftTitleLabel.text = left.title
        rightTitleLabel.text = right.title
        leftBadgeLabel.text = left.badgeTitle
        rightBadgeLabel.text = right.badgeTitle
        configureAccessibility(for: leftPreviewColumnView, with: left)
        configureAccessibility(for: rightPreviewColumnView, with: right)
    }

    private func configureAccessibility(for column: UIView, with configuration: Configuration) {
        column.accessibilityLabel = String(format: localizedString("ltr_or_rtl_combine_via_comma"),
                                           configuration.title, configuration.badgeTitle)
        let panelTitles = configuration.enabledPanels.map(\.title)
        column.accessibilityValue = panelTitles.isEmpty
            ? localizedString("no_widgets_here_yet")
            : ListFormatter.accessibilityFormatter.string(from: panelTitles)
    }
}
