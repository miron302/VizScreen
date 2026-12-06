#import "VZSAboutListController.h"
#import <Preferences/PSSpecifier.h>

@implementation VZSAboutListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        self.title = @"About";
        NSMutableArray *s = [NSMutableArray array];

        [s addObject:[PSSpecifier groupSpecifierWithName:nil]];
        [s addObject:[PSSpecifier preferenceSpecifierNamed:@"Made by miron302" target:self set:nil get:nil
                                                    detail:nil cell:PSStaticTextCell edit:nil]];

        [s addObject:[PSSpecifier emptyGroupSpecifier]];
        PSSpecifier *link = [PSSpecifier preferenceSpecifierNamed:@"https://github.com/miron302" target:self set:nil get:nil
                                                           detail:nil cell:PSButtonCell edit:nil];
        link->action = @selector(openGitHub);
        [s addObject:link];

        [s addObject:[PSSpecifier emptyGroupSpecifier]];
        PSSpecifier *ver = [PSSpecifier preferenceSpecifierNamed:@"Version" target:self set:nil
                                                             get:@selector(version:) detail:nil cell:PSTitleValueCell edit:nil];
        [s addObject:ver];
        _specifiers = s;
    }
    return _specifiers;
}

- (id)version:(PSSpecifier *)spec { return @"1.0.0"; }

- (void)openGitHub {
    [[UIApplication sharedApplication] openURL:[NSURL URLWithString:@"https://github.com/miron302"] options:@{} completionHandler:nil];
}
@end
