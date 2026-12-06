// VizScreen - SpringBoard side: places one bars view at the bottom of the
// Home Screen root view and one at the bottom of the Lock Screen root view.
// Both are anchored to the *screen bottom*, never to SBDockView, so moving /
// hiding the dock (Dockify etc.) does not move the visualiser.
#import <UIKit/UIKit.h>
#import "VZSHost.h"

@interface SBHomeScreenViewController : UIViewController @end
@interface CSCoverSheetViewController : UIViewController @end

%hook SBHomeScreenViewController
- (void)viewDidLayoutSubviews {
    %orig;
    [[VZSHost shared] attachToView:self.view context:@"hs"];
}
%end

%hook CSCoverSheetViewController
- (void)viewDidLayoutSubviews {
    %orig;
    [[VZSHost shared] attachToView:self.view context:@"ls"];
}
%end

%ctor {
    @autoreleasepool { [VZSHost shared]; }
}
