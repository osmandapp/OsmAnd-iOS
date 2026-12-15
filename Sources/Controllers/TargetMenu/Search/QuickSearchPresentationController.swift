//
//  QuickSearchPresentationController.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

final class QuickSearchTransitioningDelegate: NSObject, UIViewControllerTransitioningDelegate {
    var onOutsideTouch: (() -> Void)?

    func presentationController(forPresented presented: UIViewController,
                                presenting: UIViewController?,
                                source: UIViewController) -> UIPresentationController? {
        let presentationController = QuickSearchPresentationController(presentedViewController: presented, presenting: presenting)
        presentationController.onOutsideTouch = onOutsideTouch
        return presentationController
    }

    func animationController(forPresented presented: UIViewController,
                             presenting: UIViewController,
                             source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        QuickSearchPresentationController.isSidePanel(in: presenting.view.window ?? source.view.window) ? QuickSearchSidePanelAnimator(presenting: true) : nil
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        (dismissed.presentationController as? QuickSearchPresentationController)?.isSidePanel == true ? QuickSearchSidePanelAnimator(presenting: false) : nil
    }
}

final class QuickSearchSidePanelAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    private static let duration: TimeInterval = 0.2

    private let presenting: Bool

    init(presenting: Bool) {
        self.presenting = presenting
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        Self.duration
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        guard let controller = transitionContext.viewController(forKey: presenting ? .to : .from),
              let view = transitionContext.view(forKey: presenting ? .to : .from) ?? controller.view else {
            transitionContext.completeTransition(false)
            return
        }
        let containerView = transitionContext.containerView
        let shownFrame = presenting ? transitionContext.finalFrame(for: controller) : view.frame
        let isRTL = containerView.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let hiddenFrame = shownFrame.offsetBy(dx: isRTL ? shownFrame.width : -shownFrame.width, dy: 0)
        if presenting {
            containerView.addSubview(view)
            view.frame = hiddenFrame
        }
        UIView.animate(withDuration: transitionDuration(using: transitionContext), delay: 0, options: .curveEaseInOut) {
            view.frame = self.presenting ? shownFrame : hiddenFrame
        } completion: { _ in
            let completed = !transitionContext.transitionWasCancelled
            if !self.presenting && completed {
                view.removeFromSuperview()
            }
            transitionContext.completeTransition(completed)
        }
    }
}

final class QuickSearchPresentationController: UIPresentationController, UIGestureRecognizerDelegate {
    private static let shadowOpacity: Float = 0.2
    private static let shadowRadius: CGFloat = 8

    var onOutsideTouch: (() -> Void)?

    private lazy var outsideTouchRecognizer: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer()
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        return recognizer
    }()
    private weak var touchWindow: UIWindow?

    var isSidePanel: Bool {
        guard let containerView, let window = containerView.window else { return false }
        return containerView.frame.width < window.bounds.width
    }

    override var shouldRemovePresentersView: Bool {
        false
    }

    override var frameOfPresentedViewInContainerView: CGRect {
        CGRect(origin: .zero, size: panelFrame().size)
    }

    override func presentationTransitionWillBegin() {
        super.presentationTransitionWillBegin()
        guard let containerView else { return }
        containerView.autoresizingMask = []
        containerView.frame = panelFrame()
        updateShadow()
    }

    override func presentationTransitionDidEnd(_ completed: Bool) {
        super.presentationTransitionDidEnd(completed)
        if completed {
            addOutsideTouchRecognizer()
        }
    }

    override func dismissalTransitionWillBegin() {
        super.dismissalTransitionWillBegin()
        removeOutsideTouchRecognizer()
    }

    override func dismissalTransitionDidEnd(_ completed: Bool) {
        super.dismissalTransitionDidEnd(completed)
        if !completed {
            addOutsideTouchRecognizer()
        }
    }

    override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        guard let containerView else { return }
        let frame = panelFrame()
        if containerView.frame != frame {
            containerView.frame = frame
        }
        guard presentedViewController.transitionCoordinator == nil else { return }
        presentedView?.frame = CGRect(origin: .zero, size: frame.size)
        updateShadow()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate { [weak self] _ in
            guard let self, let containerView = self.containerView else { return }
            let frame = self.panelFrame(for: size)
            containerView.frame = frame
            self.presentedView?.frame = CGRect(origin: .zero, size: frame.size)
            self.updateShadow()
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let view = touch.view, isMapControlOutsidePanel(view) {
            DispatchQueue.main.async { [weak self] in
                self?.onOutsideTouch?()
            }
        }
        return false
    }

    private func panelFrame() -> CGRect {
        guard let window = containerView?.window else { return containerView?.bounds ?? .zero }
        return panelFrame(for: window.bounds.size)
    }

    private func panelFrame(for size: CGSize) -> CGRect {
        let isRTL = containerView?.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let insets = containerView?.window?.safeAreaInsets ?? .zero
        return Self.sidePanelFrame(for: size, insets: insets, isRTL: isRTL) ?? CGRect(origin: .zero, size: size)
    }

    static func isSidePanel(in window: UIWindow?) -> Bool {
        guard let window else { return false }
        return sidePanelFrame(for: window.bounds.size,
                              insets: window.safeAreaInsets,
                              isRTL: window.effectiveUserInterfaceLayoutDirection == .rightToLeft) != nil
    }

    private static func sidePanelFrame(for size: CGSize, insets: UIEdgeInsets, isRTL: Bool) -> CGRect? {
        guard let width = panelWidth(for: size, sideInset: isRTL ? insets.right : insets.left), width < size.width else { return nil }
        return CGRect(x: isRTL ? size.width - width : 0, y: 0, width: width, height: size.height)
    }

    private static func panelWidth(for size: CGSize, sideInset: CGFloat) -> CGFloat? {
        guard !OAUtilities.isWindowed() else { return nil }
        let isLandscape = size.width > size.height
        if OAUtilities.isIPad() {
            return CGFloat(isLandscape ? kInfoViewLandscapeWidthPad : kInfoViewPortraitWidthPad) + sideInset
        }
        return isLandscape ? CGFloat(kInfoViewLandscapeWidth) + sideInset : nil
    }

    private func updateShadow() {
        guard let layer = presentedView?.layer, let containerView else { return }
        let size = containerView.frame.size
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = .zero
        layer.shadowRadius = Self.shadowRadius
        layer.shadowOpacity = isSidePanel ? Self.shadowOpacity : 0
        layer.shadowPath = isSidePanel ? UIBezierPath(rect: CGRect(origin: .zero, size: size)).cgPath : nil
    }

    private func addOutsideTouchRecognizer() {
        guard touchWindow == nil, let window = containerView?.window else { return }
        window.addGestureRecognizer(outsideTouchRecognizer)
        touchWindow = window
    }

    private func removeOutsideTouchRecognizer() {
        touchWindow?.removeGestureRecognizer(outsideTouchRecognizer)
        touchWindow = nil
    }

    private func isMapControlOutsidePanel(_ view: UIView) -> Bool {
        guard presentedViewController.presentedViewController == nil,
              let mapPanel = OARootViewController.instance()?.mapPanel,
              let mapPanelView = mapPanel.viewIfLoaded,
              view.isDescendant(of: mapPanelView) else { return false }
        if let mapView = mapPanel.mapViewController.viewIfLoaded, view.isDescendant(of: mapView) {
            return false
        }
        if let hud = mapPanel.hudViewController {
            let mapOnlyButtons: [UIView?] = [hud.zoomInButton, hud.zoomOutButton, hud.mapModeButton, hud.compassButton]
            if mapOnlyButtons.contains(where: { button in button.map { view.isDescendant(of: $0) } ?? false }) {
                return false
            }
        }
        return true
    }
}
