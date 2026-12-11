#import <XCTest/XCTest.h>
#import "OABackupDbHelper.h"
#import "OABackupImporter.h"
#import "OAFileSettingsItem.h"
#import "OARemoteFile.h"
#import "OsmAnd_Maps-Swift.h"

@interface OAFileSettingsItem (CloudNameFormsTests)
- (NSOrderedSet<NSString *> *) getGpxDbPathsInOtherForms:(NSString *)filePath;
@end

@interface OABackupImporter (CloudNameFormsTests)
- (NSString *)getInfoTempFilePath:(OARemoteFile *)remoteFile;
@end

static NSString * const kType = @"GPX";
static NSString * const kNfcFolder = @"0-T25989-test-Köln";
static NSString * const kNfdFolder = @"0-T25989-test-Köln";
static NSString * const kNfcTrack = @"München.gpx";
static NSString * const kNfdTrack = @"München.gpx";

@interface OACloudNameFormsTests : XCTestCase
@end

@implementation OACloudNameFormsTests

- (void)testRemoveUploadedFileInfoRemovesEverySpelling
{
    OABackupDbHelper *db = OABackupDbHelper.sharedDatabase;
    NSString *nfcName = [kNfcFolder stringByAppendingFormat:@"/%@", kNfcTrack];
    NSArray<NSString *> *names = @[nfcName,
                                   [kNfdFolder stringByAppendingFormat:@"/%@", kNfdTrack],
                                   [kNfdFolder stringByAppendingFormat:@"/%@", kNfcTrack]];
    NSString *otherName = [kNfcFolder stringByAppendingString:@"/Other.gpx"];
    for (NSString *name in [names arrayByAddingObject:otherName])
        [db updateFileUploadTime:kType name:name updateTime:1];

    [db removeUploadedFileInfo:[[OAUploadedFileInfo alloc] initWithType:kType name:nfcName]];

    for (NSString *name in names)
        XCTAssertNil([db getUploadedFileInfo:kType name:name], @"%@", name);
    XCTAssertNotNil([db getUploadedFileInfo:kType name:otherName]);
    [db removeUploadedFileInfo:[[OAUploadedFileInfo alloc] initWithType:kType name:otherName]];
}

- (void)testGpxDbLookupTriesPathAsIsFirst
{
    NSString *mixedPath = [NSString stringWithFormat:@"/tracks/%@/%@/Route.gpx", kNfdFolder, @"München"];
    NSString *nfcPath = mixedPath.precomposedStringWithCanonicalMapping;

    NSOrderedSet<NSString *> *paths = [[[OAFileSettingsItem alloc] init] getGpxDbPathsInOtherForms:mixedPath];

    XCTAssertEqualObjects(paths.firstObject, mixedPath);
    XCTAssertTrue([paths containsObject:nfcPath]);
    XCTAssertFalse([paths containsObject:mixedPath.decomposedStringWithCanonicalMapping]);
}

- (void)testTrashDownloadTakesNewestContent
{
    OARemoteFile *newerContent = [self remoteFile:kNfcTrack time:20000 size:10];
    OARemoteFile *olderContent = [self remoteFile:kNfdTrack time:10000 size:10];
    OARemoteFile *newerDeletedFirst = [self remoteFile:kNfcTrack time:30000 size:-1];
    OARemoteFile *olderDeletedLast = [self remoteFile:kNfdTrack time:31000 size:-1];

    OATrashItem *item = [[[OATrashItem alloc] initWithOldFile:newerContent deletedFile:newerDeletedFirst deletedFiles:@[newerDeletedFirst]]
                         addingWithOldFile:olderContent deletedFile:olderDeletedLast];
    OATrashItem *reversed = [[[OATrashItem alloc] initWithOldFile:olderContent deletedFile:olderDeletedLast deletedFiles:@[olderDeletedLast]]
                             addingWithOldFile:newerContent deletedFile:newerDeletedFirst];

    for (OATrashItem *trashItem in @[item, reversed])
    {
        XCTAssertEqual(trashItem.oldFile, newerContent);
        XCTAssertEqual(trashItem.deletedFile, olderDeletedLast);
        XCTAssertEqual(trashItem.deletedFiles.count, 2);
    }
}

- (void)testInfoOfEachNameFormHasItsOwnTempFile
{
    OABackupImporter *importer = [[OABackupImporter alloc] initWithListener:nil];
    NSString *nfcInfo = [kNfcFolder stringByAppendingFormat:@"/%@.info", kNfcTrack];
    NSString *nfdInfo = [kNfdFolder stringByAppendingFormat:@"/%@.info", kNfdTrack];

    NSString *nfcPath = [importer getInfoTempFilePath:[self remoteFile:nfcInfo time:1 size:10]];
    NSString *nfdPath = [importer getInfoTempFilePath:[self remoteFile:nfdInfo time:1 size:10]];
    NSString *asciiPath = [importer getInfoTempFilePath:[self remoteFile:@"0-T25989-test/Route.gpx.info" time:1 size:10]];

    XCTAssertFalse([nfcPath.precomposedStringWithCanonicalMapping isEqualToString:nfdPath.precomposedStringWithCanonicalMapping]);
    XCTAssertTrue([asciiPath hasSuffix:@"GPX/0-T25989-test/Route.gpx.info"]);
}

- (OARemoteFile *)remoteFile:(NSString *)name time:(long)time size:(NSInteger)size
{
    return [[OARemoteFile alloc] initWithJson:@{ @"type": kType, @"name": name, @"updatetimems": @(time), @"filesize": @(size) }];
}

@end
