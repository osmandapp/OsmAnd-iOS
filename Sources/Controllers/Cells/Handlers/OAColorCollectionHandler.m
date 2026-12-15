//
//  OAColorsCollectionHandler.m
//  OsmAnd Maps
//
//  Created by Skalii on 24.04.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

#import "OAColorCollectionHandler.h"
#import "OAColorsCollectionViewCell.h"
#import "OAColorsPaletteCell.h"
#import "OACollectionSingleLineTableViewCell.h"
#import "OAGPXAppearanceCollection.h"
#import "OAUtilities.h"
#import "OAColors.h"
#import "Localization.h"
#import "UITableViewCell+getTableView.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"

#define kWhiteColor 0x44FFFFFF

static NSString * const kOriginalKey = @"original";
static NSString * const kSolidColorKey = @"solid_color";
static const NSTimeInterval kAccessibilityFocusRestoreTimeout = 1.0;

typedef void (^OAColorAccessibilityFocusMover)(OASPaletteItemSolid *colorItem, UIView *focusedView, BOOL (^canMoveFocus)(void));

static OAColorCollectionHandler *ColorHandlerInTableRow(UITableView *tableView, NSIndexPath *indexPath)
{
    if (!tableView || !indexPath)
        return nil;

    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    if (![cell isKindOfClass:OACollectionSingleLineTableViewCell.class])
        return nil;

    OABaseCollectionHandler *handler = [(OACollectionSingleLineTableViewCell *)cell getCollectionHandler];
    return [handler isKindOfClass:OAColorCollectionHandler.class] ? (OAColorCollectionHandler *)handler : nil;
}

static OAColorCollectionHandler *ColorHandlerInTableRowScrollingIfNeeded(UITableView *tableView, NSIndexPath *indexPath)
{
    if (tableView.window && indexPath && indexPath.section >= 0 && indexPath.row >= 0 && indexPath.section < tableView.numberOfSections && indexPath.row < [tableView numberOfRowsInSection:indexPath.section] && ![tableView.indexPathsForVisibleRows containsObject:indexPath])
    {
        [tableView scrollToRowAtIndexPath:indexPath atScrollPosition:UITableViewScrollPositionNone animated:NO];
        [tableView layoutIfNeeded];
    }
    return ColorHandlerInTableRow(tableView, indexPath);
}

static UIViewController *PresentationRootViewController(UIViewController *viewController)
{
    while (viewController.parentViewController)
        viewController = viewController.parentViewController;
    return viewController;
}

static UIViewController *ViewControllerOwningView(UIView *view)
{
    UIResponder *responder = view;
    while (responder && ![responder isKindOfClass:UIViewController.class])
        responder = responder.nextResponder;
    return (UIViewController *)responder;
}

static UIView *ViewOfAccessibilityElement(id element)
{
    while ([element isKindOfClass:UIAccessibilityElement.class])
        element = ((UIAccessibilityElement *)element).accessibilityContainer;
    return [element isKindOfClass:UIView.class] ? element : nil;
}

static BOOL IsAccessibilityElementInView(id element, UIView *view)
{
    UIView *elementView = ViewOfAccessibilityElement(element);
    return view.window != nil && elementView.window != nil && [elementView isDescendantOfView:view];
}

static BOOL IsPaletteScreenActive(UIViewController *paletteScreenViewController)
{
    return paletteScreenViewController.viewIfLoaded.window != nil && !paletteScreenViewController.presentedViewController;
}

@interface OAAccessibilityFocusSnapshot : NSObject

- (instancetype)initWithElement:(id)element;
- (BOOL)matchesElement:(id)element;

@end

@implementation OAAccessibilityFocusSnapshot
{
    __weak id _element;
    __weak id _anchor;
    NSArray<NSIndexPath *> *_listPath;
    BOOL _isListCell;
    Class _elementClass;
    NSString *_label;
}

- (instancetype)initWithElement:(id)element
{
    self = [super init];
    if (self)
    {
        UIView *view = ViewOfAccessibilityElement(element);
        BOOL isListView = [view isKindOfClass:UITableView.class] || [view isKindOfClass:UICollectionView.class];
        _element = element;
        _elementClass = [element class];
        _label = [element accessibilityLabel];
        _isListCell = [view isKindOfClass:UITableViewCell.class] || [view isKindOfClass:UICollectionViewCell.class] || (isListView && ![element isKindOfClass:UIView.class]);

        id anchor = ViewControllerOwningView(view);
        NSMutableArray<NSIndexPath *> *listPath = [NSMutableArray array];
        UIScreen *screen = view.window.windowScene.screen;
        if (screen)
        {
            CGRect frame = [element accessibilityFrame];
            CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
            for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview)
            {
                CGPoint point = [ancestor convertPoint:center fromCoordinateSpace:screen.coordinateSpace];
                NSIndexPath *indexPath = nil;
                if ([ancestor isKindOfClass:UITableView.class])
                    indexPath = [(UITableView *)ancestor indexPathForRowAtPoint:point];
                else if ([ancestor isKindOfClass:UICollectionView.class])
                    indexPath = [(UICollectionView *)ancestor indexPathForItemAtPoint:point];
                if (indexPath)
                {
                    [listPath insertObject:indexPath atIndex:0];
                    anchor = ancestor;
                }
            }
        }
        _anchor = anchor;
        _listPath = [listPath copy];
    }
    return self;
}

- (BOOL)matchesElement:(id)element
{
    if (!element)
        return NO;
    if (element == _element)
        return YES;

    id anchor = _anchor;
    if (!anchor)
        return NO;

    OAAccessibilityFocusSnapshot *candidate = [[OAAccessibilityFocusSnapshot alloc] initWithElement:element];
    id candidateAnchor = candidate->_anchor;
    if (candidateAnchor != anchor || candidate->_isListCell != _isListCell || ![candidate->_listPath isEqualToArray:_listPath])
        return NO;

    return _isListCell || (candidate->_elementClass == _elementClass && (candidate->_label == _label || [candidate->_label isEqualToString:_label]));
}

@end

static BOOL CanMoveAccessibilityFocus(OAAccessibilityFocusSnapshot *restoredFocus, UIViewController *paletteScreenViewController)
{
    if (!IsPaletteScreenActive(paletteScreenViewController))
        return NO;

    id focusedElement = UIAccessibilityFocusedElement(UIAccessibilityNotificationVoiceOverIdentifier);
    return !IsAccessibilityElementInView(focusedElement, paletteScreenViewController.viewIfLoaded) || [restoredFocus matchesElement:focusedElement];
}

@interface OAColorCollectionHandler () <ColorCollectionViewControllerDelegate, OAColorPickerViewControllerDelegate, UIColorPickerViewControllerDelegate>

@property(nonatomic) NSIndexPath *selectedIndexPath;

@end

@implementation OAColorCollectionHandler
{
    NSMutableArray<NSMutableArray<OASPaletteItemSolid *> *> *_data;
    NSMutableArray<OAColorsAppearanceCategory *> *_categories;
    NSMutableDictionary<NSString *, OAColorsAppearanceCategory *> *_categoriesByKeyName;
    NSString *_selectedCategoryKey;
    NSIndexPath *_editColorIndexPath;
    OASPaletteItemSolid *_addedColorItem;
    BOOL _isStartedNewColorAdding;
    BOOL _isFavoriteList;
    NSInteger _runningBatchUpdatesCount;
    NSMutableArray<dispatch_block_t> *_blocksAfterBatchUpdates;
}

@synthesize delegate;

- (NSMutableArray<NSMutableArray<OASPaletteItemSolid *> *> *) getData
{
    return _data;
}

#pragma mark - Initialization

- (instancetype)initWithData:(NSArray<NSArray<OASPaletteItemSolid *> *> *)data isFavoriteList:(BOOL)isFavoriteList
{
    self = [super initWithData:data collectionView:nil];
    if (self)
    {
        _categories = [NSMutableArray array];
        _categoriesByKeyName = [NSMutableDictionary dictionary];
        _selectedCategoryKey = @"";
        _isFavoriteList = isFavoriteList;
        [self setup];
    }
    return self;
}

- (void)setup
{
    [self initColorCategories];
    [self selectCategoryWithName:kSolidColorKey];
}

- (void)setupDefaultCategory
{
    if (!_groupColors)
        return;

    BOOL allEqual = YES;
    UIColor *first = _groupColors.firstObject;

    for (UIColor *icon in _groupColors)
    {
        if (![icon isEqual:first])
        {
            allEqual = NO;
            break;
        }
    }

    [self selectCategoryWithName:_isFavoriteList && !allEqual ? kOriginalKey : kSolidColorKey];
}

#pragma mark - Base UI

- (NSString *)getCellIdentifier
{
    return OAColorsCollectionViewCell.reuseIdentifier;
}

- (UIMenu *)getMenuForItem:(NSIndexPath *)indexPath collectionView:(UICollectionView *)collectionView
{
    if (_data.count <= indexPath.section || _data[indexPath.section].count <= indexPath.row)
        return nil;

    NSMutableArray<UIMenuElement *> *menuElements = [NSMutableArray array];
    __weak __typeof(self) weakSelf = self;
    OASPaletteItemSolid *colorItem = _data[indexPath.section][indexPath.row];

    UIAction *editAction = [UIAction actionWithTitle:OALocalizedString(@"shared_string_edit") image:[[UIImage systemImageNamed:@"pencil"] resizedMenuImage] identifier:nil handler:^(__kindof UIAction * _Nonnull action) {
        NSIndexPath *currentIndexPath = [weakSelf indexForColorItem:colorItem];
        if (currentIndexPath)
            [weakSelf onContextMenuItemEdit:currentIndexPath];
    }];
    editAction.accessibilityLabel = OALocalizedString(@"shared_string_edit_color");
    [menuElements addObject:editAction];

    UIAction *duplicateAction = [UIAction actionWithTitle:OALocalizedString(@"shared_string_duplicate") image:[[UIImage systemImageNamed:@"doc.on.doc"] resizedMenuImage] identifier:nil handler:^(__kindof UIAction * _Nonnull action) {
        NSIndexPath *currentIndexPath = [weakSelf indexForColorItem:colorItem];
        if (currentIndexPath)
            [weakSelf duplicateItemFromContextMenu:currentIndexPath];
    }];
    duplicateAction.accessibilityLabel = OALocalizedString(@"shared_string_duplicate_color");
    [menuElements addObject:duplicateAction];

    UIAction *deleteAction = [UIAction actionWithTitle:OALocalizedString(@"shared_string_delete") image:[[UIImage systemImageNamed:@"trash"] resizedMenuImage] identifier:nil handler:^(__kindof UIAction * _Nonnull action) {
        NSIndexPath *currentIndexPath = [weakSelf indexForColorItem:colorItem];
        if (currentIndexPath)
            [weakSelf deleteItemFromContextMenu:currentIndexPath];
    }];
    deleteAction.accessibilityLabel = OALocalizedString(@"shared_string_delete_color");
    deleteAction.attributes = UIMenuElementAttributesDestructive;

    [menuElements addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[deleteAction]]];
    return [UIMenu menuWithChildren:menuElements];
}

- (UIMenu *)buildTopButtonContextMenu
{
    NSMutableArray<UIMenuElement *> *topMenuElements = [NSMutableArray array];
    NSMutableArray<UIMenuElement *> *bottomMenuElements = [NSMutableArray array];

    for (OAColorsAppearanceCategory *category in _categories)
        [self updateMenuElements: [category.key isEqualToString:kOriginalKey] ? topMenuElements : bottomMenuElements withCategory:category];

    UIMenu *topMenu = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:topMenuElements];
    UIMenu *bottomMenu = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:bottomMenuElements];

    return [UIMenu menuWithTitle:@"" children:@[topMenu, bottomMenu]];
}

- (void)updateMenuElements:(NSMutableArray<UIMenuElement *> *)menuElements
              withCategory:(OAColorsAppearanceCategory *)category
{
    UIAction *action = [UIAction actionWithTitle:category.translatedName
                                           image:nil
                                      identifier:nil
                                         handler:^(__kindof UIAction * _Nonnull action) {
        [self onMenuItemSelectedWithName:category.key];
    }];

    [menuElements addObject:action];
}

- (void)onMenuItemSelectedWithName:(NSString *)name
{
    OAColorsAppearanceCategory *category = _categoriesByKeyName[name];
    if (category)
    {
        [self selectCategoryWithName:name];
    }
}

- (void)selectCategoryWithName:(NSString *)categoryKey
{
    _selectedCategoryKey = categoryKey;

    OAColorsAppearanceCategory *category = _categoriesByKeyName[categoryKey];
    if (category)
    {
        [self updateHostCellIfNeeded];

        if (self.hostCell)
            [self.handlerDelegate onCategorySelectedWith:self.hostCell];
    }
}

- (BOOL)isOriginalSelected
{
    return [_selectedCategoryKey isEqualToString:kOriginalKey];
}

- (void)updateHostCellIfNeeded
{
    [self updateTopButtonName];
    [self updateHostCellIfOriginalCategory:[_selectedCategoryKey isEqualToString:kOriginalKey]];
}

- (void)updateTopButtonName
{
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold];

    OAColorsAppearanceCategory *category = _categoriesByKeyName[_selectedCategoryKey];
    if (category)
    {
        UIImage *iconImage = [UIImage systemImageNamed:@"chevron.up.chevron.down" withConfiguration:config];
        if (iconImage)
        {
            iconImage = [iconImage imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];

            NSTextAttachment *attachment = [[NSTextAttachment alloc] init];
            attachment.image = iconImage;

            NSAttributedString *imageString = [NSAttributedString attributedStringWithAttachment:attachment];

            NSMutableAttributedString *attributedString = [[NSMutableAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@ ", category.translatedName]];
            [attributedString appendAttributedString:imageString];

            OAColorsPaletteCell *cell = (OAColorsPaletteCell *)self.hostCell;
            [cell.topButton setAttributedTitle:attributedString forState:UIControlStateNormal];
            cell.topButton.accessibilityLabel = category.translatedName;
        }
    }
}

- (void)updateHostCellIfOriginalCategory:(BOOL)isOriginal
{
    OAColorsPaletteCell *cell = (OAColorsPaletteCell *)self.hostCell;
    [self.hostCell collectionStackViewVisibility:!isOriginal];
    cell.descriptionLabelStackView.hidden = !isOriginal;
    cell.bottomButtonStackView.hidden = isOriginal;
    cell.separatorOffsetViewWidth.constant = isOriginal ? 20 : 0;
}

#pragma mark - Data

- (void)initColorCategories
{
    [self initOriginalCategory];
    [self initSolidColorCategory];

    for (OAColorsAppearanceCategory *category in _categories)
        _categoriesByKeyName[category.key] = category;
}

- (void)initOriginalCategory
{
    OAColorsAppearanceCategory *category = [[OAColorsAppearanceCategory alloc] initWithKey:kOriginalKey translatedName:OALocalizedString(@"shared_string_original")];
    [_categories addObject:category];
}

- (void)initSolidColorCategory
{
    OAColorsAppearanceCategory *category = [[OAColorsAppearanceCategory alloc] initWithKey:kSolidColorKey translatedName:OALocalizedString(@"track_coloring_solid")];
    [_categories addObject:category];
}

- (void)addAndSelectColor:(NSIndexPath *)indexPath newItem:(OASPaletteItemSolid *)newItem
{
    UICollectionView *collectionView = [self getCollectionView];
    if (!collectionView)
        return;

    __weak __typeof(self) weakSelf = self;
    [self setSelectedIndexPath:indexPath];
    [self insertItem:newItem atIndexPath:self.selectedIndexPath];
    [self performBatchUpdates:^{
        [collectionView insertItemsAtIndexPaths:@[indexPath]];
        [weakSelf.delegate onCollectionItemSelected:weakSelf.selectedIndexPath selectedItem:newItem collectionView:collectionView shouldDismiss:NO];
    } collectionView:collectionView completion:^{
        [weakSelf reloadHostCellIfHeightChanged];
        [weakSelf updateVisibleSelectionState];
        [weakSelf scrollToIndexPathIfNeeded:weakSelf.selectedIndexPath];
    }];
}

- (void)reloadHostCellIfHeightChanged
{
    if (self.hostCell && [self.hostCell needUpdateHeight] && [self.delegate respondsToSelector:@selector(reloadCollectionData)])
        [self.delegate reloadCollectionData];
}

- (void)performBatchUpdates:(void (^)(void))updates collectionView:(UICollectionView *)collectionView completion:(void (^)(void))completion
{
    _runningBatchUpdatesCount++;
    __weak __typeof(self) weakSelf = self;
    [collectionView performBatchUpdates:updates completion:^(BOOL finished) {
        if (completion)
            completion();
        [weakSelf finishBatchUpdates];
    }];
}

- (void)finishBatchUpdates
{
    if (_runningBatchUpdatesCount > 0)
        _runningBatchUpdatesCount--;
    if (_runningBatchUpdatesCount > 0 || _blocksAfterBatchUpdates.count == 0)
        return;

    NSArray<dispatch_block_t> *blocks = [_blocksAfterBatchUpdates copy];
    [_blocksAfterBatchUpdates removeAllObjects];
    dispatch_async(dispatch_get_main_queue(), ^{
        for (dispatch_block_t block in blocks)
            block();
    });
}

- (void)performAfterBatchUpdates:(dispatch_block_t)block
{
    if (_runningBatchUpdatesCount == 0)
    {
        block();
        return;
    }

    if (!_blocksAfterBatchUpdates)
        _blocksAfterBatchUpdates = [NSMutableArray array];
    [_blocksAfterBatchUpdates addObject:block];
}

- (void) scrollToIndexPathIfNeeded:(NSIndexPath *)indexPath
{
    UICollectionView *collectionView = [self getCollectionView];
    if (!collectionView)
        return;

    NSInteger rowsCount = [collectionView numberOfItemsInSection:indexPath.section];
    if (![collectionView.indexPathsForVisibleItems containsObject:indexPath] && indexPath.row < (rowsCount - 1))
    {
        [collectionView scrollToItemAtIndexPath:indexPath
                               atScrollPosition:[self getScrollDirection] == UICollectionViewScrollDirectionHorizontal
                                                    ? UICollectionViewScrollPositionCenteredHorizontally
                                                    : UICollectionViewScrollPositionCenteredVertically
                                       animated:YES];
    }
}

- (void)addColor:(NSIndexPath *)indexPath newItem:(OASPaletteItemSolid *)newItem
{
    UICollectionView *collectionView = [self getCollectionView];
    if (!collectionView)
        return;

    [self insertItem:newItem atIndexPath:indexPath];
    if (self.selectedIndexPath && indexPath.row <= self.selectedIndexPath.row)
        [self setSelectedIndexPath:[NSIndexPath indexPathForRow:self.selectedIndexPath.row + 1 inSection:self.selectedIndexPath.section]];

    __weak __typeof(self) weakSelf = self;
    [self performBatchUpdates:^{
        [collectionView insertItemsAtIndexPaths:@[indexPath]];
    } collectionView:collectionView completion:^{
        if (weakSelf.isOpenedFromAllColorsScreen)
            [weakSelf reloadHostCellIfHeightChanged];
        [weakSelf updateVisibleSelectionState];
        [weakSelf scrollToIndexPathIfNeeded:indexPath];
    }];
}

- (void)removeColor:(NSIndexPath *)indexPath
{
    UICollectionView *collectionView = [self getCollectionView];
    if (!collectionView)
        return;

    NSIndexPath *previousSelectedIndexPath = [self.selectedIndexPath copy];
    [self removeItem:indexPath];
    if ([indexPath isEqual:self.selectedIndexPath])
        [self setSelectedIndexPath:[self itemsCount:indexPath.section] > 0 ? [NSIndexPath indexPathForRow:0 inSection:indexPath.section] : nil];
    else if (self.selectedIndexPath && indexPath.row < self.selectedIndexPath.row)
        [self setSelectedIndexPath:[NSIndexPath indexPathForRow:self.selectedIndexPath.row - 1 inSection:self.selectedIndexPath.section]];

    __weak __typeof(self) weakSelf = self;
    [self performBatchUpdates:^{
        [collectionView deleteItemsAtIndexPaths:@[indexPath]];
    } collectionView:collectionView completion:^{
        if ([indexPath isEqual:previousSelectedIndexPath] && weakSelf.selectedIndexPath)
            [collectionView reloadItemsAtIndexPaths:@[weakSelf.selectedIndexPath]];
        [weakSelf updateVisibleSelectionState];
        if ([indexPath isEqual:weakSelf.selectedIndexPath])
            [weakSelf scrollToIndexPathIfNeeded:weakSelf.selectedIndexPath];
        if (weakSelf.isOpenedFromAllColorsScreen)
            [weakSelf reloadHostCellIfHeightChanged];
    }];
}

- (NSIndexPath *)getSelectedIndexPath
{
    return _selectedIndexPath;
}

- (void)setSelectedIndexPath:(NSIndexPath *)selectedIndexPath
{
    _selectedIndexPath = selectedIndexPath;
}

- (OASPaletteItemSolid *)getSelectedItem
{
    if (!_selectedIndexPath || _selectedIndexPath.section < 0 || _selectedIndexPath.row < 0 || _data.count <= _selectedIndexPath.section || _data[_selectedIndexPath.section].count <= _selectedIndexPath.row)
        return nil;

    return _data[_selectedIndexPath.section][_selectedIndexPath.row];
}

- (void)setSelectionItem:(OASPaletteItemSolid *)item
{
    NSIndexPath *indexPath = [self indexForColorItem:item];
    if (indexPath)
        _selectedIndexPath = indexPath;
}

- (BOOL)isColorItemSelected:(OASPaletteItemSolid *)item
{
    return [[OAGPXAppearanceCollection sharedInstance] isSameColorItem:[self getSelectedItem] secondItem:item];
}

- (void)generateData:(NSArray<NSArray<OASPaletteItemSolid *> *> *)data
{
    NSMutableArray<NSMutableArray<OASPaletteItemSolid *> *> *newData = [NSMutableArray array];
    for (NSArray *items in data)
    {
        [newData addObject:[NSMutableArray arrayWithArray:items]];
    }
    _data = newData;
}

- (void)insertItem:(OASPaletteItemSolid *)newItem atIndexPath:(NSIndexPath *)indexPath
{
    if (_data.count > indexPath.section && (indexPath.row == 0 || _data[indexPath.section].count > indexPath.row - 1))
        [_data[indexPath.section] insertObject:newItem atIndex:indexPath.row];
}

- (void)replaceItem:(OASPaletteItemSolid *)newItem atIndexPath:(NSIndexPath *)indexPath
{
    if (!newItem || _data.count <= indexPath.section || _data[indexPath.section].count <= indexPath.row)
        return;

    _data[indexPath.section][indexPath.row] = newItem;
    UICollectionView *collectionView = [self getCollectionView];
    if (collectionView)
        [collectionView reloadItemsAtIndexPaths:@[indexPath]];
}

- (void)replaceColorItem:(OASPaletteItemSolid *)colorItem newItem:(OASPaletteItemSolid *)newItem
{
    NSIndexPath *indexPath = [self indexForColorItem:colorItem];
    if (indexPath)
        [self replaceItem:newItem atIndexPath:indexPath];
}

- (void)addColorItem:(OASPaletteItemSolid *)newItem afterColorItem:(OASPaletteItemSolid *)colorItem
{
    NSIndexPath *indexPath = [self indexForColorItem:colorItem];
    if (indexPath && ![self indexForColorItem:newItem])
        [self addColor:[NSIndexPath indexPathForRow:indexPath.row + 1 inSection:indexPath.section] newItem:newItem];
}

- (void)removeColorItem:(OASPaletteItemSolid *)colorItem
{
    NSIndexPath *indexPath = [self indexForColorItem:colorItem];
    if (!indexPath)
        return;

    if ([[OAGPXAppearanceCollection sharedInstance] isSameColorItem:[self getSelectedItem] secondItem:colorItem])
        [self setSelectedIndexPath:nil];
    [self removeColor:indexPath];
}

- (void)removeItem:(NSIndexPath *)indexPath
{
    if (_data.count > indexPath.section && _data[indexPath.section].count > indexPath.row)
        [_data[indexPath.section] removeObjectAtIndex:indexPath.row];
}

- (NSInteger)itemsCount:(NSInteger)section
{
    return _data[section].count;
}

- (void)updateVisibleSelectionState
{
    UICollectionView *collectionView = [self getCollectionView];
    if (!collectionView)
        return;
    
    for (NSIndexPath *indexPath in collectionView.indexPathsForVisibleItems)
    {
        if (_data.count <= indexPath.section || _data[indexPath.section].count <= indexPath.row)
            continue;
        
        OAColorsCollectionViewCell *cell = (OAColorsCollectionViewCell *)[collectionView cellForItemAtIndexPath:indexPath];
        if (![cell isKindOfClass:OAColorsCollectionViewCell.class])
            continue;
        
        BOOL isSelected = [self isColorItemSelected:_data[indexPath.section][indexPath.row]];
        cell.selectionView.layer.borderWidth = isSelected ? 2 : 0;
        cell.selectionView.layer.borderColor = isSelected ? [UIColor colorNamed:ACColorNameIconColorActive].CGColor : UIColor.clearColor.CGColor;
        cell.accessibilityTraits = [ColorCollectionHandlerAccessibility traitsForSelected:isSelected];
    }
}

- (UICollectionViewCell *)getCollectionViewCell:(NSIndexPath *)indexPath
{
    OAColorsCollectionViewCell *cell = [[self getCollectionView] dequeueReusableCellWithReuseIdentifier:[self getCellIdentifier] forIndexPath:indexPath];
    OASPaletteItemSolid *colorItem = _data[indexPath.section][indexPath.row];
    NSInteger colorValue = colorItem.colorInt;
    if (colorValue == kWhiteColor)
    {
        cell.colorView.layer.borderWidth = 1;
        cell.colorView.layer.borderColor = UIColorFromRGB(color_tint_gray).CGColor;
    }
    else
    {
        cell.colorView.layer.borderWidth = 0;
    }

    UIColor *color = UIColorFromARGB(colorValue);
    cell.colorView.backgroundColor = color;
    cell.backgroundImageView.image = [UIImage templateImageNamed:ACImageNameBgColorChessboardPattern];
    cell.backgroundImageView.tintColor = UIColorFromRGB(colorValue);

    BOOL isSelected = [self isColorItemSelected:colorItem];
    if (isSelected)
    {
        cell.selectionView.layer.borderWidth = 2;
        cell.selectionView.layer.borderColor = [UIColor colorNamed:ACColorNameIconColorActive].CGColor;
    }
    else
    {
        cell.selectionView.layer.borderWidth = 0;
        cell.selectionView.layer.borderColor = UIColor.clearColor.CGColor;
    }
    [self configureAccessibilityForCell:cell colorItem:colorItem selected:isSelected];
    return cell;
}

#pragma mark - Accessibility

+ (NSString *)accessibilityLabelForColorInt:(NSInteger)colorInt
{
    return [ColorCollectionHandlerAccessibility labelForColorInt:colorInt];
}

- (void)configureAccessibilityForCell:(OAColorsCollectionViewCell *)cell colorItem:(OASPaletteItemSolid *)colorItem selected:(BOOL)selected
{
    [ColorCollectionHandlerAccessibility configure:cell colorInt:colorItem.colorInt selected:selected customActions:[self accessibilityCustomActionsForColorItem:colorItem]];
}

- (NSArray<UIAccessibilityCustomAction *> *)accessibilityCustomActionsForColorItem:(OASPaletteItemSolid *)colorItem
{
    NSMutableArray<UIAccessibilityCustomAction *> *actions = [NSMutableArray array];
    __weak __typeof(self) weakSelf = self;

    if (colorItem.isEditable)
    {
        [actions addObject:[[UIAccessibilityCustomAction alloc] initWithName:OALocalizedString(@"shared_string_edit_color") actionHandler:^BOOL(UIAccessibilityCustomAction * _Nonnull customAction) {
            NSIndexPath *indexPath = [weakSelf indexForColorItem:colorItem];
            if (!indexPath)
                return NO;

            [weakSelf onContextMenuItemEdit:indexPath];
            return YES;
        }]];
    }

    [actions addObject:[[UIAccessibilityCustomAction alloc] initWithName:OALocalizedString(@"shared_string_duplicate_color") actionHandler:^BOOL(UIAccessibilityCustomAction * _Nonnull customAction) {
        __typeof(self) strongSelf = weakSelf;
        OASPaletteItemSolid *actualColorItem = [strongSelf actualColorItem:colorItem];
        if (!actualColorItem)
            return NO;

        OAColorAccessibilityFocusMover moveAccessibilityFocus = [strongSelf accessibilityFocusMover];
        OASPaletteItemSolid *duplicatedColorItem = [strongSelf duplicateColorItem:actualColorItem];
        if (duplicatedColorItem && ![duplicatedColorItem.id isEqualToString:actualColorItem.id])
            moveAccessibilityFocus(duplicatedColorItem, nil, nil);
        return YES;
    }]];

    if (colorItem.isEditable)
    {
        [actions addObject:[[UIAccessibilityCustomAction alloc] initWithName:OALocalizedString(@"shared_string_delete_color") actionHandler:^BOOL(UIAccessibilityCustomAction * _Nonnull customAction) {
            __typeof(self) strongSelf = weakSelf;
            NSIndexPath *indexPath = [strongSelf indexForColorItem:colorItem];
            if (!indexPath)
                return NO;

            NSArray<OASPaletteItemSolid *> *items = [[strongSelf getData][indexPath.section] copy];
            OASPaletteItemSolid *actualColorItem = items[indexPath.row];
            OASPaletteItemSolid *nextFocusedColorItem = nil;
            if (indexPath.row + 1 < items.count)
                nextFocusedColorItem = items[indexPath.row + 1];
            else if (indexPath.row > 0)
                nextFocusedColorItem = items[indexPath.row - 1];

            OAColorAccessibilityFocusMover moveAccessibilityFocus = [strongSelf accessibilityFocusMover];
            [strongSelf deleteColorItem:actualColorItem];
            moveAccessibilityFocus(nextFocusedColorItem, nil, nil);
            return YES;
        }]];
    }

    return [actions copy];
}

- (OASPaletteItemSolid *)actualColorItem:(OASPaletteItemSolid *)colorItem
{
    NSIndexPath *indexPath = [self indexForColorItem:colorItem];
    return indexPath ? _data[indexPath.section][indexPath.row] : nil;
}

- (OAColorAccessibilityFocusMover)accessibilityFocusMover
{
    UIView *view = [self getCollectionView];
    while (view && ![view isKindOfClass:OACollectionSingleLineTableViewCell.class])
        view = view.superview;

    OACollectionSingleLineTableViewCell *hostTableCell = (OACollectionSingleLineTableViewCell *)view;
    UITableView *tableView = [hostTableCell getTableView];
    NSIndexPath *hostIndexPath = hostTableCell ? [tableView indexPathForCell:hostTableCell] : nil;
    return [self.class accessibilityFocusMoverInTableView:tableView atIndexPath:hostIndexPath fallbackHandler:self];
}

+ (OAColorAccessibilityFocusMover)accessibilityFocusMoverInTableView:(UITableView *)tableView atIndexPath:(NSIndexPath *)hostIndexPath fallbackHandler:(OAColorCollectionHandler *)fallbackHandler
{
    __weak OAColorCollectionHandler *weakFallbackHandler = fallbackHandler;
    __weak UITableView *weakTableView = tableView;
    return ^(OASPaletteItemSolid *colorItem, UIView *focusedView, BOOL (^canMoveFocus)(void)) {
        if (!UIAccessibilityIsVoiceOverRunning())
            return;

        dispatch_async(dispatch_get_main_queue(), ^{
            if (canMoveFocus && !canMoveFocus())
                return;

            OAColorCollectionHandler *rowHandler = ColorHandlerInTableRowScrollingIfNeeded(weakTableView, hostIndexPath) ?: weakFallbackHandler;
            [rowHandler performAfterBatchUpdates:^{
                if (canMoveFocus && !canMoveFocus())
                    return;

                [weakTableView layoutIfNeeded];
                OAColorCollectionHandler *handler = ColorHandlerInTableRow(weakTableView, hostIndexPath) ?: weakFallbackHandler;
                UIView *focusTarget = [handler accessibilityFocusTargetForColorItem:colorItem];
                if (!focusTarget.window || (focusedView && focusTarget == focusedView))
                    return;

                UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, focusTarget);
            }];
        });
    };
}

- (void)moveAccessibilityFocusToColorItem:(OASPaletteItemSolid *)colorItem
{
    [self accessibilityFocusMover](colorItem, nil, nil);
}

- (void)moveAccessibilityFocusToColorItem:(OASPaletteItemSolid *)colorItem afterDismissingViewController:(UIViewController *)viewController
{
    [self accessibilityFocusMoverToColorItem:colorItem](viewController);
}

- (void (^)(UIViewController *))accessibilityFocusMoverToColorItem:(OASPaletteItemSolid *)colorItem
{
    return [self.class accessibilityFocusMover:[self accessibilityFocusMover] paletteView:[self getCollectionView] afterDismissingToColorItem:colorItem];
}

+ (void (^)(UIViewController *))accessibilityFocusMoverToColorItem:(OASPaletteItemSolid *)colorItem inTableView:(UITableView *)tableView atIndexPath:(NSIndexPath *)indexPath
{
    return [self accessibilityFocusMover:[self accessibilityFocusMoverInTableView:tableView atIndexPath:indexPath fallbackHandler:nil] paletteView:tableView afterDismissingToColorItem:colorItem];
}

+ (void (^)(UIViewController *))accessibilityFocusMover:(OAColorAccessibilityFocusMover)moveAccessibilityFocus paletteView:(UIView *)paletteView afterDismissingToColorItem:(OASPaletteItemSolid *)colorItem
{
    __weak UIView *weakPaletteView = paletteView;
    return ^(UIViewController *dismissedViewController) {
        if (!colorItem || !UIAccessibilityIsVoiceOverRunning())
            return;

        UIViewController *paletteScreenViewController = PresentationRootViewController(ViewControllerOwningView(weakPaletteView)) ?: PresentationRootViewController(dismissedViewController.presentingViewController);
        __weak UIViewController *weakPaletteScreenViewController = paletteScreenViewController;
        dispatch_block_t moveAfterFocusRestored = ^{
            [self performAfterAccessibilityFocusRestoredInViewController:paletteScreenViewController block:^(OAAccessibilityFocusSnapshot *restoredFocus) {
                id focusedElement = UIAccessibilityFocusedElement(UIAccessibilityNotificationVoiceOverIdentifier);
                moveAccessibilityFocus(colorItem, [focusedElement isKindOfClass:UIView.class] ? focusedElement : nil, ^BOOL{
                    return CanMoveAccessibilityFocus(restoredFocus, weakPaletteScreenViewController);
                });
            }];
        };
        id<UIViewControllerTransitionCoordinator> transitionCoordinator = dismissedViewController.transitionCoordinator;
        if (transitionCoordinator)
        {
            [transitionCoordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> _Nonnull context) {
                if (!context.isCancelled)
                    moveAfterFocusRestored();
            }];
        }
        else
        {
            moveAfterFocusRestored();
        }
    };
}

+ (void)performAfterAccessibilityFocusRestoredInViewController:(UIViewController *)paletteScreenViewController block:(void (^)(OAAccessibilityFocusSnapshot *restoredFocus))block
{
    id focusedElement = UIAccessibilityFocusedElement(UIAccessibilityNotificationVoiceOverIdentifier);
    if (IsAccessibilityElementInView(focusedElement, paletteScreenViewController.viewIfLoaded))
    {
        block([[OAAccessibilityFocusSnapshot alloc] initWithElement:focusedElement]);
        return;
    }

    __weak UIViewController *weakPaletteScreenViewController = paletteScreenViewController;
    __block id<NSObject> observer = nil;
    __block BOOL finished = NO;
    void (^finish)(id) = ^(id restoredElement) {
        if (finished)
            return;

        finished = YES;
        [[NSNotificationCenter defaultCenter] removeObserver:observer];
        observer = nil;
        block(restoredElement ? [[OAAccessibilityFocusSnapshot alloc] initWithElement:restoredElement] : nil);
    };
    observer = [[NSNotificationCenter defaultCenter] addObserverForName:UIAccessibilityElementFocusedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * _Nonnull notification) {
        if (![notification.userInfo[UIAccessibilityAssistiveTechnologyKey] isEqualToString:UIAccessibilityNotificationVoiceOverIdentifier])
            return;

        id element = notification.userInfo[UIAccessibilityFocusedElementKey];
        if (IsAccessibilityElementInView(element, weakPaletteScreenViewController.viewIfLoaded))
            finish(element);
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kAccessibilityFocusRestoreTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        id element = UIAccessibilityFocusedElement(UIAccessibilityNotificationVoiceOverIdentifier);
        finish(IsAccessibilityElementInView(element, weakPaletteScreenViewController.viewIfLoaded) ? element : nil);
    });
}

- (UIView *)accessibilityFocusTargetForColorItem:(OASPaletteItemSolid *)colorItem
{
    UICollectionView *collectionView = [self getCollectionView];
    NSIndexPath *indexPath = colorItem ? [self indexForColorItem:colorItem] : nil;
    if (collectionView && indexPath)
    {
        UICollectionViewLayoutAttributes *attributes = [collectionView layoutAttributesForItemAtIndexPath:indexPath];
        if (attributes && !CGRectContainsRect(collectionView.bounds, attributes.frame))
        {
            [collectionView scrollToItemAtIndexPath:indexPath
                                   atScrollPosition:[self getScrollDirection] == UICollectionViewScrollDirectionHorizontal
                                                        ? UICollectionViewScrollPositionCenteredHorizontally
                                                        : UICollectionViewScrollPositionCenteredVertically
                                           animated:NO];
        }
        [collectionView layoutIfNeeded];
        UICollectionViewCell *cell = [collectionView cellForItemAtIndexPath:indexPath];
        if (cell)
            return cell;
    }

    if (_isOpenedFromAllColorsScreen)
        return indexPath ? nil : _hostVCOpenColorPickerButton;
    if (self.hostCell && !self.hostCell.rightActionButton.hidden)
        return self.hostCell.rightActionButton;
    return nil;
}

- (NSInteger)sectionsCount
{
    return _data.count;
}

- (void)openColorPickerWithColor:(OASPaletteItemSolid *)colorItem sourceView:(UIView *)sourceView newColorAdding:(BOOL)newColorAdding
{
    if (_hostVC)
    {
        _isStartedNewColorAdding = newColorAdding;
        _addedColorItem = nil;
        OAColorPickerViewController *colorViewController = [[OAColorPickerViewController alloc] init];
        colorViewController.delegate = self;
        colorViewController.closingDelegete = self;
        colorViewController.selectedColor = UIColorFromARGB(colorItem.colorInt);
        if (sourceView)
        {
            colorViewController.modalPresentationStyle = UIModalPresentationPopover;
            colorViewController.popoverPresentationController.sourceView = sourceView;
        }
        else if (_hostVCOpenColorPickerButton)
        {
            colorViewController.modalPresentationStyle = UIModalPresentationPopover;
            colorViewController.popoverPresentationController.sourceView = _hostVCOpenColorPickerButton;
        }
        [_hostVC presentViewController:colorViewController animated:YES completion:nil];
    }
}

- (void)openAllColorsScreen
{
    if (_hostVC)
    {
        ItemsCollectionViewController *colorCollectionViewController =
        [[ItemsCollectionViewController alloc] initWithCollectionType:ColorCollectionTypeColorItems items:_data[0] selectedItem:[self getSelectedItem]];
        colorCollectionViewController.delegate = self;
        colorCollectionViewController.hostColorHandler = self;
        [_hostVC showMediumToLargeSheetViewController:colorCollectionViewController];
    }
}

- (void)onItemSelected:(NSIndexPath *)indexPath collectionView:(UICollectionView *)collectionView
{
    [self onItemSelected:indexPath collectionView:collectionView shouldMoveAccessibilityFocus:YES];
}

- (void)onItemSelected:(NSIndexPath *)indexPath collectionView:(UICollectionView *)collectionView shouldMoveAccessibilityFocus:(BOOL)shouldMoveAccessibilityFocus
{
    if ([self isItemAtIndexPath:indexPath inCollectionView:collectionView])
        [self selectItemKeepingCellsAtIndexPath:indexPath collectionView:collectionView shouldMoveAccessibilityFocus:shouldMoveAccessibilityFocus];
    else
        [super onItemSelected:indexPath collectionView:collectionView];

    if (_isOpenedFromAllColorsScreen && _hostColorHandler)
        [_hostColorHandler selectItemFromAllColorsScreenAtIndexPath:indexPath];
}

- (void)selectItemKeepingCellsAtIndexPath:(NSIndexPath *)indexPath collectionView:(UICollectionView *)collectionView shouldMoveAccessibilityFocus:(BOOL)shouldMoveAccessibilityFocus
{
    OASPaletteItemSolid *selectedColorItem = _data[indexPath.section][indexPath.row];
    UICollectionViewCell *selectedCell = [collectionView cellForItemAtIndexPath:indexPath];
    OAColorAccessibilityFocusMover moveAccessibilityFocus = [self accessibilityFocusMover];

    NSIndexPath *previousSelectedIndexPath = self.selectedIndexPath;
    [self setSelectedIndexPath:indexPath];
    NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray arrayWithObject:indexPath];
    if (![previousSelectedIndexPath isEqual:indexPath] && [self isItemAtIndexPath:previousSelectedIndexPath inCollectionView:collectionView])
        [indexPaths addObject:previousSelectedIndexPath];
    [collectionView reconfigureItemsAtIndexPaths:indexPaths];

    if (self.delegate)
        [self.delegate onCollectionItemSelected:indexPath selectedItem:selectedColorItem collectionView:collectionView shouldDismiss:YES];

    if (shouldMoveAccessibilityFocus)
        moveAccessibilityFocus(selectedColorItem, selectedCell, nil);
}

- (void)selectItemFromAllColorsScreenAtIndexPath:(NSIndexPath *)indexPath
{
    [super onItemSelected:indexPath collectionView:[self getCollectionView]];
}

- (BOOL)isItemAtIndexPath:(NSIndexPath *)indexPath inCollectionView:(UICollectionView *)collectionView
{
    if (!indexPath || !collectionView || indexPath.section < 0 || indexPath.row < 0)
        return NO;

    NSInteger sectionsCount = MIN((NSInteger)_data.count, collectionView.numberOfSections);
    if (indexPath.section >= sectionsCount)
        return NO;

    return indexPath.row < MIN((NSInteger)_data[indexPath.section].count, [collectionView numberOfItemsInSection:indexPath.section]);
}

#pragma mark UIColorPickerViewControllerDelegate

- (void)colorPickerViewController:(UIColorPickerViewController *)viewController didSelectColor:(UIColor *)color continuously:(BOOL)continuously
{
    if (_isStartedNewColorAdding)
    {
        _isStartedNewColorAdding = NO;
        _addedColorItem = [self addAndGetNewColorItem:viewController.selectedColor];
    }
    else
    {
        OASPaletteItemSolid *editingColor = _data[0][0];
        if (_editColorIndexPath)
            editingColor = _data[0][_editColorIndexPath.row];

        int32_t selectedColor = (int32_t) viewController.selectedColor.toARGBNumber;
        if (editingColor.colorInt != selectedColor)
        {
            [self changeColorItem:editingColor withColor:viewController.selectedColor];
        }
    }
}

#pragma mark - OAColorPickerViewControllerDelegate

- (void)onColorPickerDisappear:(OAColorPickerViewController *)colorPicker
{
    OASPaletteItemSolid *focusedColorItem = _addedColorItem;
    if (!focusedColorItem && _editColorIndexPath && _data.count > _editColorIndexPath.section && _data[_editColorIndexPath.section].count > _editColorIndexPath.row)
        focusedColorItem = _data[_editColorIndexPath.section][_editColorIndexPath.row];

    _isStartedNewColorAdding = NO;
    _editColorIndexPath = nil;

    if (focusedColorItem)
        [self moveAccessibilityFocusToColorItem:focusedColorItem afterDismissingViewController:colorPicker];
}

- (void)selectColorItem:(OASPaletteItemSolid *)colorItem
{
    NSIndexPath *prevSelectedColorIndex = [self getSelectedIndexPath];
    NSIndexPath *selectedIndex = [self indexForColorItem:colorItem];
    if (!selectedIndex)
        return;

    [self setSelectedIndexPath:selectedIndex];
    NSArray<NSIndexPath *> *indexPaths = prevSelectedColorIndex ? @[prevSelectedColorIndex, selectedIndex] : @[selectedIndex];
    [[self getCollectionView] reloadItemsAtIndexPaths:indexPaths];
    [self scrollToIndexPathIfNeeded:selectedIndex];

    if (self.delegate)
    {
        [self.delegate onCollectionItemSelected:selectedIndex selectedItem:nil collectionView:[self getCollectionView] shouldDismiss:YES];
    }
}

- (OASPaletteItemSolid *)addAndGetNewColorItem:(UIColor *)color
{
    OASPaletteItemSolid *newItem = [[OAGPXAppearanceCollection sharedInstance] addNewSelectedColor:color];
    if (!newItem)
        return nil;

    [self addAndSelectColor:[NSIndexPath indexPathForRow:0 inSection:0] newItem:newItem];
    return newItem;
}

- (void)changeColorItem:(OASPaletteItemSolid *)colorItem withColor:(UIColor *)color
{
    NSIndexPath *indexPath = [self indexForColorItem:colorItem];
    if (!indexPath || !color)
        return;

    OASPaletteItemSolid *newItem;
    if (_isOpenedFromAllColorsScreen && _hostColorHandler)
    {
        [_hostColorHandler changeColorItem:colorItem withColor:color];
        newItem = [[OASPaletteUtils shared] updateSolidColorOriginalItem:colorItem newColorInt:(int32_t)[color toARGBNumber]];
    }
    else if ([self.delegate respondsToSelector:@selector(changeColorItem:withColor:)])
    {
        [(id<ColorCollectionViewControllerDelegate>)self.delegate changeColorItem:colorItem withColor:color];
        newItem = [[OASPaletteUtils shared] updateSolidColorOriginalItem:colorItem newColorInt:(int32_t)[color toARGBNumber]];
    }
    else
    {
        newItem = [[OAGPXAppearanceCollection sharedInstance] changeColor:colorItem newColor:color];
    }
    if (!newItem)
        return;

    BOOL shouldNotifySelection = [indexPath isEqual:_selectedIndexPath] && _data[indexPath.section][indexPath.row].colorInt != newItem.colorInt;
    _data[indexPath.section][indexPath.row] = newItem;
    UICollectionView *collectionView = [self getCollectionView];
    if (collectionView)
        [collectionView reloadItemsAtIndexPaths:@[indexPath]];
    if (self.delegate && shouldNotifySelection)
        [self.delegate onCollectionItemSelected:indexPath selectedItem:newItem collectionView:collectionView shouldDismiss:NO];
}

- (OASPaletteItemSolid *)duplicateColorItem:(OASPaletteItemSolid *)colorItem
{
    NSIndexPath *indexPath = [self indexForColorItem:colorItem];
    if (!indexPath)
        return colorItem;

    if (_isOpenedFromAllColorsScreen && _hostColorHandler)
    {
        OASPaletteItemSolid *duplicatedColorItem = [_hostColorHandler duplicateColorItem:colorItem];
        if (!duplicatedColorItem || [duplicatedColorItem.id isEqualToString:colorItem.id])
            return colorItem;

        NSIndexPath *newIndexPath = [NSIndexPath indexPathForRow:indexPath.row + 1 inSection:indexPath.section];
        [self addColor:newIndexPath newItem:duplicatedColorItem];
        return duplicatedColorItem;
    }

    if ([self.delegate respondsToSelector:@selector(duplicateColorItem:)])
    {
        OASPaletteItemSolid *duplicatedColorItem = [(id<ColorCollectionViewControllerDelegate>)self.delegate duplicateColorItem:colorItem];
        if (!duplicatedColorItem || [duplicatedColorItem.id isEqualToString:colorItem.id])
            return colorItem;

        if (![self indexForColorItem:duplicatedColorItem])
            [self addColor:[NSIndexPath indexPathForRow:indexPath.row + 1 inSection:indexPath.section] newItem:duplicatedColorItem];

        return duplicatedColorItem;
    }

    OASPaletteItemSolid *duplicatedColorItem = [[OAGPXAppearanceCollection sharedInstance] duplicateColor:colorItem];
    if (!duplicatedColorItem)
        return colorItem;

    NSIndexPath *newIndexPath = [NSIndexPath indexPathForRow:indexPath.row + 1 inSection:indexPath.section];
    [self addColor:newIndexPath newItem:duplicatedColorItem];
    return duplicatedColorItem;
}

- (void)deleteColorItem:(OASPaletteItemSolid *)colorItem
{
    if (!_isOpenedFromAllColorsScreen && [self.delegate respondsToSelector:@selector(deleteColorItem:)])
    {
        [(id<ColorCollectionViewControllerDelegate>)self.delegate deleteColorItem:colorItem];
        return;
    }

    NSIndexPath *indexPath = [self indexForColorItem:colorItem];
    if (!indexPath)
        return;

    BOOL isSelectedColorDeleted = [[OAGPXAppearanceCollection sharedInstance] isSameColorItem:[self getSelectedItem] secondItem:colorItem];
    if (isSelectedColorDeleted)
        [self setSelectedIndexPath:nil];

    [self removeColor:indexPath];
    if (_isOpenedFromAllColorsScreen && _hostColorHandler)
    {
        [_hostColorHandler deleteColorItem:colorItem];
    }
    else if (_isOpenedFromAllColorsScreen && [self.delegate respondsToSelector:@selector(deleteColorItem:)])
    {
        [(id<ColorCollectionViewControllerDelegate>)self.delegate deleteColorItem:colorItem];
    }
    if (!_isOpenedFromAllColorsScreen)
        [[OAGPXAppearanceCollection sharedInstance] deleteColor:colorItem];
}

- (NSIndexPath *)indexForColorItem:(OASPaletteItemSolid *)colorItem
{
    for (NSInteger section = 0; section < _data.count; section++)
    {
        NSArray<OASPaletteItemSolid *> *items = _data[section];
        for (NSInteger row = 0; row < items.count; row++)
        {
            if ([items[row].id isEqualToString:colorItem.id])
                return [NSIndexPath indexPathForRow:row inSection:section];
        }
    }

    return nil;
}

#pragma mark - OAColorsCollectionCellDelegate

- (void)onContextMenuItemEdit:(NSIndexPath *)indexPath
{
    _editColorIndexPath = indexPath;
    UICollectionViewCell *editingCell = [[self getCollectionView] cellForItemAtIndexPath:indexPath];
    [self openColorPickerWithColor:_data[0][indexPath.row] sourceView:editingCell newColorAdding:NO];
}

- (void)duplicateItemFromContextMenu:(NSIndexPath *)indexPath
{
    [self duplicateColorItem:_data[0][indexPath.row]];
}

- (void)deleteItemFromContextMenu:(NSIndexPath *)indexPath
{
    [self deleteColorItem:_data[0][indexPath.row]];
}

@end
