#import <UIKit/UIKit.h>

@interface VZSHost : NSObject
+ (instancetype)shared;
// context: @"hs" (Home Screen) or @"ls" (Lock Screen)
- (void)attachToView:(UIView *)root context:(NSString *)ctx;
@end
