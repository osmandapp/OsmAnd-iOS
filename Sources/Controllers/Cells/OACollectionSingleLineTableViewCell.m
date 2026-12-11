//
//  OACollectionSingleLineTableViewCell.m
//  OsmAnd Maps
//
//  Created by Skalii on 24.04.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

#import "OACollectionSingleLineTableViewCell.h"
#import "OASizes.h"
#import "UITableViewCell+getTableView.h"
#import "OsmAnd_Maps-Swift.h"

@interface OACollectionSingleLineTableViewCell () <UIGestureRecognizerDelegate>

@property (weak, nonatomic) IBOutlet UIStackView *contentOutsideStackViewVertical;
@property (weak, nonatomic) IBOutlet UIStackView *topMarginStackView;
@property (weak, nonatomic) IBOutlet UIStackView *bottomMarginStackView;
@property (weak, nonatomic) IBOutlet UIView *rightActionDividerView;

@property (strong, nonatomic) IBOutlet NSLayoutConstraint *collectionViewHeight;

@end

@implementation OACollectionSingleLineTableViewCell
{
    OABaseCollectionHandler *_collectionHandler;
    UITapGestureRecognizer *_tapRecognizer;
}

#pragma mark - Initialization

- (void)awakeFromNib
{
    [super awakeFromNib];

    self.collectionView.delegate = self;
    self.collectionView.dataSource = self;
    self.collectionView.contentInset = UIEdgeInsetsMake(0., kPaddingOnSideOfContent , 0., kPaddingOnSideOfContent);

    _tapRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onRightActionButtonPressed:)];
    [self addGestureRecognizer:_tapRecognizer];
    _tapRecognizer.delegate = self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];
    
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection])
        [self.collectionView reloadData];
}

- (OABaseCollectionHandler *)getCollectionHandler
{
    return _collectionHandler;
}

- (void)setCollectionHandler:(OABaseCollectionHandler *)collectionHandler
{
    _collectionHandler = collectionHandler;

    NSString *cellIdentifier = [_collectionHandler getCellIdentifier];
    if (cellIdentifier)
    {
        [self.collectionView registerNib:[UINib nibWithNibName:cellIdentifier bundle:nil]
              forCellWithReuseIdentifier:cellIdentifier];
    }

    [self.collectionView reloadData];
    UICollectionViewScrollDirection scrollDirection = [_collectionHandler getScrollDirection];
    BOOL isHorizontal = scrollDirection == UICollectionViewScrollDirectionHorizontal;
    
    dispatch_async(dispatch_get_main_queue(), ^{
        
        UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
        layout.scrollDirection = scrollDirection;
        CGSize itemSize = [_collectionHandler getItemSize];
        if (itemSize.width == 0) {
            layout.estimatedItemSize = CGSizeMake(50, itemSize.height);
            layout.itemSize = UICollectionViewFlowLayoutAutomaticSize;
        } else {
            layout.itemSize = itemSize;
        }
        CGFloat spacing = [_collectionHandler getSpacing];
        layout.minimumLineSpacing = spacing;
        layout.minimumInteritemSpacing = spacing;
        
        [self.collectionView setCollectionViewLayout:layout animated:!_disableAnimationsOnStart];

        NSIndexPath *selectedIndexPath = [_collectionHandler getSelectedIndexPath];
        if (selectedIndexPath
            && selectedIndexPath.row != NSNotFound
            && (_forceScrollOnStart || ![self.collectionView.indexPathsForVisibleItems containsObject:selectedIndexPath])
            && selectedIndexPath.section < [collectionHandler sectionsCount]
            && selectedIndexPath.row < [collectionHandler itemsCount:selectedIndexPath.section])
        {
            [self.collectionView scrollToItemAtIndexPath:selectedIndexPath
                                        atScrollPosition:isHorizontal
                ? UICollectionViewScrollPositionCenteredHorizontally
                : UICollectionViewScrollPositionCenteredVertically
                                                animated:!_disableAnimationsOnStart];
        }
    });
}

- (CGFloat)getLeftInsetToView:(UIView *)view
{
    CGRect viewFrame = [view convertRect:view.bounds toView:self];
    return [self isDirectionRTL] ? ([self getTableView].frame.size.width - (viewFrame.origin.x + viewFrame.size.width)) : viewFrame.origin.x;
}

#pragma mark - Base UI

- (void)rightActionButtonVisibility:(BOOL)show
{
    self.rightActionButton.hidden = !show;
    self.rightActionButtonRigthPaddingView.hidden = !show;

    if (show)
    {
        _tapRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onRightActionButtonPressed:)];
        [self addGestureRecognizer:_tapRecognizer];
        _tapRecognizer.delegate = self;
    }
    else if (_tapRecognizer)
    {
        [self removeGestureRecognizer:_tapRecognizer];
        _tapRecognizer = nil;
    }
}

- (void)rightActionDividerVisibility:(BOOL)show
{
    self.rightActionDividerView.hidden = !show;
    [self.collectionStackView setCustomSpacing:show ? 0. : UIStackViewSpacingUseDefault afterView:self.collectionView];
}

- (void)collectionStackViewVisibility:(BOOL)show
{
    self.collectionStackView.hidden = !show;
}

- (void)anchorContent:(EOATableViewCellContentStyle)style
{
    if (style == EOATableViewCellContentCenterStyle)
    {
        self.topMarginStackView.spacing = 16.;
        self.bottomMarginStackView.spacing = 16.;
    }
    else if (style == EOATableViewCellContentTopStyle)
    {
        self.topMarginStackView.spacing = 3.;
        self.bottomMarginStackView.spacing = 9.;
    }
}

- (void)configureTopOffset:(CGFloat)top
{
    self.topMarginStackView.spacing = top;
}

- (void)configureBottomOffset:(CGFloat)bottom
{
    self.bottomMarginStackView.spacing = bottom;
}

#pragma mark - Accessibility

- (BOOL)isAccessibilityElement
{
    return NO;
}

- (NSArray *)accessibilityElements
{
    NSMutableArray *elements = [NSMutableArray array];
    [self collectAccessibilityElementsFromView:self.contentView into:elements];
    return [elements copy];
}

- (void)collectAccessibilityElementsFromView:(UIView *)view into:(NSMutableArray *)elements
{
    for (UIView *subview in view.subviews)
    {
        if (subview.hidden || subview.accessibilityElementsHidden)
            continue;

        if (subview == self.collectionView || subview.isAccessibilityElement)
            [elements addObject:subview];
        else
            [self collectAccessibilityElementsFromView:subview into:elements];
    }
}

#pragma mark - UIView

- (CGSize)systemLayoutSizeFittingSize:(CGSize)targetSize
        withHorizontalFittingPriority:(UILayoutPriority)horizontalFittingPriority
              verticalFittingPriority:(UILayoutPriority)verticalFittingPriority
{
    self.contentView.frame = self.bounds;
    if (_useMultyLines || !_collectionHandler)
        [self.contentView layoutIfNeeded];

    self.collectionViewHeight.constant = [self calculateContentHeight];
    return [self.contentView systemLayoutSizeFittingSize:targetSize withHorizontalFittingPriority:horizontalFittingPriority verticalFittingPriority:verticalFittingPriority];
}

- (CGFloat) calculateContentHeight
{
    CGFloat height = self.collectionView.contentSize.height;
    if (_collectionHandler)
    {
        CGFloat spacing = [_collectionHandler getSpacing];
        CGSize itemSize = [_collectionHandler getItemSize];
        height = itemSize.height;
        
        if (_useMultyLines)
        {
            CGFloat width = self.collectionView.frame.size.width - self.collectionView.contentInset.left - self.collectionView.contentInset.right;
            int rowsPerLine = width / (itemSize.width + spacing);
            int rowsCount = ceil((double)[_collectionHandler itemsCount:0] / (double)rowsPerLine);
            if (rowsCount > 1)
                height = rowsCount * (height + spacing) - spacing;
        }
    }
    return height;
}

- (BOOL) needUpdateHeight
{
    return [self calculateContentHeight] != self.collectionViewHeight.constant;
}

- (CGSize) collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout*)collectionViewLayout sizeForItemAtIndexPath:(NSIndexPath *)indexPath
{
    return [_collectionHandler calculateItemSizeForIndexPath:indexPath];
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)collectionView
    contextMenuConfigurationForItemAtIndexPath:(NSIndexPath *)indexPath
                                         point:(CGPoint)point
{
    if (_collectionHandler)
    {
        UIMenu *contextMenu = [_collectionHandler getMenuForItem:indexPath collectionView:collectionView];
        if (contextMenu)
        {
            return [UIContextMenuConfiguration configurationWithIdentifier:indexPath previewProvider:nil actionProvider:^UIMenu * _Nullable(NSArray<UIMenuElement *> * _Nonnull suggestedActions) {
                return contextMenu;
            }];
        }
    }
    return nil;
}

- (UITargetedPreview *)collectionView:(UICollectionView *)collectionView previewForHighlightingContextMenuWithConfiguration:(UIContextMenuConfiguration *)configuration
{
    return [self targetedPreviewSnapshotForContextMenuConfiguration:configuration collectionView:collectionView];
}

- (UITargetedPreview *)collectionView:(UICollectionView *)collectionView previewForDismissingContextMenuWithConfiguration:(UIContextMenuConfiguration *)configuration
{
    return [self targetedPreviewSnapshotForContextMenuConfiguration:configuration collectionView:collectionView];
}

- (UITargetedPreview *)targetedPreviewSnapshotForContextMenuConfiguration:(UIContextMenuConfiguration *)configuration collectionView:(UICollectionView *)collectionView
{
    NSIndexPath *indexPath = (NSIndexPath *)configuration.identifier;
    if (![indexPath isKindOfClass:NSIndexPath.class])
        return nil;
    
    UICollectionViewCell *cell = [collectionView cellForItemAtIndexPath:indexPath];
    if (!cell)
        return nil;
    
    UIView *snapshot = [cell snapshotViewAfterScreenUpdates:NO];
    if (!snapshot)
        return nil;
    
    snapshot.frame = cell.bounds;
    UIPreviewParameters *parameters = [[UIPreviewParameters alloc] init];
    parameters.backgroundColor = UIColor.clearColor;
    UIPreviewTarget *target = [[UIPreviewTarget alloc] initWithContainer:collectionView center:cell.center];
    return [[UITargetedPreview alloc] initWithView:snapshot parameters:parameters target:target];
}

#pragma mark - UICollectionViewDataSource

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section
{
    return _collectionHandler ? [_collectionHandler itemsCount:section] : 0;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath
{
    if (!_collectionHandler)
        return nil;

    [_collectionHandler setCollectionView:collectionView];
    return [_collectionHandler getCollectionViewCell:indexPath];
}

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView
{
    return _collectionHandler ? [_collectionHandler sectionsCount] : 0;
}

#pragma mark - UICollectionViewDelegate

- (void)collectionView:(UICollectionView *)collectionView willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)indexPath
{
    id<OACollectionCellDelegate> delegate = _collectionHandler.delegate;
    if ([delegate respondsToSelector:@selector(collectionView:willDisplayCell:forItemAtIndexPath:)])
        [delegate collectionView:collectionView willDisplayCell:cell forItemAtIndexPath:indexPath];
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath
{
    if (_collectionHandler)
        [_collectionHandler onItemSelected:indexPath collectionView:collectionView];
}

#pragma mark - Selectors

- (void)onRightActionButtonPressed:(UIGestureRecognizer *)recognizer
{
    if (self.delegate && recognizer.state == UIGestureRecognizerStateEnded)
        [self.delegate onRightActionButtonPressed:self.rightActionButton.tag];
}

#pragma mark - UIGestureRecognizerDelegate

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer
{
    if (self.rightActionButton.hidden || !self.rightActionButton.enabled)
        return NO;

    CGFloat leftInset = [self getLeftInsetToView:self.rightActionButton];
    CGFloat pressedXLocation = [gestureRecognizer locationInView:self].x;
    if ([self isDirectionRTL])
        return [self getTableView].frame.size.width - pressedXLocation >= (leftInset - self.collectionStackView.spacing);
    else
        return pressedXLocation >= (leftInset - self.collectionStackView.spacing);
}

@end
