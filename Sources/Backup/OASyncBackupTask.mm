//
//  OASyncBackupTask.m
//  OsmAnd Maps
//
//  Created by Paul on 07.11.2022.
//  Copyright © 2022 OsmAnd. All rights reserved.
//

#import "OASyncBackupTask.h"
#import "OANetworkSettingsHelper.h"
#import "OAObservable.h"
#import "OAPrepareBackupResult.h"
#import "OAPrepareBackupTask.h"
#import "OAExportBackupTask.h"
#import "OAImportBackupTask.h"
#import "OAExportSettingsType.h"
#import "OABackupHelper.h"
#import "OASettingsItem.h"
#import "OABackupInfo.h"
#import "OARemoteFile.h"
#import "OsmAndApp.h"
#import "OAAppSettings.h"
#import "OsmAnd_Maps-Swift.h"

#include <OsmAndCore/ResourcesManager.h>

@interface OASyncBackupTask () <OAOnPrepareBackupListener, OAImportListener, OABackupExportListener>

@end

@implementation OASyncBackupTask
{
    NSString *_key;
    OABackupHelper *_backupHelper;
    NSInteger _maxProgress;
    NSInteger _importProgress;
    NSInteger _exportProgress;
    NSInteger _lastProgress;
    
    EOABackupSyncOperationType _operation;
    BOOL _cancelled;
    BOOL _syncOperation;
    BOOL _startSyncPending;
}

- (instancetype)initWithKey:(NSString *)key operation:(EOABackupSyncOperationType)operation
{
    self = [super init];
    if (self)
    {
        _key = key;
        _operation = operation;
        _syncOperation = operation == EOABackupSyncOperationSync;
        _startSyncPending = YES;
        _importProgress = 0;
        _exportProgress = 0;
        _maxProgress = 0;
        _cancelled = NO;
        _backupHelper = OABackupHelper.sharedInstance;
        [_backupHelper addPrepareBackupListener:self];
    }
    return self;
}

- (void)dealloc
{
    [_backupHelper removePrepareBackupListener:self];
}

- (NSInteger) getGeneralProgress
{
    return _importProgress + _exportProgress;
}

- (void)startSync
{
    @synchronized (self) {
        if (!_startSyncPending)
            return;

        _startSyncPending = NO;
    }

    OAPrepareBackupResult *backup = _backupHelper.backup;
    OABackupInfo *info = backup.backupInfo;
    
    NSArray<OASettingsItem *> *settingsItems = [BackupUtils getItemsForRestore:info settingsItems:backup.settingsItems];

    if (_operation != EOABackupSyncOperationDownload)
        _maxProgress += ([self calculateExportMaxProgress] / 1024);
    if (_operation != EOABackupSyncOperationUpload)
        _maxProgress += [OAImportBackupTask calculateMaxProgress];
    
    executeOnMainThread(^{
        [self startTransferWithItems:settingsItems];
    });
}

- (void)startTransferWithItems:(NSArray<OASettingsItem *> *)settingsItems
{
    if (_cancelled)
        return;

    [NSNotificationCenter.defaultCenter postNotificationName:kBackupSyncStartedNotification object:nil];
    if (settingsItems.count > 0 && _operation != EOABackupSyncOperationUpload)
    {
        [OANetworkSettingsHelper.sharedInstance importSettings:kRestoreItemsKey
                                                         items:settingsItems
                                                     filesType:EOARemoteFilesTypeUnique
                                                 forceReadData:YES
                                                      listener:self];
    }
    else if (_operation != EOABackupSyncOperationDownload)
    {
        [self uploadNewItems];
    }
    else
    {
        [self onSyncFinished:nil];
    }
}

- (void)execute
{
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (![_backupHelper isBackupPreparing])
            [self startSync];
    });
}

- (void)uploadLocalItem:(OASettingsItem *)item
{
    [OANetworkSettingsHelper.sharedInstance exportSettings:[BackupUtils getItemFileName:item] items:@[item] itemsToDelete:@[] localItemsToDelete:@[] listener:self];
}

- (void)uploadLocalItems:(NSArray<OASettingsItem *> *)items
{
    [NSNotificationCenter.defaultCenter postNotificationName:kBackupSyncStartedNotification object:nil];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<OASettingsItem *> *oldItemsToDelete = [NSMutableArray array];
        for (OASettingsItem *item in items)
        {
            OAExportSettingsType *exportType = [OAExportSettingsType findBySettingsItem:item];
            if (exportType && ![[BackupUtils getVersionHistoryTypePref:exportType] get])
                [oldItemsToDelete addObject:item];
        }

        NSInteger maxProgress = [OAExportBackupTask getEstimatedItemsSize:items itemsToDelete:@[] localItemsToDelete:@[] oldItemsToDelete:oldItemsToDelete] / 1024;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (_cancelled)
                return;
            
            _maxProgress = maxProgress;
            [OANetworkSettingsHelper.sharedInstance exportSettings:kBackupItemsKey items:items itemsToDelete:@[] localItemsToDelete:@[] listener:self];
        });
    });
}

- (void)downloadItem:(OASettingsItem *)item
                type:(EOARemoteFilesType)filesType
       shouldReplace:(BOOL)shouldReplace
      restoreDeleted:(BOOL)restoreDeleted
{
    [item setShouldReplace:shouldReplace];
    [OANetworkSettingsHelper.sharedInstance importSettings:[BackupUtils getItemFileName:item] items:@[item] filesType:filesType forceReadData:YES shouldReplace:shouldReplace restoreDeleted:restoreDeleted listener:self];
}

- (void)downloadItems:(NSArray<OASettingsItem *> *)items
{
    NSSet<OASettingsItem *> *itemsToDownload = [NSSet setWithArray:items];
    for (OARemoteFile *remoteFile in [_backupHelper.backup getRemoteFiles:EOARemoteFilesTypeUnique].allValues)
    {
        if (remoteFile.item && [itemsToDownload containsObject:remoteFile.item])
            _maxProgress += [_backupHelper calculateFileSize:remoteFile];
    }
    
    [NSNotificationCenter.defaultCenter postNotificationName:kBackupSyncStartedNotification object:nil];
    [OANetworkSettingsHelper.sharedInstance importSettings:kRestoreItemsKey items:items filesType:EOARemoteFilesTypeUnique forceReadData:YES listener:self];
}

- (void) deleteItem:(OASettingsItem *)item
{
    [OANetworkSettingsHelper.sharedInstance exportSettings:[BackupUtils getItemFileName:item] items:@[] itemsToDelete:@[item] localItemsToDelete:@[] listener:self];
}

- (void) deleteLocalItem:(OASettingsItem *)item
{
    [OANetworkSettingsHelper.sharedInstance exportSettings:[BackupUtils getItemFileName:item] items:@[] itemsToDelete:@[] localItemsToDelete:@[item] listener:self];
}

- (void)cancel
{
    _cancelled = YES;
    for (OAImportBackupTask *importTask in OANetworkSettingsHelper.sharedInstance.importAsyncTasks.allValues)
    {
        if (importTask.importListener != self)
            continue;

        [importTask requestCancellation];
        return;
    }

    [self onSyncFinished:nil];
}

- (void) uploadNewItems
{
    if (_cancelled)
        return;
    @try
    {
        OABackupInfo *info = _backupHelper.backup.backupInfo;
        NSArray<OASettingsItem *> *itemsToUpload = info.itemsToUpload;
        NSArray<OASettingsItem *> *itemsToDelete = info.itemsToDelete;
        NSArray<OASettingsItem *> *localItemsToDelete = info.itemsToLocalDelete;
        if (itemsToUpload.count > 0 || itemsToDelete.count > 0 || localItemsToDelete.count > 0)
            [OANetworkSettingsHelper.sharedInstance exportSettings:kBackupItemsKey items:itemsToUpload itemsToDelete:itemsToDelete localItemsToDelete:localItemsToDelete listener:self];
        else
            [self onSyncFinished:nil];
    }
    @catch (NSException *e)
    {
        NSLog(@"Backup generation error: %@", e.reason);
    }
}

- (NSInteger) calculateExportMaxProgress
{
    OABackupInfo *info = _backupHelper.backup.backupInfo;
    if (info)
    {
        NSMutableArray<OASettingsItem *> *oldItemsToDelete = [NSMutableArray array];
        for (OASettingsItem *item in info.itemsToUpload)
        {
            OAExportSettingsType *exportType = [OAExportSettingsType findBySettingsItem:item];
            if (exportType && [BackupUtils getVersionHistoryTypePref:exportType].get)
                [oldItemsToDelete addObject:item];
        }
        return [OAExportBackupTask getEstimatedItemsSize:info.itemsToUpload itemsToDelete:info.itemsToDelete localItemsToDelete:info.itemsToLocalDelete oldItemsToDelete:oldItemsToDelete];
    }
    return 0;
}

// MARK: OAOnPrepareBackupListener

- (void)onBackupPrepared:(nonnull OAPrepareBackupResult *)backupResult
{
    if (_syncOperation)
        [self startSync];
}

- (void)onBackupPreparing
{
}

// MARK: OAImportListener

- (void)onImportFinished:(BOOL)succeed needRestart:(BOOL)needRestart items:(NSArray<OASettingsItem *> *)items
{
    if (_cancelled)
        return [self onSyncFinished:nil];
    if (succeed)
        [BackupUtils updateCacheForItems:items];
    if (!_syncOperation)
        return [self onSyncFinished:nil];
    else
        [self uploadNewItems];
}

- (void)onImportItemFinished:(NSString *)type fileName:(NSString *)fileName
{
    [NSNotificationCenter.defaultCenter postNotificationName:kBackupItemFinishedNotification object:nil userInfo:@{@"type": type, @"name": fileName}];
}

- (void)onImportItemProgress:(NSString *)type fileName:(NSString *)fileName value:(int)value
{
    [NSNotificationCenter.defaultCenter  postNotificationName:kBackupItemProgressNotification object:nil userInfo:@{@"type": type, @"name": fileName, @"value": @(value)}];
}

- (void)onImportItemStarted:(NSString *)type fileName:(NSString *)fileName work:(int)work
{
    [NSNotificationCenter.defaultCenter  postNotificationName:kBackupItemStartedNotification object:nil userInfo:@{@"type": type, @"name": fileName, @"work": @(work)}];
}

- (void)onImportProgressUpdate:(NSInteger)value uploadedKb:(NSInteger)uploadedKb
{
    _importProgress = uploadedKb;
    float progress = (float) self.getGeneralProgress / _maxProgress;
    progress = progress > 1 ? 1 : progress;
    [NSNotificationCenter.defaultCenter postNotificationName:kBackupProgressUpdateNotification object:nil userInfo:@{@"progress": @(progress)}];
}

- (void)onSyncFinished:(NSDictionary *)info
{
    [OANetworkSettingsHelper.sharedInstance.syncBackupTasks removeObjectForKey:_key];
    [NSNotificationCenter.defaultCenter postNotificationName:kBackupSyncFinishedNotification object:nil userInfo:info];
}

// MARK: OABackupExportListener

- (void)onBackupExportFinished:(NSString *)error
{
    NSDictionary *info = nil;
    if (error)
        info = @{@"error": error};
    [self onSyncFinished:info];
}

- (void)onBackupExportProgressUpdate:(NSInteger)value
{
    OAExportBackupTask *exportTask = [OANetworkSettingsHelper.sharedInstance getExportTask:kBackupItemsKey];
    _exportProgress += exportTask.generalProgress - _lastProgress;
    float progress = (float) self.getGeneralProgress / _maxProgress;
    progress = progress > 1 ? 1 : progress;
    [NSNotificationCenter.defaultCenter postNotificationName:kBackupProgressUpdateNotification object:nil userInfo:@{@"progress": @(progress)}];
    _lastProgress = exportTask.generalProgress;
}

- (void)onBackupExportItemFinished:(NSString *)type fileName:(NSString *)fileName
{
    [NSNotificationCenter.defaultCenter postNotificationName:kBackupItemFinishedNotification object:nil userInfo:@{@"type": type, @"name": fileName}];
}

- (void)onBackupExportItemProgress:(NSString *)type fileName:(NSString *)fileName value:(NSInteger)value
{
    [NSNotificationCenter.defaultCenter postNotificationName:kBackupItemProgressNotification object:nil userInfo:@{@"type": type, @"name": fileName, @"value": @(value)}];
}

- (void)onBackupExportItemStarted:(NSString *)type fileName:(NSString *)fileName work:(NSInteger)work
{
    [NSNotificationCenter.defaultCenter postNotificationName:kBackupItemStartedNotification object:nil userInfo:@{@"type": type, @"name": fileName, @"work": @(work)}];
}

- (void)onBackupExportStarted
{
}

@end
