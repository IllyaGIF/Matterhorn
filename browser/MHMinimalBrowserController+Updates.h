#import "MHMinimalBrowserController.h"
#import "MHUpdater.h"

@class MHSettingGroup;

@interface MHMinimalBrowserController (Updates) <MHUpdaterDelegate>

- (void)startUpdater;
- (void)checkForUpdateIfNeeded;
- (MHSettingGroup*)updateSettingGroup;
- (void)finishUpdateDialogAccepted:(BOOL)accepted;

@end
