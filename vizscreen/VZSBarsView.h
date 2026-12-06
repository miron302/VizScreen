#import <UIKit/UIKit.h>

@interface VZSBarsView : UIView
@property (nonatomic) NSInteger barCount;        // 4...64
@property (nonatomic) CGFloat sensitivity;       // multiplier
@property (nonatomic, strong) UIColor *barColor;
// 64 raw band levels (0...255) straight from the analyser.
- (void)setLevels:(const uint8_t *)levels count:(NSInteger)count;
@end
