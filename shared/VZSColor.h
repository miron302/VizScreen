#import <UIKit/UIKit.h>

static inline UIColor *VZSColorFromHex(NSString *hex, UIColor *fallback) {
    if (![hex isKindOfClass:[NSString class]]) return fallback;
    NSString *h = [hex stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"# "]];
    unsigned v = 0;
    if (h.length != 6 || ![[NSScanner scannerWithString:h] scanHexInt:&v]) return fallback;
    return [UIColor colorWithRed:((v >> 16) & 255) / 255.0 green:((v >> 8) & 255) / 255.0 blue:(v & 255) / 255.0 alpha:1];
}

static inline NSString *VZSHexFromColor(UIColor *c) {
    CGFloat r = 1, g = 1, b = 1, a = 1;
    [c getRed:&r green:&g blue:&b alpha:&a];
    return [NSString stringWithFormat:@"#%02X%02X%02X",
            (int)round(MAX(0, MIN(1, r)) * 255), (int)round(MAX(0, MIN(1, g)) * 255), (int)round(MAX(0, MIN(1, b)) * 255)];
}
