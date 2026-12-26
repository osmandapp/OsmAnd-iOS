#import "OABaseNavbarViewController.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EOAGPXImportDestination)
{
    EOAGPXImportDestinationFavorites,
    EOAGPXImportDestinationTrack,
    EOAGPXImportDestinationCancel
};

@interface OAGPXImportDestinationViewController : OABaseNavbarViewController

- (instancetype)initWithFileName:(NSString *)fileName
                     pointsCount:(NSInteger)pointsCount
                      completion:(void (^)(EOAGPXImportDestination destination))completion;

@end

NS_ASSUME_NONNULL_END
