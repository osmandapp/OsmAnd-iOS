//
//  OATargetMultiView.m
//  OsmAnd
//
//  Created by Alexey Kulish on 12/12/2016.
//  Copyright © 2016 OsmAnd. All rights reserved.
//

#import "OATargetMultiView.h"
#import "OATargetPoint.h"
#import "OATargetPointViewCell.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAContextMenuLayer.h"
#import "OAMapLayers.h"
#import "OAUtilities.h"
#import "Localization.h"
#import "GeneratedAssetSymbols.h"

#define kMaxRowCount 4

static const CGFloat kDefaultIconWidth = 25.0;
static const CGFloat kSheetLandscapeWidth = 390.0;
static const CGFloat kCompactDetentMaxScreenFraction = 0.6;
static NSString * const kWhatsHereDetentIdentifier = @"whatsHereFit";

#pragma mark - Sheet content

@interface OAWhatsHereSheetViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic) NSArray<OATargetPoint *> *targetPoints;
@property (nonatomic, readonly) UITableView *tableView;
@property (nonatomic, copy) void (^onSelect)(NSInteger index);
@property (nonatomic, copy) void (^onClose)(void);

// Height of the navigation bar plus the first kMaxRowCount rows (with a peek of the next one).
- (CGFloat)fittingHeight;

@end

@implementation OAWhatsHereSheetViewController
{
    CGFloat _iconColumnWidth;
    CGFloat _lastContentHeight;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = OALocalizedString(@"whats_here");
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(onCloseButtonPressed)];

    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = [UIColor colorNamed:ACColorNameViewBg];
    appearance.shadowColor = UIColor.clearColor;
    self.navigationItem.standardAppearance = appearance;
    self.navigationItem.scrollEdgeAppearance = appearance;

    _tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.backgroundColor = [UIColor colorNamed:ACColorNameViewBg];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.estimatedRowHeight = 60.0;
    _tableView.sectionHeaderTopPadding = 0.0;
    // Grouped tables add ~35 pt above the first section without a header view.
    _tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 0.0, CGFLOAT_MIN)];
    [_tableView registerNib:[UINib nibWithNibName:[OATargetPointViewCell getCellIdentifier] bundle:nil] forCellReuseIdentifier:[OATargetPointViewCell getCellIdentifier]];
    self.view.backgroundColor = [UIColor colorNamed:ACColorNameViewBg];
    [self.view addSubview:_tableView];
}

- (void)setTargetPoints:(NSArray<OATargetPoint *> *)targetPoints
{
    _targetPoints = targetPoints;
    // Keep titles aligned using the widest icon in the list.
    _iconColumnWidth = kDefaultIconWidth;
    for (OATargetPoint *targetPoint in targetPoints)
        _iconColumnWidth = MAX(_iconColumnWidth, targetPoint.icon.size.width);
    [_tableView reloadData];
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    // Rows size to their content, so the sheet follows the real content height.
    CGFloat contentHeight = _tableView.contentSize.height;
    if (fabs(contentHeight - _lastContentHeight) > 0.5)
    {
        _lastContentHeight = contentHeight;
        UISheetPresentationController *sheet = self.navigationController.sheetPresentationController;
        [sheet animateChanges:^{
            [sheet invalidateDetents];
        }];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];
    if (previousTraitCollection.preferredContentSizeCategory != self.traitCollection.preferredContentSizeCategory)
        [_tableView reloadData];
}

- (CGFloat)fittingHeight
{
    [_tableView layoutIfNeeded];
    CGFloat navBarHeight = self.navigationController.navigationBar.frame.size.height;
    CGFloat contentHeight = _tableView.contentSize.height;
    NSInteger count = _targetPoints.count;
    if (count > kMaxRowCount)
    {
        CGRect nextRow = [_tableView rectForRowAtIndexPath:[NSIndexPath indexPathForRow:kMaxRowCount inSection:0]];
        contentHeight = CGRectGetMinY(nextRow) + nextRow.size.height * 0.5;
    }
    return navBarHeight + contentHeight;
}

- (void)onCloseButtonPressed
{
    if (self.onClose)
        self.onClose();
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return _targetPoints.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    OATargetPointViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OATargetPointViewCell getCellIdentifier] forIndexPath:indexPath];
    cell.iconWidthConstraint.constant = _iconColumnWidth;
    cell.targetPoint = _targetPoints[indexPath.row];
    cell.separatorInset = UIEdgeInsetsMake(0., 16. + _iconColumnWidth + 16., 0., 0.);
    return cell;
}

#pragma mark - UITableViewDelegate

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
    return 8.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    return 16.0;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.onSelect)
        self.onSelect(indexPath.row);
}

@end

#pragma mark - Presenter

@interface OATargetMultiView () <UISheetPresentationControllerDelegate>
@end

@implementation OATargetMultiView
{
    UINavigationController *_sheetNavigationController;
    OAWhatsHereSheetViewController *_sheetViewController;
    NSInteger _generation;
}

- (void)setTargetPoints:(NSArray<OATargetPoint *> *)targetPoints
{
    _targetPoints = targetPoints;
    _sheetViewController.targetPoints = targetPoints;
}

- (CGFloat)visibleHeight
{
    if (!_isVisible || !_sheetNavigationController)
        return 0.0;
    UIView *sheetView = _sheetNavigationController.view;
    if (!sheetView.window)
        return [_sheetViewController fittingHeight] + [OAUtilities getBottomMargin];
    CGRect frame = [sheetView convertRect:sheetView.bounds toView:nil];
    return MAX(0.0, DeviceScreenHeight - CGRectGetMinY(frame));
}

- (OAWhatsHereSheetViewController *)createSheetViewController
{
    OAWhatsHereSheetViewController *viewController = [[OAWhatsHereSheetViewController alloc] init];
    viewController.targetPoints = _targetPoints;
    __weak __typeof(self) weakSelf = self;
    viewController.onSelect = ^(NSInteger index) {
        [weakSelf onRowSelected:index];
    };
    viewController.onClose = ^{
        [[OARootViewController instance].mapPanel hideTargetPointMenu];
    };
    return viewController;
}

- (void)configureSheet:(UISheetPresentationController *)sheet
{
    __weak OAWhatsHereSheetViewController *weakViewController = _sheetViewController;
    UISheetPresentationControllerDetent *fitDetent = [UISheetPresentationControllerDetent customDetentWithIdentifier:kWhatsHereDetentIdentifier resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
        CGFloat height = [weakViewController fittingHeight];
        return MIN(height, context.maximumDetentValue * kCompactDetentMaxScreenFraction);
    }];
    sheet.detents = @[fitDetent, UISheetPresentationControllerDetent.largeDetent];
    sheet.selectedDetentIdentifier = kWhatsHereDetentIdentifier;
    // The map stays interactive above the compact sheet, as with the old panel.
    sheet.largestUndimmedDetentIdentifier = kWhatsHereDetentIdentifier;
    sheet.prefersGrabberVisible = YES;
    sheet.prefersScrollingExpandsWhenScrolledToEdge = NO;
    sheet.prefersEdgeAttachedInCompactHeight = YES;
    sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = YES;
    sheet.delegate = self;
}

- (void)show:(BOOL)animated onComplete:(void (^)(void))onComplete
{
    _isVisible = YES;
    NSInteger generation = ++_generation;

    if (_sheetNavigationController && _sheetNavigationController.presentingViewController && !_sheetNavigationController.isBeingDismissed)
    {
        // Already on screen: refresh the list in place.
        _sheetViewController.targetPoints = _targetPoints;
        UISheetPresentationController *sheet = _sheetNavigationController.sheetPresentationController;
        [sheet animateChanges:^{
            sheet.selectedDetentIdentifier = kWhatsHereDetentIdentifier;
            [sheet invalidateDetents];
        }];
        if (onComplete)
            onComplete();
        return;
    }

    UIViewController *presenter = [OARootViewController instance].mapPanel;
    if (presenter.presentedViewController)
    {
        // A previous sheet is still being dismissed: present right after it.
        __weak __typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            __strong __typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf && strongSelf->_generation == generation && strongSelf->_isVisible)
                [strongSelf show:animated onComplete:onComplete];
        });
        return;
    }

    _sheetViewController = [self createSheetViewController];
    _sheetNavigationController = [[UINavigationController alloc] initWithRootViewController:_sheetViewController];
    _sheetNavigationController.modalPresentationStyle = UIModalPresentationPageSheet;
    // Landscape (edge-attached) sheet width; the navigation controller takes it from its root.
    _sheetViewController.preferredContentSize = CGSizeMake(kSheetLandscapeWidth, DeviceScreenHeight);
    _sheetNavigationController.preferredContentSize = CGSizeMake(kSheetLandscapeWidth, DeviceScreenHeight);
    _sheetNavigationController.view.accessibilityIdentifier = self.accessibilityIdentifier;
    _sheetNavigationController.view.isAccessibilityElement = self.isAccessibilityElement;
    // Lay the rows out once so the first detent already has the real height.
    _sheetNavigationController.view.frame = CGRectMake(0.0, 0.0, DeviceScreenWidth, DeviceScreenHeight);
    [_sheetNavigationController.view layoutIfNeeded];
    [self configureSheet:_sheetNavigationController.sheetPresentationController];

    [presenter presentViewController:_sheetNavigationController animated:animated completion:onComplete];
}

- (void)hide:(BOOL)animated duration:(NSTimeInterval)duration onComplete:(void (^)(void))onComplete
{
    [self hide:animated duration:duration completion:^(BOOL hidden) {
        if (hidden && onComplete)
            onComplete();
    }];
}

- (void)hide:(BOOL)animated duration:(NSTimeInterval)duration completion:(void (^)(BOOL hidden))completion
{
    if (!_isVisible)
        return;

    _isVisible = NO;
    NSInteger generation = ++_generation;
    UINavigationController *navigationController = _sheetNavigationController;
    _sheetNavigationController = nil;
    _sheetViewController = nil;

    if (navigationController.presentingViewController && !navigationController.isBeingDismissed)
    {
        __weak __typeof(self) weakSelf = self;
        [navigationController dismissViewControllerAnimated:animated && duration > 0.0 completion:^{
            __strong __typeof(weakSelf) strongSelf = weakSelf;
            // A newer show or hide supersedes this request.
            if (completion)
                completion(strongSelf && strongSelf->_generation == generation);
        }];
    }
    else if (completion)
    {
        completion(YES);
    }
}

- (void)transitionToSize
{
    UISheetPresentationController *sheet = _sheetNavigationController.sheetPresentationController;
    [sheet animateChanges:^{
        [sheet invalidateDetents];
    }];
}

- (void)onRowSelected:(NSInteger)index
{
    if (index >= self.targetPoints.count)
        return;

    OATargetPoint *targetPoint = self.targetPoints[index];
    OAMapPanelViewController *mapPanel = OARootViewController.instance.mapPanel;

    if (![mapPanel processNavigationPointSelection:@[targetPoint]])
    {
        if (_selectedMapObjects && _selectedMapObjects.count > index)
        {
            SelectedMapObject *selectedObject = _selectedMapObjects[index];
            OAContextMenuLayer *contextLayer = mapPanel.mapViewController.mapLayers.contextMenuLayer;
            [contextLayer showContextMenu:selectedObject touchPointLatLon:_touchPoint];
        }
        else
        {
            [mapPanel showContextMenu:targetPoint];
        }
    }
}

#pragma mark - UISheetPresentationControllerDelegate

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController
{
    // Swiped down or tapped the dimmed map: run the usual hide path of the map panel.
    if (_isVisible && presentationController.presentedViewController == _sheetNavigationController)
    {
        _sheetNavigationController = nil;
        _sheetViewController = nil;
        [[OARootViewController instance].mapPanel hideTargetPointMenu];
    }
}

@end
