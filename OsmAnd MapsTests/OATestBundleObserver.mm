#import <XCTest/XCTest.h>
#import <UIKit/UIKit.h>
#import "OAAppDelegate.h"

#include <OsmAndCore.h>
#include <cstdlib>

// XCTest can exit the host without sending applicationWillTerminate:.
@interface OATestBundleObserver : NSObject <XCTestObservation>
@end

@implementation OATestBundleObserver

- (instancetype)init
{
    self = [super init];
    if (self)
        [XCTestObservationCenter.sharedTestObservationCenter addTestObserver:self];
    return self;
}

- (void)testBundleDidFinish:(NSBundle *)testBundle
{
    if (![testBundle isEqual:[NSBundle bundleForClass:self.class]])
        return;

    [XCTestObservationCenter.sharedTestObservationCenter removeTestObserver:self];
    [self performSelectorOnMainThread:@selector(prepareForExit) withObject:nil waitUntilDone:YES];
}

- (void)prepareForExit
{
    OAAppDelegate *delegate = (OAAppDelegate *)UIApplication.sharedApplication.delegate;
    // Short tests can finish while startup still needs the main run loop.
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:90];
    while (delegate.isAppInitializing)
    {
        if (deadline.timeIntervalSinceNow <= 0)
        {
            NSLog(@"Timed out waiting for the test host to finish startup before shutdown");
            return;
        }
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }

    // UIKit can still run queued work after testBundleDidFinish:. Register last so
    // shutdown runs at process exit, before the static Qt thread is destroyed.
    std::atexit([] {
        @autoreleasepool
        {
            OAAppDelegate *host = (OAAppDelegate *)UIApplication.sharedApplication.delegate;
            [host shutdownAppAndCore];
            NSLog(@"Released test host Core");

            // The geocoder tests initialize their own statically linked copy.
            if (OsmAnd::getCoreResourcesProvider())
            {
                OsmAnd::ReleaseCore();
                NSLog(@"Released test bundle Core");
            }
        }
    });
}

@end
