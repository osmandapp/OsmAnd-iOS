#import <UIKit/UIKit.h>

@class OAProduct;

NS_ASSUME_NONNULL_BEGIN

@interface OADiscountBottomSheetViewController : UIViewController

@property (nonatomic, copy, nullable) void (^onOpen)(void);

- (instancetype)initWithSaleTitle:(NSString *)saleTitle
                     description:(NSString *)description
                        discount:(NSString *)discount
                         product:(nullable OAProduct *)product
                            icon:(nullable UIImage *)icon
                     buttonTitle:(NSString *)buttonTitle;

@end

NS_ASSUME_NONNULL_END
