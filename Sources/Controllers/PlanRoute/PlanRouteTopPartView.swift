//
//  PlanRouteTopPartView.swift
//  OsmAnd Maps
//
//  Created by OsmAnd on 15.06.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

final class PlanRouteTopPartView: UIView {
    private enum Constants {
        static let statusIconSize: CGFloat = 30
        static let horizontalInset: CGFloat = 20
        static let progressDisplayDelay: TimeInterval = 1
        static let durationNumberRegex = try? NSRegularExpression(pattern: #"<?\p{Nd}+"#)
    }

    var onTap: (() -> Void)?

    private let statusIconView = UIImageView()
    private let progressIndicator = UIActivityIndicatorView(style: .medium)
    private let firstLineLabel = UILabel()
    private let secondLineLabel = UILabel()
    private let textStackView = UIStackView()
    private var isCalculatingRoute = false
    private var routeInfo: PlanRouteInfo?
    private var lastRenderSignature: String?
    private var progressDisplayGeneration = 0
    private var progressDisplayWorkItem: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with info: PlanRouteInfo, isCalculatingRoute: Bool) {
        updateCalculationState(isCalculatingRoute)
        routeInfo = info
        renderRouteInfo(info)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection), let routeInfo else { return }
        lastRenderSignature = nil
        renderRouteInfo(routeInfo)
    }

    private func renderRouteInfo(_ info: PlanRouteInfo) {
        let totalDistance = formattedDistance(info.totalDistance)
        let uphill = formattedDistance(info.uphill)
        let downhill = formattedDistance(info.downhill)
        let mapCenterDistance = formattedDistance(info.mapCenterDistance)
        let duration = info.showsTime ? formattedDuration(info.duration) : NSAttributedString(string: "")
        let arrivalTime = info.arrivalTime.map { formattedTime($0) } ?? ""
        let bearing = "\(Int(info.bearing))"
        let signature = [
            totalDistance,
            duration.string,
            arrivalTime,
            uphill,
            downhill,
            mapCenterDistance,
            bearing,
            info.showsTime ? "1" : "0"
        ].joined(separator: "|")
        guard lastRenderSignature != signature else { return }
        lastRenderSignature = signature
        firstLineLabel.attributedText = makeFirstLine(info,
                                                      totalDistance: totalDistance,
                                                      duration: duration,
                                                      arrivalTime: arrivalTime)
        secondLineLabel.attributedText = makeSecondLine(uphill: uphill,
                                                        downhill: downhill,
                                                        mapCenterDistance: mapCenterDistance,
                                                        bearing: bearing)
    }

    private func setupView() {
        backgroundColor = .clear

        statusIconView.image = .icCustomPlanRoute
        statusIconView.tintColor = .iconColorActive
        statusIconView.contentMode = .scaleAspectFit
        statusIconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(statusIconView)

        progressIndicator.color = .secondaryLabel
        progressIndicator.hidesWhenStopped = true
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(progressIndicator)

        firstLineLabel.numberOfLines = 1
        firstLineLabel.adjustsFontForContentSizeCategory = true
        secondLineLabel.numberOfLines = 1
        secondLineLabel.adjustsFontForContentSizeCategory = true

        textStackView.axis = .vertical
        textStackView.spacing = 2
        textStackView.alignment = .leading
        textStackView.addArrangedSubview(firstLineLabel)
        textStackView.addArrangedSubview(secondLineLabel)
        textStackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textStackView)

        let horizontalInset = Constants.horizontalInset
        let statusIconSize = Constants.statusIconSize

        NSLayoutConstraint.activate([
            statusIconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalInset),
            statusIconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            statusIconView.widthAnchor.constraint(equalToConstant: statusIconSize),
            statusIconView.heightAnchor.constraint(equalToConstant: statusIconSize),

            progressIndicator.centerXAnchor.constraint(equalTo: statusIconView.centerXAnchor),
            progressIndicator.centerYAnchor.constraint(equalTo: statusIconView.centerYAnchor),

            textStackView.centerYAnchor.constraint(equalTo: centerYAnchor),
            textStackView.leadingAnchor.constraint(equalTo: statusIconView.trailingAnchor, constant: 12),
            textStackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontalInset)
        ])

        let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(onViewTapped))
        addGestureRecognizer(tapRecognizer)
    }

    private func updateCalculationState(_ isCalculatingRoute: Bool) {
        guard self.isCalculatingRoute != isCalculatingRoute else { return }
        self.isCalculatingRoute = isCalculatingRoute
        progressDisplayWorkItem?.cancel()
        progressDisplayWorkItem = nil
        progressDisplayGeneration += 1

        guard isCalculatingRoute else {
            progressIndicator.stopAnimating()
            statusIconView.isHidden = false
            return
        }

        let progressDisplayGeneration = self.progressDisplayGeneration
        let workItem = DispatchWorkItem { [weak self] in
            guard let self,
                  self.isCalculatingRoute,
                  self.progressDisplayGeneration == progressDisplayGeneration else { return }
            statusIconView.isHidden = true
            progressIndicator.startAnimating()
        }
        progressDisplayWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Constants.progressDisplayDelay, execute: workItem)
    }

    private func makeFirstLine(_ info: PlanRouteInfo,
                               totalDistance: String,
                               duration: NSAttributedString,
                               arrivalTime: String) -> NSAttributedString {
        let bodyFont = UIFont.preferredFont(forTextStyle: .body)
        let monospacedDigitFont = UIFont.monospacedDigitSystemFont(ofSize: bodyFont.pointSize, weight: .regular)
        let primary: [NSAttributedString.Key: Any] = [.font: monospacedDigitFont, .foregroundColor: UIColor.label]
        let secondary: [NSAttributedString.Key: Any] = [.font: monospacedDigitFont, .foregroundColor: UIColor.secondaryLabel]

        let result = NSMutableAttributedString()
        let distanceParts = totalDistance.components(separatedBy: " ")
        let distanceNumber = distanceParts.dropLast().joined(separator: " ")
        let distanceUnit = " " + (distanceParts.last ?? "")
        result.append(NSAttributedString(string: distanceNumber, attributes: primary))
        result.append(NSAttributedString(string: distanceUnit, attributes: secondary))

        guard info.showsTime else { return result }

        result.append(NSAttributedString(string: "  •  ", attributes: secondary))
        result.append(duration)
        if !arrivalTime.isEmpty {
            result.append(NSAttributedString(string: " (\(arrivalTime))", attributes: secondary))
        }
        return result
    }

    private func makeSecondLine(uphill: String,
                                downhill: String,
                                mapCenterDistance: String,
                                bearing: String) -> NSAttributedString {
        let subheadFont = UIFont.preferredFont(forTextStyle: .subheadline)
        let monospacedDigitFont = UIFont.monospacedDigitSystemFont(ofSize: subheadFont.pointSize, weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [.font: monospacedDigitFont, .foregroundColor: UIColor.secondaryLabel]

        let result = NSMutableAttributedString()
        result.append(symbolAttachment("arrow.up.right", font: subheadFont))
        result.append(NSAttributedString(string: " \(uphill)   ", attributes: attributes))
        result.append(symbolAttachment("arrow.down.right", font: subheadFont))
        result.append(NSAttributedString(string: " \(downhill)", attributes: attributes))
        result.append(NSAttributedString(string: "   |   ", attributes: attributes))
        result.append(NSAttributedString(string: "\(mapCenterDistance) • \(bearing)°", attributes: attributes))
        return result
    }

    private func symbolAttachment(_ name: String, font: UIFont) -> NSAttributedString {
        let attachment = NSTextAttachment()
        let configuration = UIImage.SymbolConfiguration(font: font)
        let tintColor = UIColor.secondaryLabel.resolvedColor(with: traitCollection)
        attachment.image = UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(tintColor, renderingMode: .alwaysOriginal)
        return NSAttributedString(attachment: attachment)
    }

    private func formattedDistance(_ meters: Double) -> String {
        OAOsmAndFormatter.getFormattedDistance(Float(meters)) ?? ""
    }

    private func formattedDuration(_ duration: TimeInterval) -> NSAttributedString {
        let bodyFont = UIFont.preferredFont(forTextStyle: .body)
        let monospacedDigitFont = UIFont.monospacedDigitSystemFont(ofSize: bodyFont.pointSize, weight: .regular)
        let primary: [NSAttributedString.Key: Any] = [.font: monospacedDigitFont, .foregroundColor: UIColor.label]
        let secondary: [NSAttributedString.Key: Any] = [.font: monospacedDigitFont, .foregroundColor: UIColor.secondaryLabel]
        let durationText = OAOsmAndFormatter.getFormattedDuration(duration) ?? ""
        let result = NSMutableAttributedString(string: durationText, attributes: secondary)
        guard let durationNumberRegex = Constants.durationNumberRegex else { return result }
        let fullRange = NSRange(durationText.startIndex..., in: durationText)
        durationNumberRegex.enumerateMatches(in: durationText, range: fullRange) { match, _, _ in
            guard let range = match?.range else { return }
            result.addAttributes(primary, range: range)
        }
        return result
    }

    private func formattedTime(_ date: Date) -> String {
        DateFormatter.shortTimeFormatter.string(from: date)
    }

    @objc private func onViewTapped() {
        onTap?()
    }
}
