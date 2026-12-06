#import "VZSRootListController.h"
#import "VZSContextListController.h"
#import "VZSAboutListController.h"
#import <Preferences/PSSpecifier.h>
#import "VZSShared.h"

@implementation VZSRootListController

- (PSSpecifier *)linkNamed:(NSString *)name prefix:(NSString *)prefix {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self set:nil get:nil
                                                    detail:[VZSContextListController class] cell:PSLinkCell edit:nil];
    [s setProperty:prefix forKey:@"vzsPrefix"];
    return s;
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *s = [NSMutableArray array];

        PSSpecifier *g = [PSSpecifier groupSpecifierWithName:@"Visualiser"];
        [g setProperty:@"A cava-style 8-bit visualiser that sits at the bottom of the screen. Each screen has its own settings." forKey:@"footerText"];
        [s addObject:g];
        [s addObject:[self linkNamed:@"Home Screen" prefix:@"hs"]];
        [s addObject:[self linkNamed:@"Lock Screen" prefix:@"ls"]];

        PSSpecifier *gt = [PSSpecifier groupSpecifierWithName:@"Troubleshooting"];
        [gt setProperty:@"Animates the bars without any audio, so you can check that the visualiser is placed and shown correctly." forKey:@"footerText"];
        [s addObject:gt];
        PSSpecifier *demo = [PSSpecifier preferenceSpecifierNamed:@"Test Pattern" target:self
                                                              set:@selector(setPreferenceValue:specifier:)
                                                              get:@selector(readPreferenceValue:)
                                                           detail:nil cell:PSSwitchCell edit:nil];
        [demo setProperty:VZS_DOMAIN forKey:@"defaults"];
        [demo setProperty:@"demo" forKey:@"key"];
        [demo setProperty:@NO forKey:@"default"];
        [demo setProperty:@VZS_PREFS_NOTIFY forKey:@"PostNotification"];
        [s addObject:demo];

        [s addObject:[PSSpecifier emptyGroupSpecifier]];
        [s addObject:[PSSpecifier preferenceSpecifierNamed:@"About" target:self set:nil get:nil
                                                    detail:[VZSAboutListController class] cell:PSLinkCell edit:nil]];
        _specifiers = s;
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"VizScreen";
}
@end
