//
//  OAWidgetPanelViewController.swift
//  OsmAnd Maps
//
//  Created by Paul on 13.06.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

@objc(OAWidgetPanelDelegate)
protocol WidgetPanelDelegate: AnyObject {
    func onPanelSizeChanged()
}

@objcMembers
@objc(OAWidgetPanelViewController)
final class WidgetPanelViewController: UIViewController, OAWidgetListener {
    private static let controlHeight: CGFloat = 16
    private static let contentHeight: CGFloat = 34
    private static let borderWidth: CGFloat = 2

    // swiftlint:disable all
    
    @IBOutlet var pageControlHeightConstraint: NSLayoutConstraint!
    
    @IBOutlet var pageControl: UIPageControl! {
        didSet {
            pageControl.backgroundStyle = .minimal
            pageControl.isEnabled = false
        }
    }
    
    @IBOutlet private var contentView: UIView!
    
    let isHorizontal: Bool
    let isSpecial: Bool
    let pageContainerView = UIView()
    
    var pages: [UIViewController] = []
    var widgetPages: [[OABaseWidgetView]] = []
    var specialPanelController: WidgetPanelViewController?
    var currentActiveController: UIViewController?
    @nonobjc var onCurrentPageChanged: (() -> Void)?
    @nonobjc var onWidgetPagesChanged: (() -> Void)?

    weak var delegate: WidgetPanelDelegate?
    
    var pageViewController: UIPageViewController! {
        didSet {
            pageViewController.view.clipsToBounds = true
        }
    }
    
    var currentIndex: Int {
        guard let vc = pageViewController.viewControllers?.first else { return 0 }
        return pages.firstIndex(of: vc) ?? 0
    }
    
    private var isInTransition = false
    private var dayNightObserver: OAAutoObserverProxy!
    private var panelAppearance: ResolvedWidgetPanelAppearance?
    @nonobjc private var appearanceModeContext: (panel: WidgetsPanel,
                                                   appMode: OAApplicationMode,
                                                   layoutMode: ScreenLayoutMode?)?
    
    // swiftlint:enable all

    var hasLeadingMarkerBar: Bool {
        let visibleWidgets: [OABaseWidgetView]
        if isHorizontal {
            visibleWidgets = widgetPages.flatMap { $0 }
        } else {
            guard widgetPages.indices.contains(currentIndex) else { return false }
            visibleWidgets = widgetPages[currentIndex]
        }
        return visibleWidgets.first { !$0.isHidden } is OADestinationBarWidget
    }
    
    // MARK: - Init
    
    init() {
        self.isHorizontal = false
        self.isSpecial = false
        super.init(nibName: "OAWidgetPanelViewController", bundle: nil)
    }
    
    init(horizontal: Bool) {
        self.isHorizontal = horizontal
        self.isSpecial = false
        super.init(nibName: "OAWidgetPanelViewController", bundle: nil)
    }
    
    init(horizontal: Bool, special: Bool) {
        self.isHorizontal = horizontal
        self.isSpecial = special
        super.init(nibName: "OAWidgetPanelViewController", bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        self.isHorizontal = false
        self.isSpecial = false
        super.init(coder: coder)
    }
    
    // MARK: - Life Cycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        dayNightObserver = OAAutoObserverProxy(self, withHandler: #selector(onDayNightModeChanged), andObserve: OsmAndApp.swiftInstance().dayNightModeObservable)
        
        setupViews()
        setupPageControl()
        updateWidgetPages(widgetPages)
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        delegate?.onPanelSizeChanged()
    }
    
    // MARK: - Public Functions
    
    func calculateContentSize() -> CGSize {
        var width: CGFloat = 0
        var height: CGFloat = pages.isEmpty ? 0 : Self.contentHeight
        
        guard hasWidgets(),
              pageControl.currentPage >= 0,
              pageControl.currentPage < pages.count else {
            return CGSize(width: width, height: height)
        }
        
        if let widgetPage = pages[pageControl.currentPage] as? WidgetPageViewController {
            let widgetSize = widgetPage.layoutWidgets()
            width = widgetSize.0
            height = max(widgetSize.1, Self.contentHeight)
        }
        
        return CGSize(width: width, height: height)
    }
    
    func clearWidgets() {
        specialPanelController?.clearWidgets()
        
        pageViewController.dataSource = nil
        pageViewController.delegate = nil
        widgetPages.forEach { $0.forEach {
            $0.delegate = nil
            $0.removeFromSuperview()
        } }
        for viewController in pageViewController.children {
            viewController.willMove(toParent: nil)
            viewController.view.removeFromSuperview()
            viewController.removeFromParent()
        }
        for viewController in pages {
            if let pageViewController = viewController as? WidgetPageViewController {
                pageViewController.widgetViews = []
            }
        }
        pages.removeAll()
        widgetPages.removeAll()
        currentActiveController = nil
        if !isHorizontal {
            pageViewController.dataSource = self
        }
        pageViewController.delegate = self
    }
    
    func updateWidgetPages(_ widgetPages: [[OABaseWidgetView]]) {
        guard let pageViewController else { return }
        pageViewController.dataSource = nil
        pageViewController.delegate = nil
        self.widgetPages = widgetPages
        if let context = appearanceModeContext {
            applyAppearanceModeOverrides(to: widgetPages,
                                         panel: context.panel,
                                         appMode: context.appMode,
                                         layoutMode: context.layoutMode)
        }
        widgetPages.forEach { $0.forEach { $0.delegate = self } }
        if isHorizontal {
            let vc = WidgetPageViewController()
            vc.simpleWidgetViews = widgetPages
            vc.isMultipleWidgetsInRow = true
            vc.isSpecial = isSpecial
            pages.append(vc)
        } else {
            let isHiddenPageControl = widgetPages.count <= 1
            for page in widgetPages {
                let vc = WidgetPageViewController()
                vc.widgetViews = page
                vc.isHiddenPageControl = isHiddenPageControl
                pages.append(vc)
            }
        }
        
        if pages.isEmpty {
            pages.append(UIViewController())
        }

        if let panelAppearance {
            for case let page as WidgetPageViewController in pages {
                page.applyAppearance(panelAppearance)
            }
        }

        // Set up the page control before calculating the selected page size.
        pageControl.numberOfPages = pages.count
        pageControl.currentPage = currentIndex
        pageControl.isHidden = pages.count <= 1 || isHorizontal
        pageViewController.scrollView?.isScrollEnabled = !pageControl.isHidden
        pageControlHeightConstraint.constant = pageControl.isHidden ? 0 : Self.controlHeight

        // A side panel can still have zero width after previously displaying no widgets
        // (for example, when leaving the Weather screen). Size it before UIPageViewController
        // installs the widget page to avoid laying out its required content at width zero.
        if !isHorizontal, let selectedPage = pages[currentIndex] as? WidgetPageViewController {
            selectedPage.loadViewIfNeeded()
            updateContainerSize()
        }

        pageViewController.setViewControllers([pages[currentIndex]], direction: .forward, animated: false) { [weak self] _ in
            DispatchQueue.main.async {
                self?.updateWidgetSizes()
            }
        }
        if !isHorizontal {
            pageViewController.dataSource = self
        }
        pageViewController.delegate = self

        currentActiveController = currentVisibleViewController(in: pageViewController)
        onWidgetPagesChanged?()
    }
    
    func hasWidgets() -> Bool {
        for page in widgetPages {
            for widget in page where !widget.isHidden {
                return true
            }
        }
        return false
    }
    
    func updateWidgetSizes() {
        if !isInTransition {
            updateContainerSize()
        }
    }

    func applyAppearance(_ appearance: ResolvedWidgetPanelAppearance) {
        panelAppearance = appearance
        specialPanelController?.applyAppearance(appearance)
        setupPageControl()
        pageContainerView.backgroundColor = appearance.backgroundColor
        for case let page as WidgetPageViewController in pages {
            page.applyAppearance(appearance)
        }
        for widget in widgetPages.flatMap({ $0 }) {
            widget.backgroundColor = appearance.backgroundColor
            widget.updatesSeparatorsColor(appearance.dividerColor)
        }
    }

    @objc(applyAppearanceModesForPanel:appMode:)
    func applyAppearanceModes(for panel: WidgetsPanel, appMode: OAApplicationMode) {
        specialPanelController?.applyAppearanceModes(for: panel, appMode: appMode)
        prepareAppearanceModes(for: panel, appMode: appMode)

        for case let widget as OATextInfoWidget in widgetPages.flatMap({ $0 }) where widget.isSimpleLayout {
            widget.configureSimpleLayout()
            widget.updateHeightConstraint(
                with: .equal,
                constant: WidgetSizeStyleObjWrapper.getMaxWidgetHeightFor(type: widget.widgetSizeStyle),
                priority: .defaultHigh
            )
        }
        for case let page as WidgetPageViewController in pages where page.isViewLoaded {
            page.layoutWidgets()
        }
    }

    @objc(prepareAppearanceModesForPanel:appMode:)
    func prepareAppearanceModes(for panel: WidgetsPanel, appMode: OAApplicationMode) {
        let layoutMode: ScreenLayoutMode? = OAAppSettings.sharedManager().useSeparateLayouts.get(appMode)
            ? .default(forAppMode: appMode)
            : nil
        prepareAppearanceModes(for: panel, appMode: appMode, layoutMode: layoutMode)
    }

    @nonobjc
    func prepareAppearanceModes(for panel: WidgetsPanel,
                                appMode: OAApplicationMode,
                                layoutMode: ScreenLayoutMode?) {
        specialPanelController?.prepareAppearanceModes(for: panel,
                                                       appMode: appMode,
                                                       layoutMode: layoutMode)
        appearanceModeContext = (panel, appMode, layoutMode)
        applyAppearanceModeOverrides(to: widgetPages,
                                     panel: panel,
                                     appMode: appMode,
                                     layoutMode: layoutMode)
    }
    
    // MARK: - Private Functions

    private func applyAppearanceModeOverrides(to widgetPages: [[OABaseWidgetView]],
                                              panel: WidgetsPanel,
                                              appMode: OAApplicationMode,
                                              layoutMode: ScreenLayoutMode?) {
        let settings = WidgetPanelAppearanceSettings(appMode: appMode, layoutMode: layoutMode)
        let sizeOverride = settings.sizeMode(for: panel).widgetSizeStyle.map {
            NSNumber(value: $0.rawValue)
        }
        let iconOverride: NSNumber?
        switch settings.iconMode(for: panel) {
        case .original: iconOverride = nil
        case .off: iconOverride = NSNumber(value: false)
        case .on: iconOverride = NSNumber(value: true)
        }

        for case let widget as OATextInfoWidget in widgetPages.flatMap({ $0 }) {
            widget.panelSizeStyleOverride = sizeOverride
            widget.panelIconVisibilityOverride = iconOverride
        }
    }
    
    private func setupViews() {
        view.layer.masksToBounds = true
        pageViewController = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: nil)
        if !isHorizontal {
            pageViewController.dataSource = self
        }
        pageViewController.delegate = self
        pageViewController.scrollView?.delegate = self
        pageContainerView.clipsToBounds = true
        
        // Add the container view to the view hierarchy
        view.addSubview(pageContainerView)
        
        // Set up constraints
        pageContainerView.translatesAutoresizingMaskIntoConstraints = false
        let pageContainerViewTrailingConstraint = pageContainerView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: isHorizontal ? 0 : -Self.borderWidth)
        pageContainerViewTrailingConstraint.priority = isHorizontal ? .required : UILayoutPriority(999)
        NSLayoutConstraint.activate([
            pageContainerView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: isHorizontal ? 0 : Self.borderWidth),
            pageContainerViewTrailingConstraint,
            pageContainerView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: isHorizontal ? 0 : Self.borderWidth),
            pageContainerView.heightAnchor.constraint(equalToConstant: Self.contentHeight)
        ])
        if !isHorizontal {
            let pageContainerViewBottomConstraint = pageContainerView.bottomAnchor.constraint(equalTo: pageControl.topAnchor)
            pageContainerViewBottomConstraint.priority = UILayoutPriority(999)
            pageContainerViewBottomConstraint.isActive = true
            pageContainerView.widthAnchor.constraint(equalToConstant: 0).isActive = true
        }
        
        // Add the page view controller as a child view controller
        addChild(pageViewController)
        pageContainerView.addSubview(pageViewController.view)
        pageViewController.didMove(toParent: self)
        
        // Set up constraints for the page view controller's view
        pageViewController.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            pageViewController.view.leadingAnchor.constraint(equalTo: pageContainerView.leadingAnchor),
            pageViewController.view.trailingAnchor.constraint(equalTo: pageContainerView.trailingAnchor),
            pageViewController.view.topAnchor.constraint(equalTo: pageContainerView.topAnchor),
            pageViewController.view.bottomAnchor.constraint(equalTo: pageContainerView.bottomAnchor)
        ])
    }
    
    private func setupPageControl() {
        let isNight = OAAppSettings.sharedManager().isAppMapNightMode
        pageControl.backgroundColor = UIColor(rgb: Int(isNight ? color_control_night : color_control_day))
        pageControl.currentPageIndicatorTintColor = isNight ? .mapButtonIconColorDefault.dark : .mapButtonIconColorDefault.light
        pageControl.pageIndicatorTintColor = UIColor(rgb: Int(isNight ? color_icon_inactive_night : color_icon_inactive))
    }
    
    private func updateContainerSize() {
        guard UIApplication.shared.mainScene != nil else { return }
        let contentSize = calculateContentSize()
        let sidePanelWidth = hasWidgets() ? contentSize.width + Self.borderWidth * 2 : 0
        let mapHudViewController = OARootViewController.instance().mapPanel.hudViewController
        let isHostedInMapHud = parent === mapHudViewController
        if isHostedInMapHud, self == mapHudViewController?.mapInfoController?.leftPanelController {
            mapHudViewController?.leftWidgetsViewWidthConstraint.constant = sidePanelWidth
        } else if isHostedInMapHud, self == mapHudViewController?.mapInfoController?.rightPanelController {
            mapHudViewController?.rightWidgetsViewWidthConstraint.constant = sidePanelWidth
        } else if isHostedInMapHud, self == mapHudViewController?.mapInfoController?.topPanelController.specialPanelController {
            mapHudViewController?.middleWidgetsViewWidthConstraint.constant = contentSize.width
            mapHudViewController?.middleWidgetsViewHeightConstraint.constant = contentSize.height
        }
        
        // Update the height constraint of the container view
        for constraint in pageContainerView.constraints where constraint.firstItem === pageContainerView {
            switch constraint.firstAttribute {
            case .height:
                constraint.constant = contentSize.height
            case .width:
                constraint.constant = contentSize.width
            default:
                break
            }
        }
        view.isHidden = !hasWidgets()
        view.layoutIfNeeded()
    }
    
    @objc private func onDayNightModeChanged() {
        DispatchQueue.main.async {
            self.setupPageControl()
        }
    }
    
    // MARK: - @IBAction's
    
    @IBAction private func pageControlTapped(_ sender: Any) {
        guard let pageControl = sender as? UIPageControl else { return }
        let selectedPage = pageControl.currentPage
        pageViewController.setViewControllers([pages[selectedPage]], direction: selectedPage > currentIndex ? .forward : .reverse, animated: true) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.updateContainerSize()
                self.onCurrentPageChanged?()
            }
        }
    }

    deinit {
        dayNightObserver.detach()
    }
}

// MARK: - OAWidgetListener
extension WidgetPanelViewController {
    func widgetChanged(_ widget: OABaseWidgetView?) {
        updateWidgetSizes()
    }
    
    func widgetVisibilityChanged(_ widget: OABaseWidgetView, visible: Bool) {
        updateWidgetSizes()
        delegate?.onPanelSizeChanged()
    }
    
    func widgetClicked(_ widget: OABaseWidgetView) {
        updateWidgetSizes()
    }
}

// MARK: - UIScrollViewDelegate
extension WidgetPanelViewController: UIScrollViewDelegate {
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        isInTransition = true
    }
    
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            updateVisibleController()
            isInTransition = false
        }
    }
    
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        updateVisibleController()
        isInTransition = false
    }
    
    func currentVisibleViewController(in pageViewController: UIPageViewController) -> UIViewController? {
        guard let scrollView = pageViewController.view.subviews.first(where: { $0 is UIScrollView }) as? UIScrollView else {
            return nil
        }
        
        let visibleRect = CGRect(origin: scrollView.contentOffset, size: scrollView.bounds.size)
        let visiblePoint = CGPoint(x: visibleRect.midX, y: visibleRect.midY)
        
        for vc in pageViewController.children {
            let convertedPoint = vc.view.convert(visiblePoint, from: scrollView)
            if vc.view.bounds.contains(convertedPoint) {
                return vc
            }
        }
        
        return nil
    }
    
    private func updateVisibleController() {
        guard let visibleVC = currentVisibleViewController(in: pageViewController) else { return }
        guard visibleVC !== currentActiveController else { return }
        
        currentActiveController = visibleVC
        if let index = pages.firstIndex(of: visibleVC) {
            pageControl.currentPage = index
            updateContainerSize()
            onCurrentPageChanged?()
            OARootViewController.instance().mapPanel?.hudViewController?.mapHudLayout.updateButtons()
        }
    }
}

// MARK: - UIPageViewControllerDelegate
extension WidgetPanelViewController: UIPageViewControllerDelegate {
    func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
        isInTransition = true
    }
    
    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        guard completed, let currentVC = pageViewController.viewControllers?.first, pages.contains(currentVC) else { return }
        isInTransition = false
    }
}

// MARK: - UIPageViewControllerDataSource

extension WidgetPanelViewController: UIPageViewControllerDataSource {
    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerBefore viewController: UIViewController) -> UIViewController? {
        guard let index = pages.firstIndex(of: viewController), index > 0 else { return nil }
        return pages[index - 1]
    }
    
    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerAfter viewController: UIViewController) -> UIViewController? {
        guard let index = pages.firstIndex(of: viewController), index < pages.count - 1 else { return nil }
        return pages[index + 1]
    }
}
