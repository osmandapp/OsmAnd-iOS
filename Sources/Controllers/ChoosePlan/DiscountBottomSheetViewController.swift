import UIKit

final class DiscountBottomSheetViewController: UIViewController {
    private static let contentDetent = UISheetPresentationController.Detent.Identifier("discountContent")

    @objc var onOpen: (() -> Void)?

    private let saleTitle: String
    private let message: String
    private let discount: String
    private let buttonTitle: String
    private let campaignBackgroundColor: UIColor?
    private let titleColor: UIColor?
    private let descriptionColor: UIColor?
    private let buttonTitleColor: UIColor?
    private let icon: UIImage?
    private let product: OAProduct?
    private let isPro: Bool

    private let backgroundImageView = UIImageView(image: .imgBannerContours)
    private let marketingScroll = UIScrollView()
    private let purchaseScroll = UIScrollView()
    private let body = UIStackView()
    private let marketing = UIStackView()
    private let header = UIStackView()
    private let productHeader = UIStackView()
    private let purchase = UIStackView()
    private let productTitle = UILabel()
    private let cancellationLabel = UILabel()
    private let learnMore = UIButton(type: .system)
    private let featuresContainer = UIView()
    private let pricesContainer = UIView()
    private let discountBadge = SaleBadgeLabel()
    private lazy var purchaseRow: OAPlanTypeCardRow = OAPlanTypeCardRow(type: .EOAPlanTypePurchase)

    private lazy var iconView = UIImageView(image: icon)
    private lazy var iconWidth = iconView.widthAnchor.constraint(equalToConstant: 66)
    private lazy var iconHeight = iconView.heightAnchor.constraint(equalToConstant: 66)
    private lazy var marketingColumnHeight = marketingScroll.heightAnchor.constraint(equalTo: body.heightAnchor)
    private lazy var marketingHeight = marketingScroll.heightAnchor.constraint(equalToConstant: 0)
    private lazy var bodyBottom = body.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
    private lazy var purchaseHeight = purchaseScroll.heightAnchor.constraint(equalToConstant: 0)
    private lazy var featuresHeight = featuresContainer.heightAnchor.constraint(equalToConstant: 0)
    private lazy var pricesHeight = pricesContainer.heightAnchor.constraint(equalToConstant: 0)
    private var features = [OAFeature]()
    private var featureChips = [UIView]()
    private var featureLabels = [UILabel]()
    private var priceRows = [OAPlanTypeCardRow]()
    private var buttonPressCanceled = false
    private var selectedIndex: Int
    private var contentSheetHeight: CGFloat = 0

    private var hidesOverlappingStatusBar = false

    override var prefersStatusBarHidden: Bool {
        hidesOverlappingStatusBar || super.prefersStatusBarHidden
    }

    @available(iOS 27.1, *)
    override var preferredVerticalBarBehavior: UIVerticalBarBehavior {
        .disabled
    }

    @objc init(saleTitle: String,
               description: String,
               discount: String,
               product: OAProduct?,
               icon: UIImage?,
               buttonTitle: String,
               backgroundColor: UIColor?,
               titleColor: UIColor?,
               descriptionColor: UIColor?,
               buttonTitleColor: UIColor?) {
        self.saleTitle = saleTitle
        message = description
        self.discount = discount
        self.buttonTitle = buttonTitle
        campaignBackgroundColor = backgroundColor
        self.titleColor = titleColor
        self.descriptionColor = descriptionColor
        self.buttonTitleColor = buttonTitleColor
        let subscription = product as? OASubscription
        isPro = subscription.map { OAIAPHelper.isOsmAndProSubscription($0) } ?? false
        let isMaps = subscription.map { OAIAPHelper.isMapsSubscription($0) } ?? false
        self.product = isPro || isMaps || OAIAPHelper.isFullVersion(product) ? product : nil
        selectedIndex = isPro ? 1 : 0
        self.icon = icon
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if product == nil, let campaignBackgroundColor {
            navigationController?.overrideUserInterfaceStyle = OAUtilities.isColorBright(campaignBackgroundColor) ? .light : .dark
            view.backgroundColor = campaignBackgroundColor
            backgroundImageView.isHidden = true
        } else {
            view.backgroundColor = .groupBg
        }
        navigationItem.leftBarButtonItem = UIBarButtonItem(image: .icNavbarClose, style: .plain, target: self, action: #selector(close))
        navigationItem.leftBarButtonItem?.accessibilityLabel = localizedString("shared_string_close")
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: localizedString("restore_purchase"), style: .plain, target: self, action: #selector(restore))
        navigationController?.navigationBar.tintColor = .iconColorActive

        configureBody()
        configureHeader()
        configureFeatures()
        configurePurchase()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(productsRequested), name: .OAIAPProductsRequestSucceed, object: nil)
        center.addObserver(self, selector: #selector(purchasesChanged), name: .OAIAPProductPurchased, object: nil)
        center.addObserver(self, selector: #selector(purchasesChanged), name: .OAIAPProductsRestored, object: nil)
        center.addObserver(self, selector: #selector(saleUpdated), name: .OADiscountInfoUpdated, object: nil)
        if OAUtilities.isPhoneDuo() {
            center.addObserver(self, selector: #selector(updateStatusBar), name: Notification.Name(ScreenOrientationHelper.unfoldedScreenChangedKey), object: nil)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard #available(iOS 16.0, *), let sheet = navigationController?.sheetPresentationController else { return }
        sheet.prefersScrollingExpandsWhenScrolledToEdge = false
        let identifier = Self.contentDetent
        guard sheet.detents.first?.identifier != identifier else { return }
        sheet.detents = [.custom(identifier: identifier) { [weak self] context in
            guard let height = self?.contentSheetHeight, height > 0 else { return context.maximumDetentValue }
            return min(height, context.maximumDetentValue)
        }, .large()]
        sheet.selectedDetentIdentifier = identifier
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateStatusBar()
        let windowHeight = view.window?.bounds.height ?? view.bounds.height
        let compact = windowHeight < 750
        let columns = product != nil && view.bounds.width >= 600 && windowHeight < 500
        let axis: NSLayoutConstraint.Axis = columns ? .horizontal : .vertical
        if body.axis != axis {
            body.axis = axis
            body.distribution = columns ? .fillEqually : .fill
            body.alignment = columns ? .center : .fill
            marketingColumnHeight.isActive = columns
            marketingHeight.isActive = !columns
            bodyBottom.isActive = columns
            marketingScroll.setContentOffset(.zero, animated: false)
        }
        productHeader.axis = compact ? .horizontal : .vertical
        productHeader.spacing = compact ? 8 : 12
        header.spacing = compact ? 4 : 12
        marketing.spacing = compact ? 8 : 16
        iconWidth.constant = compact ? 40 : 66
        iconHeight.constant = iconWidth.constant
        productTitle.font = .preferredFont(forTextStyle: compact ? .title2 : .largeTitle)
        let font = UIFont.preferredFont(forTextStyle: compact ? .subheadline : .body)
        featureLabels.forEach { $0.font = font }
        learnMore.titleLabel?.font = font
        body.layoutIfNeeded()
        let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        layoutFeatures(rtl: rtl)
        layoutPrices(compact: compact, rtl: rtl)
        updateSheetHeight(columns: columns)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        backgroundImageView.alpha = traitCollection.userInterfaceStyle == .dark ? 0.6 : 0.2
        priceRows.forEach { $0.updateSelected($0.tag == selectedIndex) }
    }

    private func configureBody() {
        backgroundImageView.translatesAutoresizingMaskIntoConstraints = false
        backgroundImageView.contentMode = .scaleAspectFill
        backgroundImageView.clipsToBounds = true
        backgroundImageView.alpha = traitCollection.userInterfaceStyle == .dark ? 0.6 : 0.2
        view.addSubview(backgroundImageView)
        body.axis = .vertical
        body.spacing = 8
        body.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(body)
        body.addArrangedSubview(marketingScroll)
        body.addArrangedSubview(purchaseScroll)
        configureScrollContent(marketing, in: marketingScroll, inset: 12)
        configureScrollContent(purchase, in: purchaseScroll, inset: 0)
        purchase.spacing = 8
        purchase.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 0)
        purchase.isLayoutMarginsRelativeArrangement = true
        purchase.insetsLayoutMarginsFromSafeArea = false
        purchase.setContentHuggingPriority(.required, for: .vertical)
        purchase.setContentCompressionResistancePriority(.required, for: .vertical)
        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            backgroundImageView.topAnchor.constraint(equalTo: view.topAnchor),
            backgroundImageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backgroundImageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            backgroundImageView.heightAnchor.constraint(equalToConstant: 300),
            body.topAnchor.constraint(equalTo: safeArea.topAnchor),
            body.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            body.bottomAnchor.constraint(lessThanOrEqualTo: safeArea.bottomAnchor),
            marketingHeight, purchaseHeight
        ])
    }

    private func configureScrollContent(_ stack: UIStackView, in scroll: UIScrollView, inset: CGFloat) {
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        let guide = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: inset),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -inset),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])
    }

    private func configureLabel(_ label: UILabel, text: String, style: UIFont.TextStyle) {
        label.text = text
        label.font = .preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.textColor = .textColorPrimary
    }

    private func configureHeader() {
        header.axis = .vertical
        header.alignment = .center
        header.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)
        header.isLayoutMarginsRelativeArrangement = true
        header.insetsLayoutMarginsFromSafeArea = false
        productHeader.axis = .vertical
        productHeader.alignment = .center
        iconView.contentMode = .scaleAspectFit
        productHeader.addArrangedSubview(iconView)
        NSLayoutConstraint.activate([iconWidth, iconHeight])
        configureLabel(productTitle, text: product?.localizedTitle ?? saleTitle, style: .largeTitle)
        productTitle.textAlignment = .center
        productTitle.accessibilityTraits = .header
        let campaignTitle: UILabel
        if product != nil {
            iconView.image = isPro ? .icCustomOsmandProLogoColored : .icCustomOsmandMapsPlus
            productHeader.addArrangedSubview(productTitle)
            campaignTitle = UILabel()
            configureLabel(campaignTitle, text: saleTitle, style: .headline)
        } else {
            campaignTitle = productTitle
            productTitle.textColor = titleColor ?? .textColorPrimary
        }
        campaignTitle.textAlignment = .center
        discountBadge.text = discount
        discountBadge.isHidden = discount.isEmpty
        let campaign = UIStackView(arrangedSubviews: [campaignTitle, discountBadge])
        campaign.alignment = .center
        campaign.spacing = 6
        header.addArrangedSubview(productHeader)
        header.addArrangedSubview(campaign)
        for stack in [productHeader, campaign] {
            stack.widthAnchor.constraint(lessThanOrEqualTo: header.layoutMarginsGuide.widthAnchor).isActive = true
        }
        marketing.addArrangedSubview(header)
    }

    private func configureFeatures() {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        stack.directionalLayoutMargins = header.directionalLayoutMargins
        stack.isLayoutMarginsRelativeArrangement = true
        stack.insetsLayoutMarginsFromSafeArea = false
        marketing.addArrangedSubview(stack)
        learnMore.setTitle(buttonTitle.isEmpty ? localizedString("shared_string_learn_more") : buttonTitle, for: .normal)
        learnMore.titleLabel?.adjustsFontForContentSizeCategory = true
        learnMore.titleLabel?.numberOfLines = 0
        learnMore.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        learnMore.addTarget(self, action: #selector(openDetails), for: .touchUpInside)
        guard product != nil else {
            if !message.isEmpty {
                let label = UILabel()
                configureLabel(label, text: message, style: .body)
                label.textColor = descriptionColor ?? .textColorPrimary
                stack.addArrangedSubview(label)
            }
            if onOpen != nil {
                if let buttonTitleColor {
                    learnMore.setTitleColor(buttonTitleColor, for: .normal)
                }
                stack.addArrangedSubview(learnMore)
            }
            return
        }
        stack.addArrangedSubview(featuresContainer)
        featuresHeight.isActive = true
        if isPro {
            features = [.osmand_CLOUD(), .hourly_MAP_UPDATES(), OAIAPHelper.isMapsPlusAvailable() ? .relief_3D() : .unlimited_MAP_DOWNLOADS(), .vehiclemetrics()]
        } else {
            features = [.unlimited_MAP_DOWNLOADS(), .carplay(), .osmand_CLOUD(), .terrain()]
        }
        for (index, feature) in features.enumerated() {
            addFeature(feature, at: index)
        }
        let learnMoreChip = UIStackView(arrangedSubviews: [learnMore])
        featuresContainer.addSubview(learnMoreChip)
        featureChips.append(learnMoreChip)
    }

    private func addFeature(_ feature: OAFeature, at index: Int) {
        let isSettingsSync = !isPro && feature == .osmand_CLOUD()
        let title: String
        if isSettingsSync {
            title = localizedString("sale_feature_settings_favorites_sync")
        } else if !isPro && feature == .terrain() {
            title = localizedString("sale_feature_hillshade_contour_lines")
        } else {
            title = feature.getListTitle()
        }
        let image = UIImageView(image: feature.getIcon())
        image.contentMode = .scaleAspectFit
        NSLayoutConstraint.activate([image.widthAnchor.constraint(equalToConstant: 24), image.heightAnchor.constraint(equalToConstant: 24)])
        let label = UILabel()
        configureLabel(label, text: title, style: .body)
        let chip = UIStackView(arrangedSubviews: [image, label])
        chip.alignment = .center
        chip.spacing = 8
        chip.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9)
        chip.isLayoutMarginsRelativeArrangement = true
        chip.insetsLayoutMarginsFromSafeArea = false
        chip.backgroundColor = .buttonBgColorSecondary
        chip.layer.cornerRadius = 8
        chip.tag = index
        chip.isAccessibilityElement = true
        chip.accessibilityTraits = .button
        chip.accessibilityLabel = title
        let action = isSettingsSync ? #selector(showSettingsSyncInfo) : #selector(openFeature(_:))
        chip.addGestureRecognizer(UITapGestureRecognizer(target: self, action: action))
        featuresContainer.addSubview(chip)
        featureChips.append(chip)
        featureLabels.append(label)
    }

    private func configurePurchase() {
        purchase.addArrangedSubview(pricesContainer)
        pricesHeight.isActive = true
        purchaseScroll.isHidden = product == nil
        guard product != nil else { return }
        configureLabel(cancellationLabel, text: localizedString("subscription_cancel_description"), style: .footnote)
        cancellationLabel.textAlignment = .center
        cancellationLabel.textColor = .textColorSecondary
        purchase.addArrangedSubview(cancellationLabel)
        purchaseRow.delegate = self
        pricesContainer.addSubview(purchaseRow)
        updateProducts()
    }

    private func updateProducts() {
        guard product != nil, let helper = OAIAPHelper.sharedInstance() else { return }
        let products: [OAProduct] = isPro ? [helper.proMonthly, helper.proAnnually] : [helper.mapsAnnually, helper.mapsFull]
        if priceRows.isEmpty {
            for index in products.indices {
                guard let row = OAPlanTypeCardRow(type: .EOAPlanTypeChooseSubscription) else { continue }
                row.tag = index
                row.delegate = self
                pricesContainer.addSubview(row)
                priceRows.append(row)
            }
        }
        for row in priceRows {
            row.updateInfo(products[row.tag], selectedFeature: nil, selected: row.tag == selectedIndex)
        }
        updatePurchaseProduct(products[selectedIndex])
    }

    private func updatePurchaseProduct(_ product: OAProduct) {
        purchaseRow.updateInfo(product, selectedFeature: nil, selected: false)
        cancellationLabel.isHidden = !(product is OASubscription)
        view.setNeedsLayout()
    }

    private func layoutFeatures(rtl: Bool) {
        let width = max(0, marketingScroll.bounds.width - 40)
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for chip in featureChips {
            let chipWidth = min(chip.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width, width)
            let height = max(44, fittingHeight(of: chip, width: chipWidth))
            if x > 0 && x + chipWidth > width {
                y += rowHeight + 8
                x = 0
                rowHeight = 0
            }
            chip.frame = CGRect(x: rtl ? width - x - chipWidth : x, y: y, width: chipWidth, height: height)
            rowHeight = max(rowHeight, height)
            x += chipWidth + 8
        }
        updateHeight(featuresHeight, to: y + rowHeight)
    }

    private func layoutPrices(compact: Bool, rtl: Bool) {
        pricesContainer.transform = rtl ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        guard product != nil else { return }
        var y: CGFloat = 0
        for row in priceRows + [purchaseRow] {
            row.compact = compact
            y += row.updateFrame(y, width: purchaseScroll.bounds.width) + 8
        }
        updateHeight(pricesHeight, to: y)
    }

    private func fittingHeight(of content: UIView, width: CGFloat) -> CGFloat {
        content.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                        withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
    }

    private func updateHeight(_ constraint: NSLayoutConstraint, to height: CGFloat) {
        if abs(constraint.constant - height) > 0.5 {
            constraint.constant = height
        }
    }

    private func updateSheetHeight(columns: Bool) {
        marketing.layoutIfNeeded()
        purchase.layoutIfNeeded()
        let purchaseContentHeight = product == nil ? 0 : fittingHeight(of: purchase, width: purchaseScroll.bounds.width)
        let marketingContentHeight = fittingHeight(of: marketing, width: marketingScroll.bounds.width) + 24
        let bodyHeight = view.bounds.height - view.safeAreaInsets.top - view.safeAreaInsets.bottom
        let reservedHeight = columns ? 0 : min(140, bodyHeight * 0.35)
        let visiblePurchaseHeight = min(purchaseContentHeight, max(0, bodyHeight - reservedHeight))
        updateHeight(purchaseHeight, to: visiblePurchaseHeight)
        if !columns {
            updateHeight(marketingHeight, to: min(marketingContentHeight, max(0, bodyHeight - visiblePurchaseHeight - body.spacing)))
        }
        let spacing = product == nil ? 0 : body.spacing
        let height = columns ? max(marketingContentHeight, purchaseContentHeight) : marketingContentHeight + purchaseContentHeight + spacing
        let sheetHeight = ceil(height + view.safeAreaInsets.top)
        if abs(contentSheetHeight - sheetHeight) > 0.5 {
            contentSheetHeight = sheetHeight
            if #available(iOS 16.0, *) { navigationController?.sheetPresentationController?.invalidateDetents() }
        }
    }

    private func presentPlan(_ controller: OAChoosePlanViewController) {
        controller.showsCloseButton = true
        let navigation = UINavigationController(rootViewController: controller)
        navigation.isNavigationBarHidden = true
        present(navigation, animated: true)
    }

    @objc private func productsRequested() {
        DispatchQueue.main.async { self.updateProducts() }
    }

    @objc private func purchasesChanged() {
        guard product != nil else { return }
        DispatchQueue.main.async {
            if OAIAPHelper.isOsmAndProAvailable() || (!self.isPro && OAIAPHelper.isMapsPlusAvailable()) {
                self.close()
            }
        }
    }

    @objc private func saleUpdated() {
        let discount = OADiscountHelper.instance().currentSaleDiscount ?? ""
        discountBadge.text = discount
        discountBadge.isHidden = discount.isEmpty
    }

    @objc private func updateStatusBar() {
        guard #available(iOS 27.1, *), OAUtilities.isPhoneDuo(), let window = viewIfLoaded?.window else { return }
        let hidden = window.bounds.height > window.bounds.width && !ScreenOrientationHelper.sharedInstance.isUnfoldedScreen()
        guard hidesOverlappingStatusBar != hidden else { return }
        hidesOverlappingStatusBar = hidden
        navigationController?.setNeedsStatusBarAppearanceUpdate()
    }

    @objc private func close() {
        dismiss(animated: true)
    }

    @objc private func restore() {
        _ = OARootViewController.instance().requestProducts(withProgress: true, reload: true, restorePurchases: true)
    }

    @objc private func openFeature(_ recognizer: UITapGestureRecognizer) {
        guard let index = recognizer.view?.tag, features.indices.contains(index) else { return }
        presentPlan(OAChoosePlanViewController(feature: features[index]))
    }

    @objc private func showSettingsSyncInfo() {
        let alert = UIAlertController(title: localizedString("sale_feature_settings_favorites_sync"),
                                      message: localizedString("free_favorites_backup_description"),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: localizedString("shared_string_close"), style: .cancel))
        present(alert, animated: true)
    }

    @objc private func openDetails() {
        if let product {
            presentPlan(OAChoosePlanViewController(product: product, type: .EOAChooseSubscription))
        } else {
            dismiss(animated: true, completion: onOpen)
        }
    }
}

extension DiscountBottomSheetViewController: OAPlanTypeCardRowDelegate {
    func onPlanTypeSelected(_ tag: Int, type: OAPlanTypeCardRowType, state: UIGestureRecognizer.State, subscription: OAProduct?) {
        switch state {
        case .began, .cancelled, .failed:
            buttonPressCanceled = false
        case .changed:
            buttonPressCanceled = true
        case .ended:
            defer { buttonPressCanceled = false }
            guard !buttonPressCanceled, let subscription else { return }
            if type == .EOAPlanTypeChooseSubscription {
                selectedIndex = tag
                priceRows.forEach { $0.updateSelected($0.tag == tag) }
                updatePurchaseProduct(subscription)
            } else if type == .EOAPlanTypePurchase {
                _ = OARootViewController.instance().buy(subscription, showProgress: true)
            }
        default:
            break
        }
    }
}
