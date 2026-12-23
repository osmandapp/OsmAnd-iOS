import SafariServices
import UIKit

final class AnalyticsConsentViewController: UITableViewController, UITextViewDelegate {
    private enum Row: Int, CaseIterable {
        case downloads
        case usage
    }

    private let allowButton = UIButton(type: .system)
    private let policyView = UITextView()
    private var onDecision: (() -> Void)?
    private var downloads = AnalyticsConsent.initialSelection(for: OAAppSettings.sharedManager().sendAnonymousMapDownloadsData)
    private var usage = AnalyticsConsent.initialSelection(for: OAAppSettings.sharedManager().sendAnonymousAppUsageData)
    private var contentHeight: CGFloat = 0

    @objc static func present(from presenter: UIViewController, onDecision: (() -> Void)? = nil) {
        let controller = AnalyticsConsentViewController(style: .insetGrouped)
        controller.onDecision = onDecision
        let navigation = UINavigationController(rootViewController: controller)
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.prefersGrabberVisible = false
            sheet.preferredCornerRadius = 20
            sheet.prefersScrollingExpandsWhenScrolledToEdge = false
            controller.configureDetents(sheet)
        }
        presenter.present(navigation, animated: true) {
            AnalyticsConsent.recordPresentation()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = localizedString("settings_privacy_and_security_desc")
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: localizedString("later"), style: .plain, target: self, action: #selector(notNow))
        navigationItem.leftBarButtonItem?.tintColor = .label
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactAppearance = appearance
        tableView.backgroundColor = sheetColor(.systemGroupedBackground)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 84
        tableView.sectionFooterHeight = 8
        tableView.allowsSelection = false
        let reuseIdentifier = OASwitchTableViewCell.reuseIdentifier
        tableView.register(UINib(nibName: reuseIdentifier, bundle: nil), forCellReuseIdentifier: reuseIdentifier)
        tableView.tableHeaderView = makeHeader()
        tableView.tableFooterView = makeFooter()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard tableView.bounds.width > 0 else { return }
        if let header = tableView.tableHeaderView, resize(header) {
            tableView.tableHeaderView = header
        }
        tableView.tableFooterView?.directionalLayoutMargins = tableView.directionalLayoutMargins
        if let footer = tableView.tableFooterView, resize(footer) {
            tableView.tableFooterView = footer
        }
        let requiredHeight = ceil(tableView.contentSize.height + tableView.adjustedContentInset.top)
        let fits = requiredHeight <= tableView.bounds.height
        let bottomInset = fits ? tableView.safeAreaInsets.bottom : 0
        if tableView.contentInset.bottom != -bottomInset {
            tableView.contentInset.bottom = -bottomInset
        }
        let height = requiredHeight - bottomInset
        guard height > 0, contentHeight != height else { return }
        contentHeight = height
        if #available(iOS 16.0, *) {
            navigationController?.sheetPresentationController?.invalidateDetents()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard isViewLoaded, previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory else { return }
        configurePolicy()
        tableView.reloadData()
        if let sheet = navigationController?.sheetPresentationController {
            configureDetents(sheet)
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        Row.allCases.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        localizedString("choose_data_to_share")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let row = Row(rawValue: indexPath.row),
              let cell = tableView.dequeueReusableCell(withIdentifier: OASwitchTableViewCell.reuseIdentifier, for: indexPath) as? OASwitchTableViewCell else {
            return UITableViewCell()
        }
        cell.backgroundColor = sheetColor(.secondarySystemGroupedBackground)
        cell.leftIconVisibility(false)
        cell.descriptionVisibility(true)
        cell.titleLabel.textColor = .label
        cell.descriptionLabel.textColor = .secondaryLabel
        switch row {
        case .downloads:
            cell.titleLabel.text = localizedString("downloaded_maps")
            cell.descriptionLabel.text = localizedString("downloaded_maps_collect_descr")
            cell.switchView.isOn = downloads
        case .usage:
            cell.titleLabel.text = localizedString("visited_screens")
            cell.descriptionLabel.text = localizedString("visited_screens_collect_descr")
            cell.switchView.isOn = usage
        }
        cell.switchView.accessibilityLabel = cell.titleLabel.text
        cell.switchView.accessibilityHint = cell.descriptionLabel.text
        cell.switchView.tag = row.rawValue
        cell.switchView.addTarget(self, action: #selector(toggle(_:)), for: .valueChanged)
        return cell
    }

    func textView(_ textView: UITextView, shouldInteractWith url: URL, in characterRange: NSRange, interaction: UITextItemInteraction) -> Bool {
        present(SFSafariViewController(url: url), animated: true)
        return false
    }

    private func sheetColor(_ color: UIColor) -> UIColor {
        UIColor { traits in
            let elevated = UITraitCollection(traitsFrom: [
                UITraitCollection(userInterfaceStyle: traits.userInterfaceStyle),
                UITraitCollection(accessibilityContrast: traits.accessibilityContrast),
                UITraitCollection(userInterfaceLevel: .elevated)
            ])
            return color.resolvedColor(with: elevated)
        }
    }

    private func configureDetents(_ sheet: UISheetPresentationController) {
        if #available(iOS 16.0, *), !traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            sheet.detents = [.custom { [weak self] context in
                guard let self, self.contentHeight > 0 else { return context.maximumDetentValue }
                return min(self.contentHeight, context.maximumDetentValue)
            }]
        } else {
            sheet.detents = [.large()]
        }
    }

    private func resize(_ view: UIView) -> Bool {
        let width = tableView.bounds.width
        let size = view.systemLayoutSizeFitting(CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        guard view.frame.size != size else { return false }
        view.frame.size = size
        return true
    }

    private func makeHeader() -> UIView {
        let header = UIView()
        let icon = UIImageView(image: .icCustomAnalyticsColored)
        icon.contentMode = .scaleAspectFit
        let headline = UILabel()
        headline.font = .preferredFont(forTextStyle: .headline)
        headline.textAlignment = .center
        headline.numberOfLines = 0
        headline.adjustsFontForContentSizeCategory = true
        headline.accessibilityTraits.insert(.header)
        headline.text = localizedString("help_us_make_osmand_better")
        let message = UILabel()
        message.font = .preferredFont(forTextStyle: .subheadline)
        message.numberOfLines = 0
        message.adjustsFontForContentSizeCategory = true
        message.text = localizedString("make_osmand_better_descr")
        for item in [icon, headline, message] {
            item.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(item)
        }
        NSLayoutConstraint.activate([
            icon.topAnchor.constraint(equalTo: header.topAnchor, constant: 8),
            icon.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            icon.widthAnchor.constraint(equalToConstant: 104),
            icon.heightAnchor.constraint(equalTo: icon.widthAnchor),
            headline.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 20),
            headline.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 48),
            headline.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -48),
            message.topAnchor.constraint(equalTo: headline.bottomAnchor, constant: 8),
            message.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            message.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            message.bottomAnchor.constraint(equalTo: header.bottomAnchor)
        ])
        return header
    }

    private func makeFooter() -> UIView {
        let footer = UIView()
        policyView.isEditable = false
        policyView.isScrollEnabled = false
        policyView.backgroundColor = .clear
        policyView.textContainerInset = .zero
        policyView.textContainer.lineFragmentPadding = 0
        policyView.delegate = self
        policyView.linkTextAttributes = [.foregroundColor: UIColor.iconColorActive]
        configurePolicy()
        var allow = UIButton.Configuration.filled()
        allow.buttonSize = .large
        allow.baseForegroundColor = .buttonTextColorPrimary
        allow.title = localizedString("shared_string_allow")
        allowButton.configuration = allow
        allowButton.isEnabled = downloads || usage
        allowButton.addTarget(self, action: #selector(allowSharing), for: .touchUpInside)
        var decline = UIButton.Configuration.plain()
        decline.buttonSize = .large
        decline.baseForegroundColor = .iconColorActive
        decline.title = localizedString("shared_string_no_thanks")
        let declineButton = UIButton(configuration: decline)
        declineButton.addTarget(self, action: #selector(declineSharing), for: .touchUpInside)
        let buttons = UIStackView(arrangedSubviews: [allowButton, declineButton])
        buttons.axis = .vertical
        buttons.spacing = 4
        allowButton.tintColor = .iconColorActive
        declineButton.tintColor = .iconColorActive
        for item in [policyView, buttons] {
            item.translatesAutoresizingMaskIntoConstraints = false
            footer.addSubview(item)
        }
        NSLayoutConstraint.activate([
            policyView.topAnchor.constraint(equalTo: footer.topAnchor),
            policyView.leadingAnchor.constraint(equalTo: footer.layoutMarginsGuide.leadingAnchor, constant: 16),
            policyView.trailingAnchor.constraint(equalTo: footer.layoutMarginsGuide.trailingAnchor, constant: -16),
            buttons.topAnchor.constraint(equalTo: policyView.bottomAnchor, constant: 16),
            buttons.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 16),
            buttons.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -16),
            buttons.bottomAnchor.constraint(equalTo: footer.bottomAnchor, constant: -24)
        ])
        return footer
    }

    private func configurePolicy() {
        let policy = localizedString("shared_string_privacy_policy")
        let text = String(format: localizedString("privacy_and_security_change_descr"), policy)
        let attributed = NSMutableAttributedString(string: text, attributes: [
            .font: UIFont.preferredFont(forTextStyle: .footnote),
            .foregroundColor: UIColor.secondaryLabel
        ])
        if let url = URL(string: kOsmAndPrivacyPolicy), let range = text.range(of: policy) {
            attributed.addAttribute(.link, value: url, range: NSRange(range, in: text))
        }
        policyView.attributedText = attributed
    }

    private func finish(downloads: Bool, usage: Bool) {
        AnalyticsConsent.save(downloads: downloads, usage: usage)
        onDecision?()
        dismiss(animated: true)
    }

    @objc private func toggle(_ sender: UISwitch) {
        guard let row = Row(rawValue: sender.tag) else { return }
        switch row {
        case .downloads:
            downloads = sender.isOn
        case .usage:
            usage = sender.isOn
        }
        allowButton.isEnabled = downloads || usage
    }

    @objc private func notNow() {
        dismiss(animated: true)
    }

    @objc private func allowSharing() {
        finish(downloads: downloads, usage: usage)
    }

    @objc private func declineSharing() {
        finish(downloads: false, usage: false)
    }
}
