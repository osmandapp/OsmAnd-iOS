#import <XCTest/XCTest.h>
#import "OABackupDbHelper.h"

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

@end
