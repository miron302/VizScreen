#import "VZSContextListController.h"
#import "VZSShared.h"
#import "VZSColor.h"
#import <Preferences/PSSpecifier.h>
#import <notify.h>

// Private method, exists at runtime but is missing from the SDK headers.
@interface PSSpecifier (VZSPrivate)
- (void)setValues:(NSArray *)values titles:(NSArray *)titles;
@end

@implementation VZSContextListController

- (NSString *)prefix { return [self.specifier propertyForKey:@"vzsPrefix"] ?: @"hs"; }
- (NSString *)keyFor:(NSString *)k { return [NSString stringWithFormat:@"%@_%@", self.prefix, k]; }

- (PSSpecifier *)bind:(PSSpecifier *)s key:(NSString *)k default:(id)def {
    [s setProperty:VZS_DOMAIN forKey:@"defaults"];
    [s setProperty:[self keyFor:k] forKey:@"key"];
    [s setProperty:def forKey:@"default"];
    [s setProperty:@VZS_PREFS_NOTIFY forKey:@"PostNotification"];
    return s;
}

- (PSSpecifier *)listNamed:(NSString *)name key:(NSString *)k default:(id)def values:(NSArray *)vals titles:(NSArray *)titles {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
                                                       set:@selector(setPreferenceValue:specifier:)
                                                       get:@selector(readPreferenceValue:)
                                                    detail:NSClassFromString(@"PSListItemsController")
                                                      cell:PSLinkListCell edit:nil];
    [s setValues:vals titles:titles];
    return [self bind:s key:k default:def];
}

- (PSSpecifier *)switchNamed:(NSString *)name key:(NSString *)k default:(BOOL)def {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
                                                       set:@selector(setPreferenceValue:specifier:)
                                                       get:@selector(readPreferenceValue:)
                                                    detail:nil cell:PSSwitchCell edit:nil];
    return [self bind:s key:k default:@(def)];
}

// keep the height a whole number of points
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)spec {
    if ([[spec propertyForKey:@"key"] hasSuffix:@"_height"]) value = @(round([value doubleValue]));
    [super setPreferenceValue:value specifier:spec];
}

- (NSUserDefaults *)defaults { return [[NSUserDefaults alloc] initWithSuiteName:VZS_DOMAIN]; }

- (UIColor *)currentColor {
    return VZSColorFromHex([[self defaults] stringForKey:[self keyFor:@"color"]],
                           VZSColorFromHex(VZS_DEFAULT_COLOR_HEX, UIColor.systemPinkColor));
}

- (UIImage *)swatch:(UIColor *)c {
    CGFloat d = 29;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(d, d)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, d, d) cornerRadius:7];
        [c setFill]; [p fill];
        [[UIColor colorWithWhite:0.5 alpha:0.35] setStroke]; p.lineWidth = 1; [p stroke];
    }];
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        BOOL lock = [self.prefix isEqualToString:@"ls"];
        self.title = lock ? @"Lock Screen" : @"Home Screen";
        NSMutableArray *s = [NSMutableArray array];

        // --- power
        PSSpecifier *g1 = [PSSpecifier groupSpecifierWithName:nil];
        [g1 setProperty:lock ? @"Shows the visualiser along the bottom of the Lock Screen while audio is playing."
                             : @"Shows the visualiser along the bottom edge of the Home Screen, behind your icons and dock, while audio is playing. It stays at the bottom of the screen even if the dock is moved."
                     forKey:@"footerText"];
        [s addObject:g1];
        [s addObject:[self switchNamed:@"Enabled" key:@"enabled" default:YES]];

        // --- look
        [s addObject:[PSSpecifier groupSpecifierWithName:@"Appearance"]];
        [s addObject:[self listNamed:@"Bars" key:@"bars" default:@32
                              values:@[@8, @12, @16, @24, @32, @48, @64]
                              titles:@[@"8", @"12", @"16", @"24", @"32", @"48", @"64"]]];
        PSSpecifier *col = [PSSpecifier preferenceSpecifierNamed:@"Bar Colour" target:self set:nil get:nil
                                                          detail:nil cell:PSButtonCell edit:nil];
        col->action = @selector(pickColor);
        [col setProperty:[self swatch:[self currentColor]] forKey:@"iconImage"];
        [s addObject:col];

        PSSpecifier *g2 = [PSSpecifier groupSpecifierWithName:nil];
        [g2 setProperty:@"Uses the dominant colour of the current track's cover art. The colour above is the fallback when there is none." forKey:@"footerText"];
        [s addObject:g2];
        [s addObject:[self switchNamed:@"Adapt to Cover Art" key:@"adapt" default:NO]];

        // --- height
        PSSpecifier *gh = [PSSpecifier groupSpecifierWithName:@"Height"];
        [gh setProperty:@"How tall the visualiser can grow, in points, from a thin strip at the bottom of the screen up to half of the screen. Taller bars show more detail." forKey:@"footerText"];
        [s addObject:gh];
        PSSpecifier *hs = [PSSpecifier preferenceSpecifierNamed:@"Height" target:self
                                                            set:@selector(setPreferenceValue:specifier:)
                                                            get:@selector(readPreferenceValue:)
                                                         detail:nil cell:PSSliderCell edit:nil];
        [hs setProperty:@16 forKey:@"min"];
        [hs setProperty:@(floor(UIScreen.mainScreen.bounds.size.height / 2.0)) forKey:@"max"];   // half of the screen
        [hs setProperty:@YES forKey:@"showValue"];
        [hs setProperty:@NO forKey:@"isContinuous"];
        [s addObject:[self bind:hs key:@"height" default:@48]];

        // --- response
        PSSpecifier *g3 = [PSSpecifier groupSpecifierWithName:@"Response"];
        [g3 setProperty:@"Higher sensitivity makes the bars react more to quiet audio." forKey:@"footerText"];
        [s addObject:g3];
        [s addObject:[self listNamed:@"Sensitivity" key:@"sens" default:@1.0
                              values:@[@0.25, @0.5, @0.75, @1.0, @1.25, @1.5, @2.0, @2.5, @3.0]
                              titles:@[@"0.25×", @"0.5×", @"0.75×", @"1.0×", @"1.25×", @"1.5×", @"2.0×", @"2.5×", @"3.0×"]]];
        _specifiers = s;
    }
    return _specifiers;
}

#pragma mark colour picker

- (void)pickColor {
    UIColorPickerViewController *vc = [UIColorPickerViewController new];
    vc.delegate = self;
    vc.supportsAlpha = NO;
    vc.title = @"Bar Colour";
    vc.selectedColor = [self currentColor];
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)saveColor:(UIColor *)c {
    [[self defaults] setObject:VZSHexFromColor(c) forKey:[self keyFor:@"color"]];
    notify_post(VZS_PREFS_NOTIFY);
}

- (void)colorPickerViewController:(UIColorPickerViewController *)vc didSelectColor:(UIColor *)color continuously:(BOOL)continuously {
    if (!continuously) [self saveColor:color];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)vc {
    [self saveColor:vc.selectedColor];
    [self reloadSpecifiers];   // refresh the swatch
}
@end
