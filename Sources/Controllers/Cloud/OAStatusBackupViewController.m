//
//  OACloudRecentChangesViewController.m
//  OsmAnd Maps
//
//  Created by Skalii on 16.09.2022.
//  Copyright © 2022 OsmAnd. All rights reserved.
//

#import "OAStatusBackupViewController.h"
#import "OAStatusBackupTableViewController.h"
#import "OABaseBackupTypesViewController.h"
#import "OAPrepareBackupResult.h"
#import "OABackupStatus.h"
#import "OABackupInfo.h"
#import "OASyncBackupTask.h"
#import "OANetworkSettingsHelper.h"
#import "OAProfileSettingsItem.h"
#import "OAExportSettingsType.h"
#import "OAApplicationMode.h"
#import "OABackupDbHelper.h"
#import "OATableRowData.h"
#import "OAOsmAndFormatter.h"
#import "OAColors.h"
#import "OABackupHelper.h"
#import "OABackupError.h"
#import "Localization.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"

@interface OAStatusBackupViewController () <UIPageViewControllerDataSource, UIPageViewControllerDelegate, OAOnPrepareBackupListener>

@property (weak, nonatomic) IBOutlet UISegmentedControl *segmentControl;
@property (weak, nonatomic) IBOutlet UIView *contentView;
@property (weak, nonatomic) IBOutlet UIView *bottomButtonsContainerView;
@property (weak, nonatomic) IBOutlet UIView *segmentContainerView;
@property (weak, nonatomic) IBOutlet UIButton *leftBottomButton;
@property (weak, nonatomic) IBOutlet UIButton *rightBottomButton;

@end

@implementation OAStatusBackupViewController
{
    UIPageViewController *_pageController;
    NSMutableArray<OAStatusBackupTableViewController *> *_controllers;
    
    OABackupHelper *_backupHelper;
    OANetworkSettingsHelper *_settingsHelper;
    float _syncProgress;

    EOARecentChangesType _startType;
    NSInteger _prevTab;
}

- (instancetype) initWithType:(EOARecentChangesType)type syncProgress:(float)syncProgress
{
    self = [super init];
    if (self)
    {
        _startType = type;
        _syncProgress = syncProgress;
        _settingsHelper = [OANetworkSettingsHelper sharedInstance];
        _backupHelper = OABackupHelper.sharedInstance;
        [self setupNotificationListeners];
        [_backupHelper addPrepareBackupListener:self];
    }
    return self;
}

- (void)applyLocalization
{
    [self.segmentControl setTitle:OALocalizedString(@"download_tab_local") forSegmentAtIndex:EOARecentChangesLocal];
    [self.segmentControl setTitle:OALocalizedString(@"shared_string_cloud") forSegmentAtIndex:EOARecentChangesRemote];
    [self.segmentControl setTitle:OALocalizedString(@"cloud_conflicts") forSegmentAtIndex:EOARecentChangesConflicts];
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    
    self.navigationItem.title = OALocalizedString(@"cloud_recent_changes");
    
    self.segmentContainerView.backgroundColor = [self.navigationController.navigationBar.scrollEdgeAppearance.backgroundColor colorWithAlphaComponent:1.];
    [_segmentControl setTitleTextAttributes:@{ NSForegroundColorAttributeName : UIColor.whiteColor,
                                               NSFontAttributeName : [UIFont scaledSystemFontOfSize:14.] } forState:UIControlStateNormal];
    [_segmentControl setTitleTextAttributes:@{ NSForegroundColorAttributeName : UIColor.blackColor,
                                               NSFontAttributeName : [UIFont scaledSystemFontOfSize:14.] } forState:UIControlStateSelected];
}

- (void)setupNotificationListeners
{
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onBackupFinished:) name:kBackupSyncFinishedNotification object:nil];
}

- (void)dealloc
{
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_backupHelper removePrepareBackupListener:self];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    _controllers = [NSMutableArray array];
    for (EOARecentChangesType i = 0; i <= EOARecentChangesConflicts; i++)
    {
        [_controllers addObject:[[OAStatusBackupTableViewController alloc] initWithTableType:i syncProgress:_syncProgress]];
    }
    [self setupPageController];
    _segmentControl.selectedSegmentIndex = _startType;
    [self setupBottomButtons];
    _prevTab = _segmentControl.selectedSegmentIndex;
    [_pageController setViewControllers:@[_controllers[_startType]]
                              direction:_startType == EOARecentChangesConflicts ? UIPageViewControllerNavigationDirectionReverse : UIPageViewControllerNavigationDirectionForward
                               animated:NO
                             completion:nil];
    
    self.segmentContainerView.backgroundColor = [self.navigationController.navigationBar.scrollEdgeAppearance.backgroundColor colorWithAlphaComponent:1.];
}

- (void)setupPageController
{
    _pageController = [[UIPageViewController alloc] initWithTransitionStyle:UIPageViewControllerTransitionStyleScroll
                                                      navigationOrientation:UIPageViewControllerNavigationOrientationHorizontal
                                                                    options:nil];
    _pageController.dataSource = self;
    _pageController.delegate = self;

    [self addChildViewController:_pageController];
    _pageController.view.frame = self.contentView.bounds;
    _pageController.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.contentView addSubview:_pageController.view];
    [_pageController didMoveToParentViewController:self];
}

- (IBAction)segmentChanged:(UISegmentedControl *)sender
{
    [self.view endEditing:YES];
    NSInteger currTab = self.segmentControl.selectedSegmentIndex;
    [_pageController setViewControllers:@[_controllers[currTab]]
                              direction:_prevTab > currTab ? UIPageViewControllerNavigationDirectionReverse : UIPageViewControllerNavigationDirectionForward
                               animated:YES
                             completion:nil];
    _prevTab = currTab;
    [self setupBottomButtons];
}

- (void)setupBottomButtons
{
    BOOL isSyncing = [_settingsHelper isBackupSyncing];
    BOOL isPreparing = [_backupHelper isBackupPreparing];
    
    self.leftBottomButton.userInteractionEnabled = isSyncing && !isPreparing;
    self.leftBottomButton.hidden = !isSyncing;
    [self.leftBottomButton setTitle:OALocalizedString(@"shared_string_cancel") forState:UIControlStateNormal];
    [self.leftBottomButton setTintColor:isSyncing && !isPreparing ? [UIColor colorNamed:ACColorNameIconColorActive] : [UIColor colorNamed:ACColorNameTextColorSecondary]];
    [self.leftBottomButton setTitleColor:isSyncing && !isPreparing ? [UIColor colorNamed:ACColorNameIconColorActive] : [UIColor colorNamed:ACColorNameTextColorSecondary]
                              forState:UIControlStateNormal];

    BOOL isEnabled = !isSyncing && !isPreparing && self.rightButtonEnabled;
    self.rightBottomButton.userInteractionEnabled = isEnabled;
    [self.rightBottomButton setTitle:self.rightButtonTitle forState:UIControlStateNormal];
    [self.rightBottomButton setTintColor:isEnabled ? [UIColor colorNamed:ACColorNameIconColorActive] : [UIColor colorNamed:ACColorNameTextColorSecondary]];
    [self.rightBottomButton setTitleColor:isEnabled ? [UIColor colorNamed:ACColorNameIconColorActive] : [UIColor colorNamed:ACColorNameTextColorSecondary]
                               forState:UIControlStateNormal];
}

- (BOOL) rightButtonEnabled
{
    return [_controllers[_segmentControl.selectedSegmentIndex] hasItems];
}

- (NSString *) rightButtonTitle
{
    switch (_segmentControl.selectedSegmentIndex)
    {
        case EOARecentChangesLocal:
            return OALocalizedString(@"upload_all");
        case EOARecentChangesRemote:
            return OALocalizedString(@"download_all");
        case EOARecentChangesConflicts:
            return OALocalizedString(@"resolve_all");
        default:
            return @"";
    }
}

- (IBAction)leftButtonPressed:(UIButton *)sender
{
    [_settingsHelper cancelSync];
    [self setupBottomButtons];
}

- (IBAction)rightButtonPressed:(UIButton *)sender
{
    switch (_segmentControl.selectedSegmentIndex)
    {
        case EOARecentChangesRemote:
        {
            [_settingsHelper syncSettingsItems:kSyncItemsKey operation:EOABackupSyncOperationDownload];
            break;
        }
        case EOARecentChangesLocal:
        {
            [_settingsHelper syncSettingsItems:kSyncItemsKey operation:EOABackupSyncOperationUpload];
            break;
        }
        case EOARecentChangesConflicts:
        {
            [self showResolveAllActionSheet:sender];
            break;
        }
        default:
            break;
    }
    [self setupBottomButtons];
}

- (void)showResolveAllActionSheet:(UIButton *)sender
{
    if (_settingsHelper.isBackupSyncing || _backupHelper.isBackupPreparing)
        return;

    int count = (int) _backupHelper.backup.backupInfo.filteredFilesToMerge.count;
    int downloadCount = (int) [self conflictItems:EOABackupSyncOperationDownload].count;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString localizedStringWithFormat:NSLocalizedString(@"resolve_conflicts_count", nil), (long)count, [NSNumberFormatter localizedCount:@(count)]] message:OALocalizedString(@"resolve_conflicts_descr") preferredStyle:UIAlertControllerStyleActionSheet];
    alert.popoverPresentationController.sourceView = sender.titleLabel ?: sender;
    
    UIAlertAction *uploadAction = [UIAlertAction actionWithTitle:OALocalizedString(@"upload_local_versions") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self showResolveAllConfirmation:EOABackupSyncOperationUpload];
    }];
    UIAlertAction *downloadAction = [UIAlertAction actionWithTitle:OALocalizedString(@"download_cloud_versions") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self showResolveAllConfirmation:EOABackupSyncOperationDownload];
    }];
    downloadAction.enabled = downloadCount > 0;
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_cancel") style:UIAlertActionStyleCancel handler:nil];
    
    [alert addAction:uploadAction];
    [alert addAction:downloadAction];
    [alert addAction:cancelAction];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showResolveAllConfirmation:(EOABackupSyncOperationType)operation
{
    if (_settingsHelper.isBackupSyncing || _backupHelper.isBackupPreparing)
        return;

    NSArray<NSArray *> *conflicts = _backupHelper.backup.backupInfo.filteredFilesToMerge;
    NSArray<OASettingsItem *> *items = [self conflictItems:operation];
    int count = (int) items.count;
    if (count == 0)
        return;

    BOOL isUpload = operation == EOABackupSyncOperationUpload;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"%@?", OALocalizedString(isUpload ? @"upload_local_versions" : @"download_cloud_versions")] message:[NSString localizedStringWithFormat:NSLocalizedString(isUpload ? @"upload_local_versions_descr" : @"download_cloud_versions_descr", nil), (long)count, [NSNumberFormatter localizedCount:@(count)]] preferredStyle:UIAlertControllerStyleAlert];
    
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_cancel") style:UIAlertActionStyleCancel handler:nil];
    UIAlertAction *resolveAction = [UIAlertAction actionWithTitle:OALocalizedString(isUpload ? @"shared_string_upload" : @"shared_string_download") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        if (conflicts != _backupHelper.backup.backupInfo.filteredFilesToMerge)
            [self showResolveAllConfirmation:operation];
        else
            [self resolveAllConflicts:operation items:items];
    }];
    
    [alert addAction:cancelAction];
    [alert addAction:resolveAction];
    alert.preferredAction = resolveAction;
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)resolveAllConflicts:(EOABackupSyncOperationType)operation items:(NSArray<OASettingsItem *> *)items
{
    if (items.count > 0 && !_settingsHelper.isBackupSyncing && !_backupHelper.isBackupPreparing)
        [_settingsHelper syncSettingsItems:kSyncItemsKey items:items operation:operation];
    
    [self setupBottomButtons];
}

- (NSArray<OASettingsItem *> *)conflictItems:(EOABackupSyncOperationType)operation
{
    NSMutableArray<OASettingsItem *> *items = [NSMutableArray array];
    for (NSArray *pair in _backupHelper.backup.backupInfo.filteredFilesToMerge)
    {
        if (operation == EOABackupSyncOperationUpload)
        {
            OALocalFile *localFile = pair.firstObject;
            if (localFile.item)
                [items addObject:localFile.item];
        }
        else
        {
            OARemoteFile *remoteFile = pair.lastObject;
            if (remoteFile.item && !remoteFile.isDeleted)
                [items addObject:remoteFile.item];
        }
    }
    
    return items;
}

- (void)setRowIcon:(OATableRowData *)rowData item:(OASettingsItem *)item
{
    if ([item isKindOfClass:OAProfileSettingsItem.class])
    {
        OAProfileSettingsItem *profileItem = (OAProfileSettingsItem *) item;
        OAApplicationMode *mode = profileItem.appMode;
        [rowData setObj:[[mode getIcon] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forKey:@"icon"];
    }
    else
    {
        OAExportSettingsType *type = [OAExportSettingsType findBySettingsItem:item];
        if (type != nil)
            [rowData setObj:type.icon forKey:@"icon"];
    }
}

- (NSString *)generateTimeString:(long)timeMs summary:(NSString *)summary
{
    if (timeMs != -1)
        return [OABackupUiUtils generateTimeStringWithSummary:summary time:timeMs / 1000];
    else
        return [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_colon"), summary, OALocalizedString(@"shared_string_never")];
}

- (NSString *)getDescriptionForItemType:(EOASettingsItemType)type fileName:(NSString *)fileName summary:(NSString *)summary
{
    OAUploadedFileInfo *info = [[OABackupDbHelper sharedDatabase] getUploadedFileInfo:[OASettingsItemType typeName:type] name:fileName];
    return [self generateTimeString:info.uploadTime summary:summary];
}

#pragma mark - UIPageViewControllerDataSource

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController
      viewControllerBeforeViewController:(UIViewController *)viewController
{
    NSInteger idx = [_controllers indexOfObject:(OAStatusBackupTableViewController *)viewController];
    if (idx < 1)
        return nil;
    else
        return _controllers[idx - 1];
}

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController
       viewControllerAfterViewController:(UIViewController *)viewController
{
    NSInteger idx = [_controllers indexOfObject:(OAStatusBackupTableViewController *)viewController];
    if (idx == _controllers.count - 1)
        return nil;
    else
        return _controllers[idx + 1];
}

#pragma mark - UIPageViewControllerDelegate

-(void)pageViewController:(UIPageViewController *)pageViewController
       didFinishAnimating:(BOOL)finished
  previousViewControllers:(NSArray<UIViewController *> *)previousViewControllers
      transitionCompleted:(BOOL)completed
{
    NSInteger idx = [_controllers indexOfObject:(OAStatusBackupTableViewController *)pageViewController.viewControllers[0]];
    _segmentControl.selectedSegmentIndex = idx;
    [self setupBottomButtons];
}

// MARK: Sync callbacks

- (void)onBackupFinished:(NSNotification *)notification
{
    NSString *error = notification.userInfo[@"error"];
    if (error != nil)
    {
        [OAUtilities showToast:nil details:[[OABackupError alloc] initWithError:error].getLocalizedError duration:.4 inView:self.view];
    }
    else if (!_settingsHelper.isBackupSyncing && !_backupHelper.isBackupPreparing)
    {
        [_backupHelper prepareBackup];
    }
}

// MARK: OAOnPrepareBackupListener

- (void)onBackupPreparing
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self setupBottomButtons];
    });
}

- (void)onBackupPrepared:(OAPrepareBackupResult *)backupResult
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self setupBottomButtons];
    });
}

@end
