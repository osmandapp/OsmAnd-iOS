//
//  OAPrepareBackupResult.h
//  OsmAnd Maps
//
//  Created by Paul on 22.03.2022.
//  Copyright © 2022 OsmAnd. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class OABackupInfo, OASettingsItem, OARemoteFile, OALocalFile;

typedef NS_ENUM(NSInteger, EOARemoteFilesType) {
    EOARemoteFilesTypeAll = 0,
    EOARemoteFilesTypeUnique,
    EOARemoteFilesTypeUniqueInfo,
    EOARemoteFilesTypeDeleted,
    EOARemoteFilesTypeOld
};

@interface OAPrepareBackupResult : NSObject

@property (nonatomic) OABackupInfo *backupInfo;
@property (nonatomic) NSArray<OASettingsItem *> *settingsItems;

@property (nonatomic) NSDictionary<NSString *, OARemoteFile *> *remoteFiles;

@property (nonatomic) NSDictionary<NSString *, OALocalFile *> *localFiles;
@property (nonatomic, readonly) NSDictionary<NSString *, OALocalFile *> *normalizedLocalFiles;
@property (nonatomic, readonly) NSDictionary<NSString *, OARemoteFile *> *normalizedRemoteFiles;
@property (nonatomic) NSString *error;

- (void)setLocalFilesFromArray:(NSArray<OALocalFile *> *)localFiles;

- (NSDictionary<NSString *, OARemoteFile *> *) getRemoteFiles:(EOARemoteFilesType)type;
// for Swift: String keys there merge the NFC and NFD forms of a name
- (NSArray<OARemoteFile *> *) getRemoteFilesList:(EOARemoteFilesType)type;
- (OARemoteFile *) getRemoteFile:(NSString *)type fileName:(NSString *)fileName;
- (nullable OARemoteFile *) getOldRemoteFile:(OARemoteFile *)remoteFile;
- (nullable OARemoteFile *) getNormalizedRemoteFile:(NSString *)type fileName:(NSString *)fileName;
- (NSArray<OARemoteFile *> *) getNormalizedUniqueRemoteFiles;

- (void)setRemoteFilesFromArray:(NSArray<OARemoteFile *> *)remoteFiles;

@end

NS_ASSUME_NONNULL_END
