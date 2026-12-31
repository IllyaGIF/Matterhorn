#import "MHMinimalBrowserController+Updates.h"

#import "MHAppearance.h"
#import "MHMenuView.h"
#import "MHRunningMark.h"
#import "MHSettingsView.h"

using namespace mh::browser;

namespace {

constexpr NSTimeInterval kLaunchDelay = 4;
constexpr NSTimeInterval kOfferInterval = 3;
constexpr NSTimeInterval kPostponement = 24 * 60 * 60;
NSString* const kPostponedVersionKey = @"MatterhornPostponedVersion";
NSString* const kPostponedDateKey = @"MatterhornPostponedDate";

BOOL isPostponed(NSString* version)
{
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    NSDate* date = [defaults objectForKey:kPostponedDateKey];
    if (![date isKindOfClass:[NSDate class]] || ![version isEqualToString:[defaults stringForKey:kPostponedVersionKey]])
        return NO;
    const NSTimeInterval passed = -[date timeIntervalSinceNow];
    return passed >= 0 && passed < kPostponement;
}

void postpone(NSString* version)
{
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:version forKey:kPostponedVersionKey];
    [defaults setObject:[NSDate date] forKey:kPostponedDateKey];
}

}

@interface MHMinimalBrowserController (UpdateSupport)

- (void)presentDialog:(MHDialogView*)dialog;
- (void)showNotice:(NSString*)text;
- (void)updateSettings;
- (void)closePanel;

@end

@interface MHMinimalBrowserController (UpdateDialogs)

- (void)presentUpdateDialogWithTitle:(NSString*)title message:(NSString*)message cancelTitle:(NSString*)cancelTitle acceptTitle:(NSString*)acceptTitle;
- (void)dismissUpdateDialog;
- (void)offerUpdate;
- (void)offerUpdateWhenPossible;
- (BOOL)canOfferUpdate;
- (void)showUpdateProgress;
- (NSString*)updateDescription;
- (void)chooseUpdate:(MHSetting*)setting;
- (void)automaticUpdatesChanged:(MHSetting*)setting;

@end

@implementation MHMinimalBrowserController (Updates)

- (void)startUpdater
{
    if (_updater)
        return;
    NSString* caches = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES) objectAtIndex:0];
    _updater = [[MHUpdater alloc] initWithHost:_host directory:[caches stringByAppendingPathComponent:@"Update"]];
    _updater.delegate = self;
    NSString* installed = [_updater takeInstalledVersion];
    if (installed)
        [self showNotice:[NSString stringWithFormat:NSLocalizedString(@"Matterhorn is updated to version %@", nil), installed]];
    [self performSelector:@selector(checkForUpdateIfNeeded) withObject:nil afterDelay:kLaunchDelay];
}

- (void)checkForUpdateIfNeeded
{
    if (_started && !_updateDialog)
        [_updater checkIfNeeded];
}

- (void)updaterDidChange:(MHUpdater*)updater
{
    if ([updater isUpdating]) {
        [self showUpdateProgress];
        return;
    }
    const BOOL wasUpdating = _updateShowsProgress;
    if (wasUpdating)
        [self dismissUpdateDialog];
    if (_settingsView)
        [self updateSettings];
    if (updater.state == MHUpdaterFailed && (wasUpdating || (_updateRequested && [updater hasUpdate])))
        [self presentUpdateDialogWithTitle:NSLocalizedString(@"The update did not finish", nil) message:updater.problem cancelTitle:NSLocalizedString(@"Later", nil) acceptTitle:NSLocalizedString(@"Try again", nil)];
    else if (updater.state == MHUpdaterAvailable && !wasUpdating)
        _updateRequested ? [self offerUpdate] : [self offerUpdateWhenPossible];
    if (updater.state != MHUpdaterChecking)
        _updateRequested = NO;
}

- (void)updaterWillInstall:(MHUpdater*)updater
{
    [_session saveAndWait];
    [MHRunningMark remove];
    _host->suspend();
}

- (void)updaterDidNotInstall:(MHUpdater*)updater
{
    _host->resume();
    [MHRunningMark place];
}

- (BOOL)canOfferUpdate
{
    return !_updateDialog && !_confirmation && !_pageDialog && !_offeredDownload && !_welcomeView && !_panel && !_tabsPanel && !_menuView.superview && !_findBar && !_addressEditing
        && !_fullscreen && !_pressing && _keyboardTop == CGFLOAT_MAX && !self.modalViewController
        && (![[UIApplication sharedApplication] respondsToSelector:@selector(applicationState)] || [UIApplication sharedApplication].applicationState == UIApplicationStateActive);
}

- (void)offerUpdateWhenPossible
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(offerUpdateWhenPossible) object:nil];
    if (_updater.state != MHUpdaterAvailable || isPostponed([_updater version]))
        return;
    if ([self canOfferUpdate])
        [self offerUpdate];
    else
        [self performSelector:@selector(offerUpdateWhenPossible) withObject:nil afterDelay:kOfferInterval];
}

- (void)offerUpdate
{
    NSString* title = [NSString stringWithFormat:NSLocalizedString(@"Version %@ is available", nil), [_updater version]];
    NSString* message = _updater.installable
        ? [NSString stringWithFormat:NSLocalizedString(@"The download is %@. The browser will close and open again by itself, your tabs will stay.", nil), [MHDownloads textForSize:[_updater size]]]
        : NSLocalizedString(@"This device does not let the browser update itself. The new version can be downloaded from its page.", nil);
    [self presentUpdateDialogWithTitle:title message:message cancelTitle:NSLocalizedString(@"Later", nil) acceptTitle:_updater.installable ? NSLocalizedString(@"Update", nil) : NSLocalizedString(@"Open the page", nil)];
}

- (void)presentUpdateDialogWithTitle:(NSString*)title message:(NSString*)message cancelTitle:(NSString*)cancelTitle acceptTitle:(NSString*)acceptTitle
{
    [self dismissUpdateDialog];
    _updateDialog = [[MHDialogView alloc] initWithTitle:title message:message cancelTitle:cancelTitle acceptTitle:acceptTitle input:nil];
    _updateDialog.delegate = self;
    [self presentDialog:_updateDialog];
}

- (void)dismissUpdateDialog
{
    MHDialogView* dialog = [_updateDialog autorelease];
    _updateDialog = nil;
    _updateShowsProgress = NO;
    dialog.delegate = nil;
    [dialog finishAccepted:NO];
}

- (void)showUpdateProgress
{
    if (!_updateShowsProgress) {
        [self presentUpdateDialogWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Updating to version %@", nil), [_updater version]] message:@" " cancelTitle:NSLocalizedString(@"Cancel", nil) acceptTitle:nil];
        _updateShowsProgress = YES;
    }
    const uint64_t size = [_updater size];
    switch (_updater.state) {
    case MHUpdaterDownloading:
        _updateDialog.message = [NSString stringWithFormat:NSLocalizedString(@"%@ of %@", nil), [MHDownloads textForSize:[_updater received]], [MHDownloads textForSize:size]];
        [_updateDialog showProgress:size ? static_cast<CGFloat>([_updater received]) / size : 0];
        break;
    case MHUpdaterVerifying:
        _updateDialog.message = NSLocalizedString(@"Checking the file…", nil);
        [_updateDialog showActivity];
        break;
    default:
        _updateDialog.message = NSLocalizedString(@"Installing. The browser will close and open again by itself.", nil);
        [_updateDialog showActivity];
        [_updateDialog removeButtons];
        break;
    }
}

- (void)finishUpdateDialogAccepted:(BOOL)accepted
{
    _updateDialog = nil;
    if (_updateShowsProgress) {
        _updateShowsProgress = NO;
        postpone([_updater version]);
        [_updater cancel];
    } else if (!accepted) {
        postpone([_updater version]);
    } else if (_updater.installable) {
        [_updater update];
    } else {
        if (_panel)
            [self closePanel];
        [self openAddressInNewTab:[MHUpdater pageAddress]];
    }
}

- (NSString*)updateDescription
{
    switch (_updater.state) {
    case MHUpdaterChecking:
        return NSLocalizedString(@"Checking…", nil);
    case MHUpdaterCurrent:
        return NSLocalizedString(@"You have the latest version", nil);
    case MHUpdaterFailed:
        return _updater.problem;
    case MHUpdaterAvailable:
        return [NSString stringWithFormat:NSLocalizedString(@"Version %@ is available", nil), [_updater version]];
    default:
        return nil;
    }
}

- (MHSettingGroup*)updateSettingGroup
{
    const BOOL available = _updater.state == MHUpdaterAvailable;
    return [MHSettingGroup groupWithTitle:NSLocalizedString(@"Updates", nil) settings:[NSArray arrayWithObjects:
        [MHSetting commandWithTitle:available ? NSLocalizedString(@"Update the browser", nil) : NSLocalizedString(@"Check for updates", nil) detail:[self updateDescription] glyph:reloadGlyph action:@selector(chooseUpdate:)],
        [MHSetting switchWithTitle:NSLocalizedString(@"Check automatically", nil) detail:nil glyph:clockGlyph on:[MHUpdater checksAutomatically] action:@selector(automaticUpdatesChanged:)], nil]];
}

- (void)chooseUpdate:(MHSetting*)setting
{
    if (_updater.state == MHUpdaterAvailable) {
        [self offerUpdate];
    } else if (_started) {
        _updateRequested = YES;
        [_updater check];
    }
}

- (void)automaticUpdatesChanged:(MHSetting*)setting
{
    [MHUpdater setChecksAutomatically:setting.on];
}

@end
