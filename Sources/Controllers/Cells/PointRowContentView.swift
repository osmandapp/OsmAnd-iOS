//
//  PointRowContentView.swift
//  OsmAnd Maps
//
//  Created by Dmitry Svetlichny on 05.08.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit
import Kingfisher

struct PointSecondaryContent {
    let formattedDistance: String?
    let direction: CGFloat
    let directionColor: UIColor?
    let address: String?
    let date: String?
    let trailingText: String?
    let isDateFirst: Bool

    init(formattedDistance: String?, direction: CGFloat, directionColor: UIColor? = nil, address: String?, date: String?, trailingText: String? = nil, isDateFirst: Bool = false) {
        self.formattedDistance = formattedDistance
        self.direction = direction
        self.directionColor = directionColor
        self.address = address
        self.date = date
        self.trailingText = trailingText
        self.isDateFirst = isDateFirst
    }
    
    func attributedText(separatorColor: UIColor = .secondaryLabel, textColor: UIColor = .secondaryLabel) -> NSAttributedString? {
        let font = UIFont.scaledSystemFont(ofSize: PointContentConfiguration.secondaryTextSize)
        let directionAttributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: directionColor ?? UIColor.textColorDirectionActive]
        let directionIconColor = directionColor ?? UIColor.iconColorDirectionActive
        let secondaryAttributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
        let separatorAttributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: separatorColor]
        let result = NSMutableAttributedString()
        if isDateFirst {
            append(date, to: result, attributes: secondaryAttributes, separatorAttributes: separatorAttributes)
            appendDistance(to: result, font: font, directionAttributes: directionAttributes, directionIconColor: directionIconColor, separatorAttributes: separatorAttributes)
            append(address, to: result, attributes: secondaryAttributes, separatorAttributes: separatorAttributes)
        } else {
            appendDistance(to: result, font: font, directionAttributes: directionAttributes, directionIconColor: directionIconColor, separatorAttributes: separatorAttributes)
            append(address, to: result, attributes: secondaryAttributes, separatorAttributes: separatorAttributes)
            append(date, to: result, attributes: secondaryAttributes, separatorAttributes: separatorAttributes)
        }

        append(trailingText, to: result, attributes: secondaryAttributes, separatorAttributes: separatorAttributes)
        return result.length > 0 ? result : nil
    }

    private func append(_ text: String?, to result: NSMutableAttributedString, attributes: [NSAttributedString.Key: Any], separatorAttributes: [NSAttributedString.Key: Any]) {
        guard let text, !text.isEmpty else { return }
        appendSeparatorIfNeeded(to: result, attributes: separatorAttributes)
        result.append(NSAttributedString(string: text, attributes: attributes))
    }

    private func appendDistance(to result: NSMutableAttributedString, font: UIFont, directionAttributes: [NSAttributedString.Key: Any], directionIconColor: UIColor, separatorAttributes: [NSAttributedString.Key: Any]) {
        guard let formattedDistance, !formattedDistance.isEmpty else { return }
        appendSeparatorIfNeeded(to: result, attributes: separatorAttributes)
        if let directionIcon = directionIcon(font: font, color: directionIconColor) {
            result.append(directionIcon)
        }

        result.append(NSAttributedString(string: formattedDistance, attributes: directionAttributes))
    }

    private func appendSeparatorIfNeeded(to result: NSMutableAttributedString, attributes: [NSAttributedString.Key: Any]) {
        guard result.length > 0 else { return }
        result.append(NSAttributedString(string: " • ", attributes: attributes))
    }

    private func directionIcon(font: UIFont, color: UIColor) -> NSAttributedString? {
        let size = UIFontMetrics.default.scaledValue(for: PointContentConfiguration.directionIconSize)
        guard let image = OAUtilities.resize(.icSmallDirection, newSize: CGSize(width: size, height: size))?.withTintColor(color) else { return nil }
        let rotatedImage = image.rotatedWithinBounds(by: direction)
        let attachment = NSTextAttachment()
        attachment.image = rotatedImage
        attachment.bounds = CGRect(x: 0, y: (font.capHeight - rotatedImage.size.height) / 2, width: rotatedImage.size.width, height: rotatedImage.size.height)
        return NSAttributedString(attachment: attachment)
    }
}

struct PointContentConfiguration: UIContentConfiguration {
    enum IconStyle {
        case plain
        case plate
    }

    static let estimatedRowHeight: CGFloat = 66

    fileprivate static let iconSize: CGFloat = 36
    fileprivate static let plateSize: CGFloat = 42
    fileprivate static let plateIconSize: CGFloat = 24
    fileprivate static let plateCornerRadius: CGFloat = 10
    fileprivate static let plateSpacing: CGFloat = 12
    fileprivate static let plateVerticalInset: CGFloat = 12
    fileprivate static let directionIconSize: CGFloat = 18
    fileprivate static let secondaryTextSize: CGFloat = 15

    var icon: UIImage?
    let title: String
    let isVisible: Bool
    let iconStyle: IconStyle
    let imageURL: URL?

    var secondaryContent: PointSecondaryContent?
    var routeStatistics: PoiRouteStatistics?
    var routeAddress: String?
    var primaryTextLayoutGuideHandler: ((UILayoutGuide?) -> Void)?

    init(icon: UIImage?, title: String, isVisible: Bool = true, iconStyle: IconStyle = .plain, imageURL: URL? = nil, secondaryContent: PointSecondaryContent?) {
        self.icon = icon
        self.title = title
        self.isVisible = isVisible
        self.iconStyle = iconStyle
        self.imageURL = imageURL
        self.secondaryContent = secondaryContent
    }

    static func backgroundConfiguration(color: UIColor = .secondarySystemGroupedBackground) -> UIBackgroundConfiguration {
        var configuration = UIBackgroundConfiguration.listGroupedCell()
        configuration.backgroundColor = color
        return configuration
    }

    static func backgroundConfiguration(for state: UICellConfigurationState, color: UIColor = .secondarySystemGroupedBackground) -> UIBackgroundConfiguration {
        var configuration = UIBackgroundConfiguration.listGroupedCell().updated(for: state)
        if !state.isHighlighted && !state.isSelected {
            configuration.backgroundColor = color
        }
        return configuration
    }

    static func applyHighlightableBackground(to cell: UITableViewCell, color: UIColor = .secondarySystemGroupedBackground) {
        cell.backgroundConfiguration = backgroundConfiguration(color: color)
        cell.configurationUpdateHandler = { cell, state in
            cell.backgroundConfiguration = Self.backgroundConfiguration(for: state, color: color)
        }
    }

    func makeContentView() -> UIView & UIContentView {
        PointRowContentView(configuration: self)
    }

    func updated(for state: UIConfigurationState) -> PointContentConfiguration {
        self
    }
}

private final class PointRowContentView: UIView, UIContentView, PrimaryTextLayoutGuideProviding {
    var configuration: UIContentConfiguration {
        get { appliedConfiguration }
        set {
            guard let configuration = newValue as? PointContentConfiguration else { return }
            let shouldUpdateOnlySecondaryContent = hasSamePrimaryContent(as: configuration)
            appliedConfiguration = configuration
            if shouldUpdateOnlySecondaryContent {
                applySecondaryContent(configuration)
            } else {
                apply(configuration)
            }
        }
    }
    
    var primaryTextLayoutGuide: UILayoutGuide? { rowContentView.textLayoutGuide }

    private let rowContentView = UIListContentView(configuration: .cell())
    private let plateView = UIView()
    private let plateIconView = UIImageView()
    private let platePhotoView = UIImageView()

    private var appliedConfiguration: PointContentConfiguration
    private var loadedImageURL: URL?
    private var plainConstraints: [NSLayoutConstraint] = []
    private var plateConstraints: [NSLayoutConstraint] = []

    init(configuration: PointContentConfiguration) {
        appliedConfiguration = configuration
        super.init(frame: .zero)
        setupView()
        apply(configuration)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        appliedConfiguration.primaryTextLayoutGuideHandler?(superview == nil ? nil : primaryTextLayoutGuide)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory else { return }
        apply(appliedConfiguration)
    }

    private func hasSamePrimaryContent(as configuration: PointContentConfiguration) -> Bool {
        appliedConfiguration.icon === configuration.icon
        && appliedConfiguration.title == configuration.title
        && appliedConfiguration.isVisible == configuration.isVisible
        && appliedConfiguration.iconStyle == configuration.iconStyle
        && appliedConfiguration.imageURL == configuration.imageURL
    }

    private func setupView() {
        rowContentView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rowContentView)

        plateView.backgroundColor = .quaternarySystemFill
        plateView.layer.cornerRadius = PointContentConfiguration.plateCornerRadius
        plateView.layer.cornerCurve = .continuous
        plateView.clipsToBounds = true
        plateView.isHidden = true
        plateView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(plateView)

        plateIconView.contentMode = .scaleAspectFit
        plateIconView.tintColor = .iconColorSelected
        plateIconView.translatesAutoresizingMaskIntoConstraints = false
        plateView.addSubview(plateIconView)

        platePhotoView.contentMode = .scaleAspectFill
        platePhotoView.clipsToBounds = true
        platePhotoView.isHidden = true
        platePhotoView.translatesAutoresizingMaskIntoConstraints = false
        plateView.addSubview(platePhotoView)

        plainConstraints = [
            rowContentView.leadingAnchor.constraint(equalTo: leadingAnchor)
        ]
        plateConstraints = [
            rowContentView.leadingAnchor.constraint(equalTo: plateView.trailingAnchor, constant: PointContentConfiguration.plateSpacing),
            plateView.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: PointContentConfiguration.plateVerticalInset),
            plateView.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -PointContentConfiguration.plateVerticalInset)
        ]
        NSLayoutConstraint.activate(plainConstraints + [
            rowContentView.topAnchor.constraint(equalTo: topAnchor),
            rowContentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            rowContentView.bottomAnchor.constraint(equalTo: bottomAnchor),
            plateView.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            plateView.centerYAnchor.constraint(equalTo: centerYAnchor),
            plateView.widthAnchor.constraint(equalToConstant: PointContentConfiguration.plateSize),
            plateView.heightAnchor.constraint(equalToConstant: PointContentConfiguration.plateSize),
            plateIconView.centerXAnchor.constraint(equalTo: plateView.centerXAnchor),
            plateIconView.centerYAnchor.constraint(equalTo: plateView.centerYAnchor),
            plateIconView.widthAnchor.constraint(equalToConstant: PointContentConfiguration.plateIconSize),
            plateIconView.heightAnchor.constraint(equalToConstant: PointContentConfiguration.plateIconSize),
            platePhotoView.leadingAnchor.constraint(equalTo: plateView.leadingAnchor),
            platePhotoView.trailingAnchor.constraint(equalTo: plateView.trailingAnchor),
            platePhotoView.topAnchor.constraint(equalTo: plateView.topAnchor),
            platePhotoView.bottomAnchor.constraint(equalTo: plateView.bottomAnchor)
        ])
    }

    private func applyIconStyle(_ iconStyle: PointContentConfiguration.IconStyle) {
        let isPlate = iconStyle == .plate
        preservesSuperviewLayoutMargins = isPlate
        plateView.isHidden = !isPlate
        NSLayoutConstraint.deactivate(isPlate ? plainConstraints : plateConstraints)
        NSLayoutConstraint.activate(isPlate ? plateConstraints : plainConstraints)
    }

    private func apply(_ configuration: PointContentConfiguration) {
        applyIconStyle(configuration.iconStyle)
        var content = UIListContentConfiguration.cell()
        switch configuration.iconStyle {
        case .plain:
            content.image = configuration.icon.flatMap { OAUtilities.resize($0, newSize: CGSize(width: PointContentConfiguration.iconSize, height: PointContentConfiguration.iconSize)) }
            plateIconView.image = nil
            applyImage(nil)
        case .plate:
            content.directionalLayoutMargins.leading = 0
            plateIconView.image = configuration.icon
            applyImage(configuration.imageURL)
        }
        content.text = configuration.title
        content.textProperties.color = configuration.isVisible ? .label : .secondaryLabel
        content.textProperties.font = titleFont(isVisible: configuration.isVisible)
        content.textProperties.numberOfLines = 2
        content.secondaryAttributedText = Self.secondaryText(for: configuration)
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = Self.hasRouteDetails(configuration) ? 2 : 1
        rowContentView.configuration = content
    }

    private static func hasRouteDetails(_ configuration: PointContentConfiguration) -> Bool {
        configuration.routeStatistics != nil || configuration.routeAddress?.isEmpty == false
    }

    private static func secondaryText(for configuration: PointContentConfiguration) -> NSAttributedString? {
        let secondaryText = configuration.secondaryContent?.attributedText()
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.scaledSystemFont(ofSize: PointContentConfiguration.secondaryTextSize),
                                                         .foregroundColor: UIColor.secondaryLabel]
        guard let detailsText = PoiRouteStatistics.detailsText(statistics: configuration.routeStatistics,
                                                               address: configuration.routeAddress,
                                                               attributes: attributes) else { return secondaryText }
        let text = NSMutableAttributedString()
        if let secondaryText {
            text.append(secondaryText)
            text.append(NSAttributedString(string: "\n", attributes: attributes))
        }
        text.append(detailsText)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byTruncatingTail
        text.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: text.length))
        return text
    }

    private func applyImage(_ url: URL?) {
        guard url != loadedImageURL else { return }
        platePhotoView.kf.cancelDownloadTask()
        platePhotoView.image = nil
        platePhotoView.isHidden = true
        plateIconView.isHidden = false
        loadedImageURL = url
        guard let url else { return }
        let size = CGSize(width: PointContentConfiguration.plateSize, height: PointContentConfiguration.plateSize)
        platePhotoView.setPlacePhoto(with: url, size: size) { [weak self] succeeded in
            guard succeeded, let self, self.loadedImageURL == url else { return }
            self.platePhotoView.isHidden = false
            self.plateIconView.isHidden = true
        }
    }

    private func applySecondaryContent(_ configuration: PointContentConfiguration) {
        guard var content = rowContentView.configuration as? UIListContentConfiguration else { return }
        content.secondaryAttributedText = Self.secondaryText(for: configuration)
        content.secondaryTextProperties.numberOfLines = Self.hasRouteDetails(configuration) ? 2 : 1
        rowContentView.configuration = content
    }

    private func titleFont(isVisible: Bool) -> UIFont {
        guard !isVisible, let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body).withSymbolicTraits(.traitItalic) else { return .preferredFont(forTextStyle: .body) }
        return UIFont(descriptor: descriptor, size: 0)
    }
}

protocol PrimaryTextLayoutGuideProviding: UIView {
    var primaryTextLayoutGuide: UILayoutGuide? { get }
}

class PointContentTableViewCell: UITableViewCell {
    var alignsSeparatorWithTrailingMargin = false {
        didSet { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        alignSeparatorWithPrimaryText()
        alignSeparatorWithTrailingMargin()
    }

    private func alignSeparatorWithTrailingMargin() {
        guard alignsSeparatorWithTrailingMargin else { return }
        let trailingInset = directionalLayoutMargins.trailing
        guard abs(separatorInset.right - trailingInset) > 0.5 else { return }
        separatorInset.right = trailingInset
    }

    private func alignSeparatorWithPrimaryText() {
        let textLayoutGuide = ([contentView] + contentView.subviews).lazy
            .compactMap { ($0 as? PrimaryTextLayoutGuideProviding)?.primaryTextLayoutGuide }
            .first
        guard let textLayoutGuide, let owningView = textLayoutGuide.owningView else { return }
        contentView.layoutIfNeeded()
        let textFrame = owningView.convert(textLayoutGuide.layoutFrame, to: self)
        guard textFrame.width > 0 else { return }
        let leadingInset = effectiveUserInterfaceLayoutDirection == .rightToLeft ? bounds.width - textFrame.maxX : textFrame.minX
        guard abs(separatorInset.left - leadingInset) > 0.5 else { return }
        separatorInset.left = leadingInset
    }
}
