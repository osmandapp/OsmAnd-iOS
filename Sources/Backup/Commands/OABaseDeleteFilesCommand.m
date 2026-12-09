//
//  OABaseDeleteFilesCommand.m
//  OsmAnd Maps
//
//  Created by Paul on 13.07.2022.
//  Copyright © 2022 OsmAnd. All rights reserved.
//

#import "OABaseDeleteFilesCommand.h"
#import "OANetworkUtilities.h"
#import "OABackupDbHelper.h"
#import "OABackupHelper.h"
#import "OARemoteFile.h"
#import "OABackupError.h"
#import "OAOperationLog.h"

static const NSUInteger VERSIONS_CHUNK_SIZE = 100;
static const NSInteger MAX_CONCURRENT_DELETE_REQUESTS = 4;

@interface OADeleteRemoteFileTask : NSOperation

@property (nonatomic, readonly) OARemoteFile *remoteFile;
@property (nonatomic, readonly) NSData *response;
@property (nonatomic, readonly) NSString *error;

- (instancetype) initWithRequest:(OANetworkRequest *)request
                      remoteFile:(OARemoteFile *)remoteFile
                       byVersion:(BOOL)byVersion;

@end

@implementation OADeleteRemoteFileTask
{
    OANetworkRequest *_request;
    BOOL _byVersion;
}

- (instancetype) initWithRequest:(OANetworkRequest *)request
                      remoteFile:(OARemoteFile *)remoteFile
                       byVersion:(BOOL)byVersion
{
    self = [super init];
    if (self)
    {
        _request = request;
        _remoteFile = remoteFile;
        _byVersion = byVersion;
    }
    return self;
}

- (void)main
{
    OAOperationLog *operationLog = [[OAOperationLog alloc] initWithOperationName:@"deleteFile" debug:BACKUP_DEBUG_LOGS];
    [OANetworkUtilities sendRequest:_request async:NO onComplete:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        NSInteger statusCode = ((NSHTTPURLResponse *) response).statusCode;
        if (statusCode == 200 && !error && !_byVersion)
        {
            if (data)
                _response = data;
            [OABackupDbHelper.sharedDatabase removeUploadedFileInfo:[[OAUploadedFileInfo alloc] initWithType:_remoteFile.type name:_remoteFile.name]];
        }
        else if (statusCode != 200)
        {
            if (data)
                _error = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            else
                _error = [NSString stringWithFormat:@"Delete file request error code: %ld", ((NSHTTPURLResponse *)response).statusCode];
        }
    }];
    [operationLog finishOperation:_remoteFile.name];
}

@end

@implementation OABaseDeleteFilesCommand
{
    BOOL _byVersion;
    __weak id<OAOnDeleteFilesListener> _listener;
    NSArray<OADeleteRemoteFileTask *> *_tasks;
    NSMutableSet *_itemsProgress;
    NSObject *_itemsProgressLock;
    OABackupHelper *_backupHelper;
    NSOperationQueue *_executor;
    NSArray *_filesToDelete;
    NSMutableDictionary<OARemoteFile *, NSString *> *_versionErrors;
}

- (instancetype)initWithVersion:(BOOL)byVersion
{
    self = [super init];
    if (self) {
        _byVersion = byVersion;
        _backupHelper = OABackupHelper.sharedInstance;
        _tasks = @[];
        _itemsProgress = [NSMutableSet set];
        _itemsProgressLock = [NSObject new];
        _versionErrors = [NSMutableDictionary dictionary];
    }
    return self;
}

- (instancetype)initWithVersion:(BOOL)byVersion listener:(id<OAOnDeleteFilesListener>)listener
{
    self = [super init];
    if (self)
    {
        _byVersion = byVersion;
        _listener = listener;
        _backupHelper = OABackupHelper.sharedInstance;
        _itemsProgress = [NSMutableSet set];
        _itemsProgressLock = [NSObject new];
        _versionErrors = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)doInBackground
{
    // override
}

- (void)main
{
    [self onPreExecute];
    [self doInBackground];
    if (_filesToDelete && _filesToDelete.count > 0)
        [self deleteFiles:_filesToDelete];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self onPostExecute];
    });
}

- (void)setFilesToDelete:(NSArray *)files
{
    _filesToDelete = files;
}

- (BOOL) deleteFileVersions:(NSArray<OARemoteFile *> *)remoteFiles
{
    NSDictionary<NSString *, NSString *> *params = @{
        @"deviceid": _backupHelper.getDeviceId,
        @"accessToken": _backupHelper.getAccessToken
    };
    for (NSUInteger offset = 0; offset < remoteFiles.count; offset += VERSIONS_CHUNK_SIZE)
    {
        NSArray<OARemoteFile *> *chunk = [remoteFiles subarrayWithRange:NSMakeRange(offset, MIN(VERSIONS_CHUNK_SIZE, remoteFiles.count - offset))];
        NSMutableArray<NSDictionary *> *filesJson = [NSMutableArray array];
        for (OARemoteFile *file in chunk)
            [filesJson addObject:@{ @"name": file.name ?: @"", @"type": file.type ?: @"", @"updatetime": @(file.updatetimems) }];
        NSData *bodyData = [NSJSONSerialization dataWithJSONObject:filesJson options:0 error:nil];
        NSString *body = bodyData ? [[NSString alloc] initWithData:bodyData encoding:NSUTF8StringEncoding] : nil;

        __block NSData *responseData = nil;
        __block NSInteger statusCode = 0;
        __block NSError *requestError = nil;
        if (body)
        {
            [OANetworkUtilities sendRequestWithUrl:OABackupHelper.DELETE_FILE_VERSIONS_URL
                                            params:params
                                              body:body
                                       contentType:@"application/json"
                                              post:YES
                                             async:NO
                                        onComplete:^(NSData *data, NSURLResponse *response, NSError *error) {
                responseData = data;
                statusCode = ((NSHTTPURLResponse *) response).statusCode;
                requestError = error;
            }];
        }
        if (offset == 0 && statusCode == 404)
            return NO;

        NSString *chunkError = nil;
        NSArray *results = nil;
        if (!body)
            chunkError = @"Json creation error";
        else if (requestError)
            chunkError = requestError.localizedDescription;
        else if (statusCode != 200 || !responseData)
            chunkError = [[OABackupError alloc] initWithError:responseData ? [[NSString alloc] initWithData:responseData encoding:NSUTF8StringEncoding] : @""].toString;
        else
        {
            id json = [NSJSONSerialization JSONObjectWithData:responseData options:0 error:nil];
            id value = [json isKindOfClass:NSDictionary.class] ? json[@"results"] : nil;
            if ([value isKindOfClass:NSArray.class])
                results = value;
            else
                chunkError = @"Json parsing error";
        }
        for (NSUInteger i = 0; i < chunk.count; i++)
        {
            NSString *fileError = chunkError;
            if (results)
            {
                NSDictionary *item = i < results.count && [results[i] isKindOfClass:NSDictionary.class] ? results[i] : nil;
                NSString *status = item[@"status"];
                if (![status isEqual:@"deleted"] && ![status isEqual:@"already_missing"])
                    fileError = [item[@"message"] isKindOfClass:NSString.class] ? item[@"message"] : @"Unknown error";
            }
            if (fileError)
                _versionErrors[chunk[i]] = fileError;
            [self publishFileProgress:chunk[i]];
        }
    }
    return YES;
}

- (void) deleteFiles:(NSArray<OARemoteFile *> *)remoteFiles
{
    if (_byVersion && [self deleteFileVersions:remoteFiles])
        return;

    NSMutableDictionary<NSString *, NSString *> *commonParameters = [NSMutableDictionary dictionary];
    commonParameters[@"deviceid"] = _backupHelper.getDeviceId;
    commonParameters[@"accessToken"] = _backupHelper.getAccessToken;
    
    NSMutableArray<OADeleteRemoteFileTask *> *tasks = [NSMutableArray array];
    for (OARemoteFile *remoteFile in remoteFiles)
    {
        NSMutableDictionary<NSString *, NSString *> *parameters = [NSMutableDictionary dictionaryWithDictionary:commonParameters];
        parameters[@"name"] = remoteFile.name;
        parameters[@"type"] = remoteFile.type;
        if (_byVersion)
            parameters[@"updatetime"] = [NSString stringWithFormat:@"%ld", remoteFile.updatetimems];
        OANetworkRequest *r = [[OANetworkRequest alloc] init];
        r.url = _byVersion ? OABackupHelper.DELETE_FILE_VERSION_URL : OABackupHelper.DELETE_FILE_URL;
        r.params = parameters;
        r.post = YES;
        OADeleteRemoteFileTask *task = [[OADeleteRemoteFileTask alloc] initWithRequest:r remoteFile:remoteFile byVersion:_byVersion];
        __weak __typeof(self) weakSelf = self;
        __weak OADeleteRemoteFileTask *weakTask = task;
        task.completionBlock = ^{
            __strong __typeof(weakSelf) strongSelf = weakSelf;
            OADeleteRemoteFileTask *strongTask = weakTask;
            if (!strongSelf || !strongTask)
                return;
            
            [strongSelf publishProgress:strongTask];
        };
        [tasks addObject:task];
    }
    _tasks = [tasks copy];
    _executor = [[NSOperationQueue alloc] init];
    _executor.maxConcurrentOperationCount = MAX_CONCURRENT_DELETE_REQUESTS;
    [_executor addOperations:tasks waitUntilFinished:YES];
}

- (void) onPreExecute
{
    __strong id<OAOnDeleteFilesListener> listener = _listener;
    if (listener)
        [_backupHelper.backupListeners addDeleteFilesListener:listener];
}

- (NSArray<id<OAOnDeleteFilesListener>> *)getListeners
{
    return _backupHelper.backupListeners.getDeleteFilesListeners;
}

- (void)publishProgress:(id)task
{
    if (![task isKindOfClass:[OADeleteRemoteFileTask class]])
        return;
    
    [self publishFileProgress:((OADeleteRemoteFileTask *)task).remoteFile];
}

- (void)publishFileProgress:(OARemoteFile *)remoteFile
{
    if (!remoteFile)
        return;

    NSUInteger count = 0;
    @synchronized (_itemsProgressLock) {
        [_itemsProgress addObject:remoteFile];
        count = _itemsProgress.count;
    }

    for (id<OAOnDeleteFilesListener> listener in [self getListeners])
    {
        [listener onFileDeleteProgress:remoteFile progress:count];
    }
}

- (void) onPostExecute
{
    NSArray<id<OAOnDeleteFilesListener>> *listeners = [self getListeners];
    if (listeners.count > 0)
    {
        NSMutableDictionary<OARemoteFile *, NSString *> *errors = [NSMutableDictionary dictionaryWithDictionary:_versionErrors];
        for (OADeleteRemoteFileTask *task in _tasks)
        {
            BOOL success;
            NSString *message = nil;
            NSString *errorStr = task.error;
            if (errorStr)
            {
                if (errorStr.length > 0)
                {
                    message = [[OABackupError alloc] initWithError:errorStr].toString;
                    success = NO;
                }
                else
                {
                    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:task.response options:NSJSONReadingAllowFragments error:nil];
                    if (json[@"status"] && [json[@"status"] isEqualToString:@"ok"])
                    {
                        success = YES;
                    }
                    else
                    {
                        message = @"Unknown error";
                        success = NO;
                    }
                }
                if (!success)
                    errors[task.remoteFile] = message;
            }
        }
        for (id<OAOnDeleteFilesListener> listener in listeners) {
            [listener onFilesDeleteDone:errors];
        }
    }
    __strong id<OAOnDeleteFilesListener> listener = _listener;
    if (listener)
        [_backupHelper.backupListeners removeDeleteFilesListener:listener];
}

@end
