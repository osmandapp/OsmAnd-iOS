//
//  WidgetPageViewController.swift
//  OsmAnd Maps
//
//  Created by Paul on 13.06.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

@objc(OAWidgetPageViewController)
@objcMembers
final class WidgetPageViewController: UIViewController {
    
    var widgetViews: [OABaseWidgetView] = []
    // At the moment, it's for the top panel and bottom panel
    var isMultipleWidgetsInRow = false
    var isSpecial = false
    var simpleWidgetViews: [[OABaseWidgetView]] = []
    var isHiddenPageControl = true
    
    // swiftlint:disable all
    private var stackView: UIStackView!
    private var bottomStackViewConstraint: NSLayoutConstraint!
    // swiftlint:enable all
    private var heightStackViewConstraint: NSLayoutConstraint?
    private var panelAppearance: ResolvedWidgetPanelAppearance?
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Create the stack view
        stackView = UIStackView()
        stackView.axis = .vertical
        stackView.alignment = .fill
        stackView.spacing = 0

        if isMultipleWidgetsInRow {
            stackView.distribution = .equalSpacing
            for (index, items) in simpleWidgetViews.enumerated() {
                if items.count > 1 {
                    let multipleWidgetsInRowStackView = createMultipleWidgetsInRowStackView()
                    items.forEach {
                        $0.isFullRow = false
                        configureSimple(widget: $0)
                        multipleWidgetsInRowStackView.addArrangedSubview($0)
                        // Pixel rounding can overlap adjacent widgets. Keep each trailing
                        // separator above the next widget without changing arranged order.
                        multipleWidgetsInRowStackView.sendSubviewToBack($0)
                    }
                    stackView.addArrangedSubview(multipleWidgetsInRowStackView)
                } else {
                    if let widget = items.first {
                        widget.isFullRow = true
                        configureSimple(widget: widget)
                        stackView.addArrangedSubview(widget)
                    }
                }
                if index < simpleWidgetViews.count - 1 {
                    stackView.addSeparators(at: [stackView.subviews.count])
                }
            }
        } else {
            for widgetView in widgetViews {
                if let textWidget = widgetView as? OATextInfoWidget, textWidget.isSidePanelSimpleLayoutMode {
                    configureSimple(widget: widgetView)
                } else {
                    widgetView.adjustSize()
                    widgetView.updateHeightConstraint(with: NSLayoutConstraint.Relation.greaterThanOrEqual, constant: widgetView.frame.size.height, priority: .defaultHigh)
                }

                stackView.addArrangedSubview(widgetView)
            }
        }
        
        // Add the stack view to the view controller's view and set constraints
        view.addSubview(stackView)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        
        let trailingStackViewConstraint = stackView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        trailingStackViewConstraint.priority = isMultipleWidgetsInRow ? .required : UILayoutPriority(999)
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            trailingStackViewConstraint,
            stackView.topAnchor.constraint(equalTo: view.topAnchor)
        ])
        bottomStackViewConstraint = stackView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        bottomStackViewConstraint.priority = UILayoutPriority(999)
        heightStackViewConstraint = stackView.heightAnchor.constraint(equalToConstant: 44)
        if isMultipleWidgetsInRow {
            bottomStackViewConstraint.isActive = true
            heightStackViewConstraint?.isActive = false
        } else {
            bottomStackViewConstraint.isActive = isHiddenPageControl
            heightStackViewConstraint?.isActive = true
        }

        if let panelAppearance {
            applyAppearance(panelAppearance)
        }
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        layoutWidgets()
    }
    
    @discardableResult
    func layoutWidgets() -> (width: CGFloat, height: CGFloat) {
        var width: CGFloat = 0
        var height: CGFloat = 0
        if isMultipleWidgetsInRow {
            updateSimpleWidget()
            // Measure compressed content; optional padding and icon widths may shrink.
            // Regular top/bottom panel widths are determined by OAMapInfoController, not this measurement.
            let fittingSize = stackView.systemLayoutSizeFitting(
                UIView.layoutFittingCompressedSize,
                withHorizontalFittingPriority: isSpecial ? .fittingSizeLevel : UILayoutPriority(999),
                verticalFittingPriority: .fittingSizeLevel
            )
            width = fittingSize.width
            height = fittingSize.height
        } else {
            let lastVisibleWidget = widgetViews.last(where: { !$0.isHidden })
            let isCompactPanelsLayout = OAAppSettings.sharedManager().isCompactPanelsLayout()
            let isPortrait = !ScreenOrientationHelper.sharedInstance.isLandscapeForWidgetLayout()
            let widgetsContainerWidth = OARootViewController.instance().mapPanel?.hudViewController?.widgetsView?.bounds.width ?? 0
            let availableWidth = widgetsContainerWidth > 0 ? widgetsContainerWidth : OAUtilities.calculateScreenWidth()
            let maxSidePanelWidth: CGFloat
            if isCompactPanelsLayout && isPortrait && !OAUtilities.isiOSAppOnMac() {
                maxSidePanelWidth = availableWidth * 0.35
            } else if isCompactPanelsLayout && OARootViewController.instance().mapPanel.hasTopWidget() {
                maxSidePanelWidth = 120
            } else {
                maxSidePanelWidth = availableWidth * 0.45
            }
            for widget in widgetViews {
                if widget.isSimpleLayout {
                    // This block calculates sizes for side-panel medium and large layout widgets
                    guard !widget.isHidden else { continue }
                    if let textInfoWidget = widget as? OATextInfoWidget {
                        textInfoWidget.configureSimpleLayout()
                    }
                    let fittingSize = widget.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
                    height += fittingSize.height
                    width = max(width, min(fittingSize.width, maxSidePanelWidth))
                } else {
                    // This block calculates sizes for side-panel small/default layout widgets
                    widget.translatesAutoresizingMaskIntoConstraints = false
                    widget.adjustSize()
                    width = max(width, widget.frame.size.width)
                    if widget.frame.size.width < width {
                        var rect = widget.frame
                        rect.size.width = width
                        widget.frame = rect
                    }
                    if !widget.isHidden {
                        height += widget.frame.size.height
                    }
                    
                    if UIScreen.main.traitCollection.preferredContentSizeCategory > .large {
                        widget.updateHeightConstraint(with: .greaterThanOrEqual, constant: widget.frame.size.height, priority: .defaultHigh)
                    } else {
                        widget.updateHeightConstraint(with: .equal, constant: widget.frame.size.height, priority: .defaultHigh)
                    }
                }
                
                widget.showBottomSeparator(widget != lastVisibleWidget)
            }
        }
        heightStackViewConstraint?.constant = height
        return (width, height)
    }

    func applyAppearance(_ appearance: ResolvedWidgetPanelAppearance) {
        panelAppearance = appearance
        // Offscreen pages apply their saved appearance after building the widget views.
        guard isViewLoaded else { return }
        view.backgroundColor = appearance.backgroundColor
        for arrangedSubview in stackView.arrangedSubviews {
            if let widget = arrangedSubview as? OABaseWidgetView {
                widget.backgroundColor = appearance.backgroundColor
                widget.updatesSeparatorsColor(appearance.dividerColor)
            } else if let row = arrangedSubview as? UIStackView {
                row.backgroundColor = appearance.backgroundColor
                for case let widget as OABaseWidgetView in row.arrangedSubviews {
                    widget.backgroundColor = appearance.backgroundColor
                    widget.updatesSeparatorsColor(appearance.dividerColor)
                }
            } else {
                arrangedSubview.backgroundColor = appearance.dividerColor
            }
        }
    }
}

extension WidgetPageViewController {
    private func createMultipleWidgetsInRowStackView() -> UIStackView {
        let stackView = UIStackView()
        stackView.axis = .horizontal
        stackView.alignment = .fill
        stackView.spacing = 0
        stackView.distribution = .fillEqually
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }
    
    private func configureSimple(widget: OABaseWidgetView) {
        widget.translatesAutoresizingMaskIntoConstraints = false
        if !WidgetType.isComplexWidget(widget.widgetType?.id ?? "") {
            widget.isSimpleLayout = true
            widget.updateSimpleLayout()
            if let textInfoWidget = widget as? OATextInfoWidget {
                widget.updateHeightConstraint(with: .equal, constant: WidgetSizeStyleObjWrapper.getMaxWidgetHeightFor(type: textInfoWidget.widgetSizeStyle), priority: .defaultHigh)
            }
        } else {
            widget.isSimpleLayout = false
            // NOTE: isComplex widget has static height 50 (waiting redesign)
            widget.updateHeightConstraint(with: .greaterThanOrEqual, constant: 50, priority: .defaultHigh)
        }

        widget.showBottomSeparator(false)
        widget.showRightSeparator(false)
    }
    
    private func updateSimpleWidget() {
        simpleWidgetViews.forEach { items in
            let visibleWidgets = items.filter { !$0.isHidden }
            if visibleWidgets.count == 1, let firstWidget = visibleWidgets.first {
                // NOTE: use adjustSize for Complex widget
                if WidgetType.isComplexWidget(firstWidget.widgetType?.id ?? "") {
                    firstWidget.adjustSize()
                    firstWidget.heightGreaterThanOrEqualConstraint?.constant = firstWidget.frame.height
                }
                firstWidget.isFullRow = true
                if let widget = firstWidget as? OATextInfoWidget {
                    widget.configureSimpleLayout()
                }
            } else {
                visibleWidgets.forEach {
                    $0.isFullRow = false
                    if let widget = $0 as? OATextInfoWidget {
                       widget.configureSimpleLayout()
                    }
                }
            }
            // show right separator
            let lastVisibleWidget = visibleWidgets.last
            items.forEach { widget in
                widget.showRightSeparator(!widget.isHidden && widget !== lastVisibleWidget)
            }
        }
        updateHorizontalSeparatorVisibility(for: stackView.arrangedSubviews)
    }
    
    // Rows and horizontal separators alternate in arrangedSubviews.
    private func updateHorizontalSeparatorVisibility(for views: [UIView]) {
        for case let row as UIStackView in views {
            row.isHidden = row.arrangedSubviews.allSatisfy { $0.isHidden }
        }

        guard views.count >= 2 else { return }

        let lastVisibleRowIndex = views.indices.last {
            $0.isMultiple(of: 2) && !views[$0].isHidden
        } ?? -1

        for i in 1..<views.count where !i.isMultiple(of: 2) {
            let horizontalSeparatorView = views[i]
            horizontalSeparatorView.isHidden = views[i - 1].isHidden || i > lastVisibleRowIndex
            if !horizontalSeparatorView.isHidden {
                horizontalSeparatorView.backgroundColor = panelAppearance?.dividerColor
                    ?? (OAAppSettings.sharedManager().isAppMapNightMode ? .widgetSeparator.dark : .widgetSeparator.light)
            }
        }
    }
}
