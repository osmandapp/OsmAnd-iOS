//
//  PlanRouteCutPanelView.swift
//  OsmAnd Maps
//
//  Created by OsmAnd on 23.12.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

final class PlanRouteCutPanelView: UIView {
    private static let horizontalInset: CGFloat = 20
    private static let iconSize: CGFloat = 30
    private static let buttonHeight: CGFloat = 36

    var onCancel: (() -> Void)?
    var onCut: (() -> Void)?

    let summaryView = UIView()
    let buttonsView = UIStackView()

    private let titleLabel = UILabel()
    private let cancelButton = UIButton(configuration: .gray())
    private let cutButton = UIButton(configuration: .filled())

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupSummary()
        setupButtons()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, isCutEnabled: Bool) {
        titleLabel.text = title
        cutButton.isEnabled = isCutEnabled
    }

    private func setupSummary() {
        let iconView = UIImageView(image: .icCustomTrimAfter.withRenderingMode(.alwaysTemplate))
        iconView.tintColor = .iconColorActive
        iconView.contentMode = .scaleAspectFit

        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.textColor = .textColorPrimary
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.lineBreakMode = .byTruncatingMiddle

        let hintLabel = UILabel()
        hintLabel.text = localizedString("plan_route_cut_hint")
        hintLabel.font = .preferredFont(forTextStyle: .subheadline)
        hintLabel.textColor = .textColorSecondary
        hintLabel.adjustsFontForContentSizeCategory = true

        let textStack = UIStackView(arrangedSubviews: [titleLabel, hintLabel])
        textStack.axis = .vertical
        textStack.spacing = 2

        summaryView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(summaryView)
        [iconView, textStack].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            summaryView.addSubview($0)
        }
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: summaryView.leadingAnchor, constant: Self.horizontalInset),
            iconView.centerYAnchor.constraint(equalTo: summaryView.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: Self.iconSize),
            iconView.heightAnchor.constraint(equalToConstant: Self.iconSize),
            textStack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            textStack.trailingAnchor.constraint(equalTo: summaryView.trailingAnchor, constant: -Self.horizontalInset),
            textStack.centerYAnchor.constraint(equalTo: summaryView.centerYAnchor)
        ])
    }

    private func setupButtons() {
        configure(cancelButton, title: localizedString("shared_string_cancel"), identifier: UITestAccessibilityIdentifier.PlanRoute.cancel)
        configure(cutButton, title: localizedString("plan_route_cut"), identifier: UITestAccessibilityIdentifier.PlanRoute.apply)
        cancelButton.configuration?.baseForegroundColor = .iconColorActive
        cutButton.configuration?.baseBackgroundColor = .buttonBgColorPrimary
        cancelButton.addTarget(self, action: #selector(onCancelTapped), for: .touchUpInside)
        cutButton.addTarget(self, action: #selector(onCutTapped), for: .touchUpInside)

        buttonsView.spacing = 12
        buttonsView.distribution = .fillEqually
        buttonsView.addArrangedSubview(cancelButton)
        buttonsView.addArrangedSubview(cutButton)
        buttonsView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(buttonsView)
        buttonsView.heightAnchor.constraint(equalToConstant: Self.buttonHeight).isActive = true
    }

    private func configure(_ button: UIButton, title: String, identifier: String) {
        button.configuration?.title = title
        button.configuration?.cornerStyle = .capsule
        button.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .scaledSystemFont(ofSize: 15, weight: .semibold, maximumSize: 20)
            return outgoing
        }
        button.accessibilityIdentifier = identifier
    }

    @objc private func onCancelTapped() {
        onCancel?()
    }

    @objc private func onCutTapped() {
        onCut?()
    }
}
