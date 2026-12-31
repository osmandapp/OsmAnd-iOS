//
//  SortFilterChipsView.swift
//  OsmAnd Maps
//
//  Copyright (c) 2026 OsmAnd. All rights reserved.
//

import UIKit

// MARK: - Models

enum SortFilterChipSelectionMode {
    case single
    case multiple
    case toggle
}

struct SortFilterChipOption {
    let id: String
    let title: String
    let image: UIImage?
    let originalSizeImage: UIImage?
    let isSelected: Bool
    var subtitle: String? = nil
    var isEnabled = true
}

struct SortFilterChipSection {
    let options: [SortFilterChipOption]
}

struct SortFilterChipGroup {
    let id: String
    let chipTitle: String
    let chipImage: UIImage?
    let selectionMode: SortFilterChipSelectionMode
    let sections: [SortFilterChipSection]
    let isToggleOn: Bool
    let menuTitle: String
    let isEnabled: Bool

    init(id: String,
         chipTitle: String,
         chipImage: UIImage?,
         selectionMode: SortFilterChipSelectionMode,
         sections: [SortFilterChipSection] = [],
         isToggleOn: Bool = false,
         menuTitle: String = "",
         isEnabled: Bool = true) {
        self.id = id
        self.chipTitle = chipTitle
        self.chipImage = chipImage
        self.selectionMode = selectionMode
        self.sections = sections
        self.isToggleOn = isToggleOn
        self.menuTitle = menuTitle
        self.isEnabled = isEnabled
    }
}

// MARK: - Protocols

protocol SortFilterChipsDataSource: AnyObject {
    func chipGroups(for chipsView: SortFilterChipsView) -> [SortFilterChipGroup]
}

protocol SortFilterChipsDelegate: AnyObject {
    func chipsView(_ chipsView: SortFilterChipsView, didSelectOption optionId: String, inGroup groupId: String)
    func chipsView(_ chipsView: SortFilterChipsView, didToggleGroup groupId: String, isOn: Bool)
}

// MARK: - Chip button

private enum SortFilterChipStyle {
    case menu
    case toggleOff
    case toggleOn
}

private final class SortFilterChipButton: UIButton {

    private let chevronView = UIImageView()
    private var showsMenuChevron = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    func configureForMenu() {
        showsMenuAsPrimaryAction = true
        showsMenuChevron = true
        chevronView.isHidden = false
    }

    func configureForToggle(action: UIAction) {
        showsMenuAsPrimaryAction = false
        menu = nil
        showsMenuChevron = false
        chevronView.isHidden = true
        removeTarget(nil, action: nil, for: .touchUpInside)
        addAction(action, for: .touchUpInside)
    }

    func apply(title: String, image: UIImage?, style: SortFilterChipStyle, inactiveBackgroundColor: UIColor, isEnabled: Bool) {
        var config = UIButton.Configuration.filled()
        config.cornerStyle = .capsule
        config.baseBackgroundColor = style == .toggleOn ? .filterChipBGActive : inactiveBackgroundColor
        config.image = image
        config.imagePlacement = .leading
        config.imagePadding = 6
        config.title = title
        config.titleLineBreakMode = .byTruncatingTail
        let textColor: UIColor = if !isEnabled {
            .tertiaryLabel
        } else if style == .toggleOn {
            .filterChipTextActive
        } else {
            .buttonTextColorSecondary
        }
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.preferredFont(forTextStyle: .subheadline)
            outgoing.foregroundColor = textColor
            return outgoing
        }

        switch style {
        case .menu:
            config.baseForegroundColor = .filterChipIconDefault
            config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: showsMenuChevron ? 28 : 10)
        case .toggleOff:
            config.baseForegroundColor = .filterChipIconDefault
            config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 10)
        case .toggleOn:
            config.baseForegroundColor = .filterChipIconActive
            config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 10)
        }
        if image == nil && style != .menu {
            config.contentInsets.leading = config.contentInsets.trailing
        }
        if !isEnabled {
            config.baseForegroundColor = .tertiaryLabel
        }
        configuration = config
        self.isEnabled = isEnabled
        chevronView.tintColor = isEnabled ? .iconColorActive : .tertiaryLabel
    }
    
    private func setup() {
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.05
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.zPosition = 1
        
        changesSelectionAsPrimaryAction = false
        titleLabel?.lineBreakMode = .byTruncatingTail
        titleLabel?.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        chevronView.image = UIImage(
            systemName: "chevron.up.chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        )
        chevronView.tintColor = .iconColorActive
        chevronView.translatesAutoresizingMaskIntoConstraints = false
        chevronView.isUserInteractionEnabled = false
        addSubview(chevronView)

        NSLayoutConstraint.activate([
            chevronView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            chevronView.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevronView.widthAnchor.constraint(equalToConstant: 12),
            chevronView.heightAnchor.constraint(equalToConstant: 14)
        ])
    }
}

// MARK: - Scroll view

private final class SortFilterChipsScrollView: UIScrollView {

    private var lastMaxContentOffsetX: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        guard effectiveUserInterfaceLayoutDirection == .rightToLeft else {
            return
        }
        let maxContentOffsetX = max(0, contentSize.width - bounds.width)
        guard maxContentOffsetX != lastMaxContentOffsetX else {
            return
        }
        contentOffset.x = min(maxContentOffsetX, max(0, contentOffset.x + maxContentOffsetX - lastMaxContentOffsetX))
        lastMaxContentOffsetX = maxContentOffsetX
    }
}

// MARK: - Chips view

final class SortFilterChipsView: UIView {

    private enum Layout {
        static let horizontalPadding: CGFloat = 16
        static let chipSpacing: CGFloat = 8
        static let barHeight: CGFloat = 36
    }

    weak var dataSource: SortFilterChipsDataSource?
    weak var delegate: SortFilterChipsDelegate?
    var inactiveChipBackgroundColor: UIColor = .filterChipBGDefault {
        didSet { updateChipAppearances() }
    }

    private let scrollView = SortFilterChipsScrollView()
    private let contentView = UIView()
    private let stackView = UIStackView()
    private var chipButtons: [String: SortFilterChipButton] = [:]
    private var chipGroups: [SortFilterChipGroup] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    // MARK: - Public API

    func reloadData() {
        chipGroups = dataSource?.chipGroups(for: self) ?? []
        rebuildChips()
        updateChipAppearances()
        updateChipMenus()
    }
    
    // MARK: - Setup
    
    private func setup() {
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.clipsToBounds = false

        stackView.axis = .horizontal
        stackView.alignment = .center
        stackView.spacing = Layout.chipSpacing
        stackView.translatesAutoresizingMaskIntoConstraints = false

        contentView.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(stackView)
        scrollView.addSubview(contentView)
        addSubview(scrollView)

        let contentFittingWidth = contentView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor)
        contentFittingWidth.priority = .defaultLow
        let minimumHeight = heightAnchor.constraint(greaterThanOrEqualToConstant: Layout.barHeight)
        minimumHeight.priority = .required - 1

        NSLayoutConstraint.activate([
            minimumHeight,

            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            contentView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            contentView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            contentView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
            contentView.widthAnchor.constraint(greaterThanOrEqualTo: scrollView.frameLayoutGuide.widthAnchor),
            contentFittingWidth,

            stackView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            stackView.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: contentView.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])
    }

    // MARK: - Chips

    private func rebuildChips() {
        stackView.arrangedSubviews.forEach {
            stackView.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        chipButtons.removeAll()

        for group in chipGroups {
            let button = SortFilterChipButton(type: .system)

            switch group.selectionMode {
            case .single, .multiple:
                button.configureForMenu()
            case .toggle:
                button.configureForToggle(action: UIAction { [weak self] _ in
                    guard let self else {
                        return
                    }
                    delegate?.chipsView(self, didToggleGroup: group.id, isOn: !group.isToggleOn)
                })
            }

            chipButtons[group.id] = button
            stackView.addArrangedSubview(button)
        }
    }

    private func updateChipAppearances() {
        for group in chipGroups {
            guard let button = chipButtons[group.id] else {
                continue
            }
            let style: SortFilterChipStyle
            switch group.selectionMode {
            case .single, .multiple:
                style = .menu
            case .toggle:
                style = group.isToggleOn ? .toggleOn : .toggleOff
            }
            button.apply(
                title: group.chipTitle,
                image: group.chipImage,
                style: style,
                inactiveBackgroundColor: inactiveChipBackgroundColor,
                isEnabled: group.isEnabled
            )
        }
    }

    private func updateChipMenus() {
        for group in chipGroups {
            guard let button = chipButtons[group.id] else {
                continue
            }
            switch group.selectionMode {
            case .single, .multiple:
                button.menu = makeMenu(for: group)
            case .toggle:
                button.menu = nil
            }
        }
    }

    private func makeMenu(for group: SortFilterChipGroup) -> UIMenu {
        var children: [UIMenuElement] = []
        for (index, section) in group.sections.enumerated() {
            let actions = section.options.map { option in
                makeMenuAction(option: option, group: group)
            }
            if index == 0 {
                children.append(contentsOf: actions)
            } else {
                children.append(UIMenu(title: "", options: .displayInline, children: actions))
            }
        }
        return UIMenu(title: group.menuTitle, children: children)
    }

    private func makeMenuAction(option: SortFilterChipOption, group: SortFilterChipGroup) -> UIAction {
        let action = UIAction(
            title: option.title,
            image: option.originalSizeImage,
            state: option.isSelected ? .on : .off
        ) { [weak self] _ in
            guard let self else {
                return
            }
            delegate?.chipsView(self, didSelectOption: option.id, inGroup: group.id)
        }
        if #available(iOS 16.0, *) {
            action.subtitle = option.subtitle
        }
        if !option.isEnabled {
            action.attributes = .disabled
        }
        return action
    }
}
