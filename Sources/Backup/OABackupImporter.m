//
//  OABackupImporter.m
//  OsmAnd Maps
//
//  Created by Paul on 09.04.2022.
//  Copyright © 2022 OsmAnd. All rights reserved.
//

#import "OABackupImporter.h"
#import "OABackupHelper.h"
#import "OAFavoritesBackupMerger.h"
#import "OABackupListeners.h"
#import "OABackupDbHelper.h"
#import "OAPrepareBackupResult.h"
#import "OARemoteFile.h"
#import "OABackupInfo.h"
#import "OASettingsItem.h"
#import "OASettingsItemReader.h"
#import "OAFileSettingsItem.h"
#import "OASettingsImporter.h"
#import "OAGpxSettingsItem.h"
#import "OACollectionSettingsItem.h"
#import "OAOperationLog.h"
#import "OAAtomicInteger.h"
#import "Localization.h"
#import "OsmAndApp.h"
#import "OsmAnd_Maps-Swift.h"

@interface OAItemFileDownloadTask : NSOperation

- (instancetype)initWithFilePath:(NSString *)filePath reader:(OASettingsItemReader *)reader;

@end

@implementation OAItemFileDownloadTask
{
    NSString *_filePath;
    OASettingsItemReader *_reader;
}

- (instancetype)initWithFilePath:(NSString *)filePath reader:(OASettingsItemReader *)reader
{
    self = [super init];
    if (self) {
        _filePath = filePath;
        _reader = reader;
    }
    return self;
}

- (void) main
{
    [self downloadItemFile:_filePath reader:_reader];
}

- (void) downloadItemFile:(NSString *)tempFilePath reader:(OASettingsItemReader *)reader
{
    OASettingsItem *item = reader.item;
    NSError *err = nil;
    [reader readFromFile:tempFilePath error:&err];
    [item applyAdditionalParams:tempFilePath];
    if (err)
        NSLog(@"Error reading downloaded item: %@", tempFilePath);
}

@end

@interface OAFileDownloadTask : NSOperation

- (instancetype)initWithFilePath:(NSString *)filePath remoteFile:(OARemoteFile *)remoteFile onDownloadFileListener:(id<OAOnDownloadFileListener>)onDownloadFileListener;

@property (nonatomic, readonly) NSString *error;

@end

@implementation OAFileDownloadTask
{
    NSString *_filePath;
    OARemoteFile *_remoteFile;
    
    __weak id<OAOnDownloadFileListener> _onDownloadFileListener;
}

- (instancetype)initWithFilePath:(NSString *)filePath remoteFile:(OARemoteFile *)remoteFile onDownloadFileListener:(id<OAOnDownloadFileListener>)onDownloadFileListener
{
    self = [super init];
    if (self)
    {
        _filePath = filePath;
        _remoteFile = remoteFile;
        _onDownloadFileListener = onDownloadFileListener;
    }
    return self;
}

- (void)main
{
    @try
    {
        __strong id<OAOnDownloadFileListener> listener = _onDownloadFileListener;
        _error = [OABackupHelper.sharedInstance downloadFile:_filePath remoteFile:_remoteFile listener:listener];
    }
    @catch (NSException *exception)
    {
        _error = exception.reason;
        NSLog(@"Error in OAFileDownloadTask.main(): %@", exception.reason);
    }
}

@end

@implementation OACollectItemsResult

@end

@interface OABackupImporter () <OAOnDownloadFileListener>

- (void) importItemFile:(OARemoteFile *)remoteFile item:(OASettingsItem *)item forceReadData:(BOOL)forceReadData;

@end

@implementation OAItemFileImportTask
{
    OARemoteFile *_remoteFile;
    OASettingsItem *_item;
    BOOL _forceReadData;
    __weak OABackupImporter *_importer;
}

- (instancetype) initWithRemoteFile:(OARemoteFile *)remoteFile item:(OASettingsItem *)item importer:(OABackupImporter *)importer forceReadData:(BOOL)forceReadData
{
    self = [super init];
    if (self)
    {
        _remoteFile = remoteFile;
        _item = item;
        _forceReadData = forceReadData;
        _importer = importer;
    }
    return self;
}

- (void)main
{
    [_importer importItemFile:_remoteFile item:_item forceReadData:_forceReadData];
}

@end

@implementation OABackupImporter
{
    OABackupHelper *_backupHelper;
    __weak id<OANetworkImportProgressListener> _listener;
    
    BOOL _cancelled;
    
    NSOperationQueue *_queue;
    
    OAAtomicInteger *_dataProgress;
    OAAtomicInteger *_downloadedDataProgress;
    OAAtomicInteger *_itemsProgress;
    NSString *_tmpFilesDir;
}

- (instancetype) initWithListener:(id<OANetworkImportProgressListener>)listener
{
    self = [super init];
    if (self)
    {
        _listener = listener;
        _backupHelper = OABackupHelper.sharedInstance;
        _queue = [[NSOperationQueue alloc] init];
        _queue.maxConcurrentOperationCount = 10;

        _tmpFilesDir = NSTemporaryDirectory();
        _tmpFilesDir = [_tmpFilesDir stringByAppendingPathComponent:@"backupTmp"];
        _dataProgress = [[OAAtomicInteger alloc] initWithInteger:0];
        _downloadedDataProgress = [[OAAtomicInteger alloc] initWithInteger:0];
        _itemsProgress = [[OAAtomicInteger alloc] initWithInteger:0];
    }
    return self;
}

- (OACollectItemsResult *) collectItems:(NSArray<OASettingsItem *> *)settingsItems
                              readItems:(BOOL)readItems
                         restoreDeleted:(BOOL)restoreDeleted
{
    OACollectItemsResult *result = [[OACollectItemsResult alloc] init];
    __block NSString *error = nil;
    OAOperationLog *operationLog = [[OAOperationLog alloc] initWithOperationName:@"collectRemoteItems" debug:BACKUP_DEBUG_LOGS];
    [operationLog startOperation];
    @try
    {
        [_backupHelper downloadFileList:^(NSInteger status, NSString * _Nonnull message, NSArray<OARemoteFile *> * _Nonnull remoteFiles) {
            if (status == STATUS_SUCCESS)
            {
                if (settingsItems)
                {
                    NSDictionary<OARemoteFile *, OASettingsItem *> *items = [BackupUtils getRemoteFilesSettingsItems:settingsItems remoteFiles:remoteFiles infoFiles:YES];
                    remoteFiles = items.allKeys;
                }
                result.remoteFiles = remoteFiles;
                @try
                {
                    result.items = [self getRemoteItems:remoteFiles readItems:readItems restoreDeleted:restoreDeleted];
                }
                @catch (NSException *e)
                {
                    error = e.reason;
                }
            }
            else
            {
                error = message;
            }
        }];
    }
    @catch (NSException *e)
    {
        NSLog(@"Failed to collect items for backup");
    }
    [operationLog finishOperation];
    if (error.length > 0)
        @throw [NSException exceptionWithName:@"IllegalArgumentException" reason:error userInfo:nil];
    
    return result;
}

- (void) importItems:(NSArray<OASettingsItem *> *)items
         remoteFiles:(NSArray<OARemoteFile *> *)remoteFiles
       forceReadData:(BOOL)forceReadData
      restoreDeleted:(BOOL)restoreDeleted
{
    if (items.count == 0)
        @throw [NSException exceptionWithName:@"IllegalArgumentException" reason:@"No setting items" userInfo:nil];

    if (remoteFiles.count == 0)
        @throw [NSException exceptionWithName:@"IllegalArgumentException" reason:@"No remote files" userInfo:nil];
    OAOperationLog *operationLog = [[OAOperationLog alloc] initWithOperationName:@"importItems" debug:BACKUP_DEBUG_LOGS];
    [operationLog startOperation];
    NSMutableArray<OAItemFileImportTask *> *tasks = [NSMutableArray array];
    NSMutableDictionary<OARemoteFile *, OASettingsItem *> *remoteFileItems = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, OASettingsItem *> *itemsByFileName = [NSMutableDictionary dictionary];
    for (OASettingsItem *settingsItem in items)
    {
        NSString *fileName = [self.class removeLeadingSlash:settingsItem.fileName];
        if (fileName && !itemsByFileName[fileName])
            itemsByFileName[fileName] = settingsItem;
    }
    for (OARemoteFile *remoteFile in remoteFiles)
    {
        NSString *fileName = remoteFile.item != nil ? remoteFile.item.fileName : nil;
        OASettingsItem *item = fileName != nil ? [self getImportItem:items itemsByFileName:itemsByFileName fileName:fileName] : nil;
        if (item != nil)
        {
            remoteFileItems[remoteFile] = item;
            if (forceReadData)
                [tasks addObject:[[OAItemFileImportTask alloc] initWithRemoteFile:remoteFile item:item importer:self forceReadData:true]];
            else
                [_backupHelper updateFileUploadTime:remoteFile.type fileName:remoteFile.name uploadTime:remoteFile.clienttimems];
        }
    }
    [_queue addOperations:tasks waitUntilFinished:YES];

    if (!restoreDeleted)
    {
        [remoteFileItems enumerateKeysAndObjectsUsingBlock:^(OARemoteFile * _Nonnull key, OASettingsItem * _Nonnull obj, BOOL * _Nonnull stop) {
            obj.localModifiedTime = key.clienttimems;
            obj.lastModifiedTime = key.clienttimems;
        }];
    }

    [operationLog finishOperation];
}

- (void) importItemFile:(OARemoteFile *)remoteFile item:(OASettingsItem *)item forceReadData:(BOOL)forceReadData
{
    OASettingsItemReader *reader = item.getReader;
    NSString *fileName = remoteFile.getTypeNamePath;
    NSString *tempFilePath = [_tmpFilesDir stringByAppendingPathComponent:fileName];
    @try
    {
        if (reader)
        {
            NSString *errorStr = [_backupHelper downloadFile:tempFilePath remoteFile:remoteFile listener:self];
            BOOL error = errorStr.length > 0;
            if (!error)
            {
                [reader readFromFile:tempFilePath error:nil];
                if (forceReadData)
                {
                    if ([item isKindOfClass:OACollectionSettingsItem.class])
                        [((OACollectionSettingsItem *) item) processDuplicateItems];
                    
                    [item apply];
                }

                [self updateFileMd5Digest:remoteFile item:item];
                [self updateFileUploadTime:remoteFile item:item];
                [OAFavoritesBackupMerger onDownloadSuccess:item remoteFile:remoteFile];
            }
            if ([NSFileManager.defaultManager fileExistsAtPath:tempFilePath])
                [NSFileManager.defaultManager removeItemAtPath:tempFilePath error:nil];
            if (error)
            {
                @throw [NSException exceptionWithName:@"IOException" reason:[NSString stringWithFormat:@"Error reading temp item file %@: %@", fileName, errorStr] userInfo:nil];
            }
            
        }
        [item applyAdditionalParams:tempFilePath];
    }
    @catch (NSException *exception)
    {
        [item.warnings addObject:[NSString stringWithFormat:OALocalizedString(@"settings_item_read_error"), item.name]];
        NSLog(@"Error reading item data: %@ %@", item.name, exception.reason);
    }
}

- (void)updateFileMd5Digest:(OARemoteFile *)remoteFile item:(OASettingsItem *)item
{
    if (![item isKindOfClass:OAFileSettingsItem.class])
        return;

    OAFileSettingsItem *settingsItem = (OAFileSettingsItem *) item;
    if ([settingsItem needMd5Digest])
    {
        OABackupDbHelper *dbHelper = [OABackupDbHelper sharedDatabase];
        OAUploadedFileInfo *fileInfo = [dbHelper getUploadedFileInfo:remoteFile.type name:remoteFile.name];
        NSString *lastMd5 = fileInfo != nil ? fileInfo.md5Digest : nil;
        if (!lastMd5 || lastMd5.length == 0)
        {
            NSString *md5Digest = [OAUtilities fileMD5:settingsItem.filePath];
            if (md5Digest.length > 0)
            {
                [_backupHelper updateFileMd5Digest:[OASettingsItemType typeName:item.type]
                                          fileName:remoteFile.name
                                            md5Hex:md5Digest];
            }
        }
    }
}

- (void)updateFileUploadTime:(OARemoteFile *)remoteFile item:(OASettingsItem *)item
{
    long time = remoteFile.updatetimems;
    [_backupHelper updateFileUploadTime:remoteFile.type fileName:remoteFile.name uploadTime:time];
    if ([item isKindOfClass:OAFileSettingsItem.class])
    {
        NSFileManager *fileManager = NSFileManager.defaultManager;
        BOOL isDir = NO;
        NSString *itemFileName = [BackupUtils getFileItemName:(OAFileSettingsItem *) item];
        [fileManager fileExistsAtPath:itemFileName isDirectory:&isDir];
        if (isDir)
        {
            [_backupHelper updateFileUploadTime:[OASettingsItemType typeName:item.type]
                                       fileName:itemFileName
                                     uploadTime:time];
        }
    }
}

- (NSArray<OASettingsItem *> *) getRemoteItems:(NSArray<OARemoteFile *> *)remoteFiles readItems:(BOOL)readItems restoreDeleted:(BOOL)restoreDeleted
{
    if (remoteFiles.count == 0)
        return @[];
    NSMutableArray<OASettingsItem *> *items = [NSMutableArray array];
    @try
    {
        OAOperationLog *operationLog = [[OAOperationLog alloc] initWithOperationName:@"getRemoteItems" debug:BACKUP_DEBUG_LOGS];
        [operationLog startOperation];
        NSMutableDictionary *json = [NSMutableDictionary dictionary];
        NSMutableArray *itemsJson = [NSMutableArray array];
        json[@"items"] = itemsJson;

        NSMutableArray<OARemoteFile *> *uniqueRemoteFiles = [NSMutableArray array];
        NSMutableDictionary<NSString *, OARemoteFile *> *deletedRemoteFilesMap = [NSMutableDictionary dictionary];
        [self collectUniqueRemoteFiles:remoteFiles uniqueRemoteFiles:uniqueRemoteFiles deletedRemoteFilesMap:deletedRemoteFilesMap];
        [operationLog log:@"build uniqueRemoteFiles"];

        NSMutableSet<NSString *> *remoteInfoNames = [NSMutableSet set];
        NSMutableArray<OARemoteFile *> *remoteInfoFiles = [NSMutableArray array];
        NSMutableDictionary<NSString *, OARemoteFile *> *remoteInfoFilesMap = [NSMutableDictionary dictionary];
        NSMutableDictionary<NSString *, OARemoteFile *> *remoteItemFilesMap = [NSMutableDictionary dictionary];
    
        [self processUniqueRemoteFiles:uniqueRemoteFiles
                    remoteItemFilesMap:remoteItemFilesMap
                    remoteInfoFilesMap:remoteInfoFilesMap
                       remoteInfoNames:remoteInfoNames
                       remoteInfoFiles:remoteInfoFiles
                             readItems:readItems];
        [operationLog log:@"build maps"];

        NSMutableArray<OARemoteFile *> *noInfoRemoteItemFiles = [NSMutableArray array];
        [self collectNoInfoRemoteItemFiles:noInfoRemoteItemFiles remoteItemFilesMap:remoteItemFilesMap remoteInfoNames:remoteInfoNames];
        
        [operationLog log:@"build noInfoRemoteItemFiles"];

        if (readItems || remoteInfoFilesMap.count > 0)
            [self generateItemsJson:itemsJson remoteInfoFilesMap:remoteInfoFilesMap remoteInfoFiles:remoteInfoFiles];
        if (!readItems)
            [self generateItemsJson:itemsJson remoteInfoFiles:remoteInfoFiles];
        [self addRemoteFilesToJson:itemsJson noInfoRemoteItemFiles:noInfoRemoteItemFiles];
        [operationLog log:@"generateItemsJson"];

        OASettingsItemsFactory *itemsFactory = [[OASettingsItemsFactory alloc] initWithParsedJSON:json];
        [operationLog log:@"create setting items"];
        NSArray<OASettingsItem *> *settingsItemList = [itemsFactory getItems];
        if (settingsItemList.count == 0)
            return @[];
        
        [self updateFilesInfo:remoteItemFilesMap settingsItemList:settingsItemList restoreDeleted:restoreDeleted];
        [self updateFilesInfo:deletedRemoteFilesMap settingsItemList:settingsItemList restoreDeleted:restoreDeleted];
        [items addObjectsFromArray:settingsItemList];
        [operationLog log:@"updateFilesInfo"];
        [operationLog finishOperation];
    }
    @catch (NSException *e)
    {
        @throw [NSException exceptionWithName:e.name reason:e.reason userInfo:nil];
    }
    return items;
}

- (void)collectUniqueRemoteFiles:(NSArray<OARemoteFile *> *)remoteFiles
               uniqueRemoteFiles:(NSMutableArray<OARemoteFile *> *)uniqueRemoteFiles
           deletedRemoteFilesMap:(NSMutableDictionary<NSString *, OARemoteFile *> *)deletedRemoteFiles
{
    NSMutableSet<NSString *> *uniqueFileIds = [[NSMutableSet alloc] init];
    for (OARemoteFile *file in remoteFiles)
    {
        NSString *fileId = [file getTypeNamePath];
        if ([file isDeleted])
        {
            NSString *fileName = [file getTypeNamePath];
            if (![fileName hasSuffix:OABackupHelper.INFO_EXT] && !deletedRemoteFiles[fileName])
                deletedRemoteFiles[fileName] = file;
        }
        else if (![uniqueFileIds containsObject:fileId])
        {
            [uniqueFileIds addObject:fileId];
            [uniqueRemoteFiles addObject:file];
        }
    }
}

- (void)processUniqueRemoteFiles:(NSArray<OARemoteFile *> *)uniqueRemoteFiles
              remoteItemFilesMap:(NSMutableDictionary<NSString *, OARemoteFile *> *)remoteItemFilesMap
              remoteInfoFilesMap:(NSMutableDictionary<NSString *, OARemoteFile *> *)remoteInfoFilesMap
                 remoteInfoNames:(NSMutableSet<NSString *> *)remoteInfoNames
                 remoteInfoFiles:(NSMutableArray<OARemoteFile *> *)remoteInfoFiles
                       readItems:(BOOL)readItems
{
    NSDictionary<NSString *, OAUploadedFileInfo *> *infoMap = [OABackupDbHelper.sharedDatabase getUploadedFileInfoMap];
    OABackupInfo *backupInfo = _backupHelper.backup.backupInfo;
    NSArray<OARemoteFile *> *filesToDelete = backupInfo != nil ? backupInfo.filesToDelete : @[];
    for (OARemoteFile *remoteFile in uniqueRemoteFiles)
    {
        NSString *fileName = remoteFile.getTypeNamePath;
        if ([fileName hasSuffix:OABackupHelper.INFO_EXT])
        {
            BOOL delete = NO;
            NSString *origFileName = [remoteFile.name stringByDeletingPathExtension];
            for (OARemoteFile *file in filesToDelete)
            {
                if ([file.name isEqualToString:origFileName])
                {
                    delete = YES;
                    break;
                }
            }
            OAUploadedFileInfo *fileInfo = infoMap[[OABackupDbHelper getUploadedFileInfoKey:remoteFile.type name:origFileName]];
            long uploadTime = fileInfo != nil ? fileInfo.uploadTime : 0;
            if ([self shouldDownloadOnCollecting:remoteFile defValue:readItems]
                && (uploadTime != remoteFile.updatetimems || delete))
                remoteInfoFilesMap[[self getInfoTempFilePath:remoteFile]] = remoteFile;
            
            NSString *itemFileName = [fileName stringByDeletingPathExtension];
            [remoteInfoNames addObject:itemFileName];
            [remoteInfoFiles addObject:remoteFile];
        }
        else if (!remoteItemFilesMap[fileName])
        {
            remoteItemFilesMap[fileName] = remoteFile;
        }
    }
}

+ (NSString *)removeLeadingSlash:(NSString *)fileName
{
    return [fileName hasPrefix:@"/"] ? [fileName substringFromIndex:1] : fileName;
}

// The item of the same name form first, so a track keeps the .info of its own form
- (OASettingsItem *)getImportItem:(NSArray<OASettingsItem *> *)items
                  itemsByFileName:(NSDictionary<NSString *, OASettingsItem *> *)itemsByFileName
                         fileName:(NSString *)fileName
{
    OASettingsItem *item = itemsByFileName[[self.class removeLeadingSlash:fileName]];
    if (item)
        return item;
    for (OASettingsItem *settingsItem in items)
    {
        if ([settingsItem applyFileName:fileName])
            return settingsItem;
    }
    return nil;
}

// Two Unicode forms of a name are one file on the device, so such a name is hashed
- (NSString *)getInfoTempFilePath:(OARemoteFile *)remoteFile
{
    NSString *fileName = remoteFile.getTypeNamePath;
    if ([OABackupDbHelper hasTwoNameForms:fileName])
        fileName = [remoteFile.type stringByAppendingPathComponent:[HashHelper md5Hex:fileName]];
    return [_tmpFilesDir stringByAppendingPathComponent:fileName];
}

- (BOOL)shouldDownloadOnCollecting:(OARemoteFile *)remoteFile defValue:(BOOL)defValue
{
    NSString *type = remoteFile.type;
    return defValue || [type isEqualToString:[OASettingsItemType typeName:EOASettingsItemTypeQuickActions]];
}

- (void)collectNoInfoRemoteItemFiles:(NSMutableArray<OARemoteFile *> *)noInfoRemoteItemFiles
                  remoteItemFilesMap:(NSDictionary<NSString *, OARemoteFile *> *)remoteItemFilesMap
                     remoteInfoNames:(NSSet<NSString *> *)remoteInfoNames
{
    [remoteItemFilesMap enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull itemFileName, OARemoteFile * _Nonnull remoteFile, BOOL * _Nonnull stop) {
        BOOL hasInfo = NO;
        for (NSString *remoteInfoName in remoteInfoNames)
        {
            if ([itemFileName isEqualToString:remoteInfoName] || [itemFileName hasPrefix:[remoteInfoName stringByAppendingString:@"/"]])
            {
                hasInfo = YES;
                break;
            }
        }
        if (!hasInfo && !remoteFile.isRecordedVoiceFile)
        {
            [noInfoRemoteItemFiles addObject:remoteFile];
        }
    }];
}

- (void) updateFilesInfo:(NSDictionary<NSString *, OARemoteFile *> *)remoteFiles
        settingsItemList:(NSArray<OASettingsItem *> *)settingsItemList
          restoreDeleted:(BOOL)restoreDeleted
{
    NSMutableDictionary<NSString *, OARemoteFile *> *remoteFilesMap = [NSMutableDictionary dictionaryWithDictionary:remoteFiles];
    for (OASettingsItem *settingsItem in settingsItemList)
    {
        NSArray<OARemoteFile *> *foundRemoteFiles = [self getItemRemoteFiles:settingsItem remoteFiles:remoteFilesMap];
        for (OARemoteFile *remoteFile in foundRemoteFiles)
        {
            remoteFile.item = settingsItem;
            if (![remoteFile isDeleted])
            {
                if (!restoreDeleted)
                    settingsItem.lastModifiedTime = remoteFile.clienttimems;
                if ([settingsItem isKindOfClass:OAFileSettingsItem.class])
                {
                    OAFileSettingsItem *fileSettingsItem = (OAFileSettingsItem *) settingsItem;
                    fileSettingsItem.size = remoteFile.filesize;
                }
            }
        }
    }
}

- (NSArray<OARemoteFile *> *) getItemRemoteFiles:(OASettingsItem *)item remoteFiles:(NSMutableDictionary<NSString *, OARemoteFile *> *)remoteFiles
{
    NSMutableArray<OARemoteFile *> *res = [NSMutableArray array];
    NSString *fileName = item.fileName;
    if (fileName.length > 0)
    {
        if ([fileName characterAtIndex:0] != '/')
            fileName = [@"/" stringByAppendingString:fileName];
        
        if ([item isKindOfClass:OAGpxSettingsItem.class])
        {
            NSString *folder = @"/tracks";
            if ([fileName hasPrefix:folder])
                fileName = [fileName substringFromIndex:folder.length];
        }
        NSString *typeFileName = [[OASettingsItemType typeName:item.type] stringByAppendingString:fileName];
        OARemoteFile *remoteFile = remoteFiles[typeFileName];
        [remoteFiles removeObjectForKey:typeFileName];
        if (remoteFile != nil)
            [res addObject:remoteFile];
        NSMutableArray<NSString *> *toDelete = [NSMutableArray array];
        [remoteFiles enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull remoteFileName, OARemoteFile * _Nonnull obj, BOOL * _Nonnull stop) {
            if ([remoteFileName hasPrefix:[typeFileName stringByAppendingString:@"/"]])
            {
                [res addObject:obj];
                [toDelete addObject:remoteFileName];
            }
        }];
        for (NSString *key in toDelete)
        {
            [remoteFiles removeObjectForKey:key];
        }
    }
    return res;
}

- (void) generateItemsJson:(NSMutableArray *)itemsJson
           remoteInfoFiles:(NSArray<OARemoteFile *> *)remoteInfoFiles
{
    for (OARemoteFile *remoteFile in remoteInfoFiles)
    {
        NSString *fileName = remoteFile.name;
        fileName = [fileName stringByDeletingPathExtension];
        NSString *type = remoteFile.type;
        NSMutableDictionary *itemJson = [NSMutableDictionary dictionary];
        itemJson[@"type"] = type;
        if ([[OASettingsItemType typeName:EOASettingsItemTypeGpx] isEqualToString:type])
        {
            fileName = [@"tracks" stringByAppendingPathComponent:fileName];
        }
        
        if ([[OASettingsItemType typeName:EOASettingsItemTypeProfile] isEqualToString:type])
        {
            NSMutableDictionary *appMode = [NSMutableDictionary dictionary];
            NSRange rOriginal = [fileName rangeOfString:@"profile_"];
            NSString *name = fileName;
            if (NSNotFound != rOriginal.location)
                name = [fileName stringByReplacingCharactersInRange:rOriginal withString:@""];
            if ([name.pathExtension isEqualToString:@"json"])
                name = [name stringByDeletingPathExtension];
            appMode[@"stringKey"] = name;
            itemJson[@"appMode"] = appMode;
        }
        itemJson[@"file"] = fileName;
        [itemsJson addObject:itemJson];
    }
}

- (void) generateItemsJson:(NSMutableArray *)itemsJson
        remoteInfoFilesMap:(NSDictionary<NSString *, OARemoteFile *> *)remoteInfoFilesMap
           remoteInfoFiles:(NSMutableArray<OARemoteFile *> *)remoteInfoFiles
{
    NSMutableArray<OAFileDownloadTask *> *tasks = [NSMutableArray array];
    __weak OABackupImporter *weakSelf = self;
    [remoteInfoFilesMap enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, OARemoteFile * _Nonnull remoteFile, BOOL * _Nonnull stop) {
        [tasks addObject:[[OAFileDownloadTask alloc] initWithFilePath:key remoteFile:remoteFile onDownloadFileListener:weakSelf]];
        [remoteInfoFiles removeObject:remoteFile];
    }];
    
    [_queue addOperations:tasks waitUntilFinished:YES];

    BOOL hasDownloadErrors = [self hasDownloadErrors:tasks];
    if (!hasDownloadErrors)
    {
        for (NSString *filePath in remoteInfoFilesMap.allKeys)
        {
            NSError *err = nil;
            NSData *data = [NSData dataWithContentsOfFile:filePath options:NSDataReadingMappedIfSafe error:&err];
            if (!err && data)
            {
                NSError *jsonErr = nil;
                id json = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:&jsonErr];
                if (json && ! jsonErr)
                    [itemsJson addObject:json];
                else
                    NSLog(@"generateItemsJson error: filePath:%@ %@", filePath, [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]);
            }
            else
            {
                @throw [NSException exceptionWithName:@"IOException" reason:[NSString stringWithFormat:@"Error reading item info: %@", filePath.lastPathComponent] userInfo:nil];
            }
        }
    }
    else
    {
        @throw [NSException exceptionWithName:@"IOException" reason:@"Error downloading items info" userInfo:nil];
    }
}

- (void) addRemoteFilesToJson:(NSMutableArray *)itemsJson noInfoRemoteItemFiles:(NSArray<OARemoteFile *> *)noInfoRemoteItemFiles
{
//    NSMutableSet<NSString *> *fileItems = [NSMutableSet set];
    for (OARemoteFile *remoteFile in noInfoRemoteItemFiles)
    {
        NSString *type = remoteFile.type;
        NSString *fileName = remoteFile.name;
        if ([type isEqualToString:[OASettingsItemType typeName:EOASettingsItemTypeFile]] && [fileName hasPrefix:@"voice/"])
        {
            // TODO: support voice
//            EOAFileSubtype subtype = [OAFileSubtype getSubtypeByFileName:fileName];
//            fileName = fileName.lastPathComponent;
//            NSString *typeName = [NSString stringWithFormat:@"%@___%@", subtype, fileName];
//            if (![fileItems containsObject:typeName])
//            {
//                [fileItems addObject:typeName];
//                NSDictionary *itemJson = @{
//                    @"type" : type,
//                    @"file" : fileName,
//                    @"subtype" : [OAFileSettingsItemFileSubtype getSubtypeName:subtype] // TODO: check what is actually passed here
//                };
//                [itemsJson addObject:itemJson];
//            }
        }
        else
        {
            [itemsJson addObject:@{
                @"type" : type,
                @"file" : fileName
            }];
        }
    }
}

- (BOOL) hasDownloadErrors:(NSArray<OAFileDownloadTask *> *)tasks
{
    BOOL hasError = NO;
    for (OAFileDownloadTask *task in tasks)
    {
        if (task.error.length > 0)
        {
            hasError = YES;
            break;
        }
    }
    return hasError;
}

// MARK: OAOnDownloadFileListener

- (BOOL)isDownloadCancelled
{
    return self.cancelled;
}

- (void)onFileDownloadDone:(NSString *)type fileName:(NSString *)fileName estSize:(NSInteger) estSize error:(NSString *)error
{
    [_itemsProgress addAndGet:1];
    [_downloadedDataProgress addAndGet:estSize];
    [_dataProgress set:0];
    __strong id<OANetworkImportProgressListener> listener = _listener;
    if (listener)
    {
        [listener itemExportDone:type fileName:fileName];
        [listener updateGeneralProgress:_itemsProgress.get uploadedKb:
         _downloadedDataProgress.get];
    }
}

- (void)onFileDownloadProgress:(NSString *)type fileName:(NSString *)fileName progress:(NSInteger)progress deltaWork:(NSInteger)deltaWork itemFileName:(NSString *)itemFileName
{
    NSInteger p = [_dataProgress addAndGet:(int) deltaWork] + [_downloadedDataProgress get];
    __strong id<OANetworkImportProgressListener> listener = _listener;
    if (listener)
    {
        [listener updateItemProgress:type fileName:fileName progress:(int)progress];
        [listener updateGeneralProgress:_itemsProgress.get uploadedKb:p];
    }
}

- (void)onFileDownloadStarted:(NSString *)type fileName:(NSString *)fileName work:(NSInteger)work itemFileName:(NSString *)itemFileName
{
    __strong id<OANetworkImportProgressListener> listener = _listener;
    if (listener)
        [listener itemExportStarted:type fileName:fileName work:work];
}

@end
