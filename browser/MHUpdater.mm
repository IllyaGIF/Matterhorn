#import "MHUpdater.h"

#import "MHDownloads.h"
#import "MHInstallerProcess.h"

#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char** environ;

namespace {

constexpr mh::StringView kFeed = "https://api.github.com/repos/IllyaGIF/Matterhorn/releases/latest";
constexpr mh::StringView kPackages = "https://github.com/IllyaGIF/Matterhorn/releases/download/";
constexpr NSTimeInterval kCheckInterval = 60 * 60;
constexpr NSTimeInterval kSavingTimeout = 5;
constexpr NSTimeInterval kInstallationTimeout = 5 * 60;
constexpr uint64_t kUnpackedShare = 4;
constexpr uint64_t kSpaceReserve = 20 * 1000 * 1000;
constexpr mode_t kReadableByInstaller = 0644;
NSString* const kPageAddress = @"https://github.com/IllyaGIF/Matterhorn/releases/latest";
NSString* const kManualChecksKey = @"MatterhornManualUpdateChecks";
NSString* const kInstallingVersionKey = @"MatterhornInstallingVersion";

NSString* stringFromText(const mh::Vector<char>& text)
{
    return [[[NSString alloc] initWithBytes:text.data() length:text.size() encoding:NSUTF8StringEncoding] autorelease];
}

NSString* installedVersion()
{
    return [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
}

int compareWithInstalled(const mh::app::Release& release)
{
    return mh::app::compareVersions(mh::StringView(release.version.data(), release.version.size()), mh::StringView::fromCString([installedVersion() UTF8String]));
}

NSString* problemText(mh::app::UpdateFailure failure, BOOL downloading)
{
    switch (failure) {
    case mh::app::UpdateFailure::Certificate:
        return NSLocalizedString(@"The connection to GitHub is not secure.", nil);
    case mh::app::UpdateFailure::Clock:
        return NSLocalizedString(@"Check the date and time in the settings of the device.", nil);
    case mh::app::UpdateFailure::Busy:
        return NSLocalizedString(@"GitHub asks to wait. Try again in an hour.", nil);
    case mh::app::UpdateFailure::Missing:
        return NSLocalizedString(@"The file is no longer on GitHub.", nil);
    case mh::app::UpdateFailure::Storage:
        return NSLocalizedString(@"The file could not be saved. Check the free space.", nil);
    case mh::app::UpdateFailure::Damaged:
        return NSLocalizedString(@"The downloaded file is damaged.", nil);
    default:
        return downloading ? NSLocalizedString(@"The connection was lost. What has been downloaded is kept.", nil) : NSLocalizedString(@"There is no connection to GitHub.", nil);
    }
}

pid_t startInstaller(const char* const* arguments, int output)
{
    posix_spawn_file_actions_t actions;
    if (posix_spawn_file_actions_init(&actions) != 0)
        return 0;
    pid_t process = 0;
    if ((output >= 0 && posix_spawn_file_actions_adddup2(&actions, output, STDOUT_FILENO) != 0)
        || posix_spawn(&process, arguments[0], &actions, nullptr, const_cast<char* const*>(arguments), environ) != 0)
        process = 0;
    posix_spawn_file_actions_destroy(&actions);
    return process;
}

int exitStatus(pid_t process)
{
    int status = 0;
    while (waitpid(process, &status, 0) < 0) {
        if (errno != EINTR)
            return -1;
    }
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

BOOL installerWorks()
{
    const char* const arguments[] = { [[[NSBundle mainBundle] executablePath] fileSystemRepresentation], kInstallerMode, kInstallerCheck, nullptr };
    const pid_t process = startInstaller(arguments, -1);
    return process && exitStatus(process) == 0;
}

BOOL hasSpace(NSString* directory, uint64_t needed)
{
    struct statfs volume;
    return statfs([directory fileSystemRepresentation], &volume) != 0 || static_cast<uint64_t>(volume.f_bavail) * volume.f_bsize >= needed;
}

}

@interface MHUpdater ()

- (void)setState:(MHUpdaterState)state;
- (void)failWithProblem:(NSString*)problem;
- (void)findInstaller;
- (void)installerFound:(NSNumber*)works;
- (void)finishCheckWithState:(MHUpdaterState)state;
- (BOOL)preparePackage;
- (BOOL)describesUpdate:(const mh::Vector<mh::u8>&)information;
- (void)install;
- (void)startInstallation;
- (void)readInstaller:(NSNumber*)input;
- (void)installerFinished:(NSString*)problem;
- (void)stopInstaller;
- (void)removePackagesExcept:(NSString*)name;
- (void)beginTask;
- (void)endTask;

@end

@implementation MHUpdater

@synthesize delegate = _delegate;
@synthesize state = _state;
@synthesize installable = _installable;
@synthesize problem = _problem;

+ (BOOL)checksAutomatically
{
    return ![[NSUserDefaults standardUserDefaults] boolForKey:kManualChecksKey];
}

+ (void)setChecksAutomatically:(BOOL)automatically
{
    [[NSUserDefaults standardUserDefaults] setBool:!automatically forKey:kManualChecksKey];
}

+ (NSString*)pageAddress
{
    return kPageAddress;
}

- (id)initWithHost:(mh::app::EngineHost*)host directory:(NSString*)directory
{
    self = [super init];
    if (!self)
        return nil;
    _host = host;
    _directory = [directory copy];
    _task = UIBackgroundTaskInvalid;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(install) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self endTask];
    [_directory release];
    [_package release];
    [_problem release];
    [_lastCheck release];
    [super dealloc];
}

- (NSString*)takeInstalledVersion
{
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    NSString* version = [defaults stringForKey:kInstallingVersionKey];
    if (!version)
        return nil;
    [defaults removeObjectForKey:kInstallingVersionKey];
    if (![version isEqualToString:installedVersion()])
        return nil;
    [self removePackagesExcept:nil];
    return version;
}

- (NSString*)version
{
    return stringFromText(_release.version);
}

- (uint64_t)size
{
    return _release.size;
}

- (uint64_t)received
{
    return _received;
}

- (BOOL)hasUpdate
{
    return _release.size && compareWithInstalled(_release) > 0;
}

- (BOOL)isUpdating
{
    return _state == MHUpdaterDownloading || _state == MHUpdaterVerifying || _state == MHUpdaterInstalling;
}

- (void)setState:(MHUpdaterState)state
{
    _state = state;
    [UIApplication sharedApplication].idleTimerDisabled = [self isUpdating];
    if (![self isUpdating])
        [self endTask];
    [_delegate updaterDidChange:self];
}

- (void)failWithProblem:(NSString*)problem
{
    [_problem release];
    _problem = [problem copy];
    [self setState:MHUpdaterFailed];
}

- (void)check
{
    if (_state == MHUpdaterChecking || [self isUpdating])
        return;
    [self setState:MHUpdaterChecking];
    _host->checkForUpdate({ kFeed, kPackages });
}

- (void)checkIfNeeded
{
    if ([MHUpdater checksAutomatically] && (!_lastCheck || -[_lastCheck timeIntervalSinceNow] > kCheckInterval || [_lastCheck timeIntervalSinceNow] > 0))
        [self check];
}

- (void)finishCheckWithState:(MHUpdaterState)state
{
    [_lastCheck release];
    _lastCheck = [[NSDate alloc] init];
    [self setState:state];
}

- (void)findInstaller
{
    NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
    [self performSelectorOnMainThread:@selector(installerFound:) withObject:[NSNumber numberWithBool:installerWorks()] waitUntilDone:NO];
    [pool release];
}

- (void)installerFound:(NSNumber*)works
{
    _installable = [works boolValue];
    if (_state == MHUpdaterChecking)
        [self finishCheckWithState:MHUpdaterAvailable];
}

- (void)applyState:(const mh::app::UpdateState&)state
{
    if (_state == MHUpdaterChecking) {
        if (state.phase == mh::app::UpdatePhase::Checked) {
            _release = state.release.clone();
            if ([self hasUpdate])
                [self performSelectorInBackground:@selector(findInstaller) withObject:nil];
            else
                [self finishCheckWithState:MHUpdaterCurrent];
        } else if (state.phase == mh::app::UpdatePhase::Failed) {
            _release = {};
            if (state.failure == mh::app::UpdateFailure::Missing)
                [self finishCheckWithState:MHUpdaterCurrent];
            else
                [self failWithProblem:problemText(state.failure, NO)];
        }
        return;
    }
    if (_state != MHUpdaterDownloading && _state != MHUpdaterVerifying)
        return;
    _received = state.received;
    switch (state.phase) {
    case mh::app::UpdatePhase::Downloading:
        [self setState:MHUpdaterDownloading];
        break;
    case mh::app::UpdatePhase::Verifying:
        [self setState:MHUpdaterVerifying];
        break;
    case mh::app::UpdatePhase::Failed:
        [self failWithProblem:problemText(state.failure, YES)];
        break;
    case mh::app::UpdatePhase::Downloaded:
        if (![self describesUpdate:state.information] || chmod([_package fileSystemRepresentation], kReadableByInstaller) != 0) {
            [self removePackagesExcept:nil];
            [self failWithProblem:NSLocalizedString(@"The file on GitHub does not fit this browser.", nil)];
            break;
        }
        _downloaded = YES;
        [self install];
        break;
    default:
        break;
    }
}

- (BOOL)describesUpdate:(const mh::Vector<mh::u8>&)information
{
    NSData* data = [NSData dataWithBytes:information.data() length:information.size()];
    NSDictionary* description = [NSPropertyListSerialization propertyListFromData:data mutabilityOption:NSPropertyListImmutable format:NULL errorDescription:NULL];
    return [description isKindOfClass:[NSDictionary class]]
        && [[description objectForKey:@"CFBundleIdentifier"] isEqual:[[NSBundle mainBundle] bundleIdentifier]]
        && [[description objectForKey:@"CFBundleShortVersionString"] isEqual:[self version]];
}

- (void)update
{
    if (![self hasUpdate] || !_installable || (_state != MHUpdaterAvailable && _state != MHUpdaterFailed))
        return;
    if (![self preparePackage])
        return;
    _received = 0;
    _downloaded = NO;
    [self beginTask];
    [self setState:MHUpdaterDownloading];
    _host->downloadUpdate(_release, [_package fileSystemRepresentation]);
}

- (BOOL)preparePackage
{
    NSMutableString* name = [NSMutableString string];
    for (const mh::u8 byte : _release.digest)
        [name appendFormat:@"%02x", byte];
    [name appendString:@".ipa"];
    [self removePackagesExcept:name];
    NSFileManager* files = [NSFileManager defaultManager];
    [files createDirectoryAtPath:_directory withIntermediateDirectories:YES attributes:nil error:NULL];
    [_package release];
    _package = [[_directory stringByAppendingPathComponent:name] copy];
    struct stat package;
    const uint64_t kept = stat([_package fileSystemRepresentation], &package) == 0 ? MIN(static_cast<uint64_t>(package.st_size), _release.size) : 0;
    const uint64_t needed = _release.size - kept + _release.size * kUnpackedShare + kSpaceReserve;
    if (hasSpace(_directory, needed))
        return YES;
    [self failWithProblem:[NSString stringWithFormat:NSLocalizedString(@"Not enough space. The update needs %@ of free space.", nil), [MHDownloads textForSize:needed]]];
    return NO;
}

- (void)removePackagesExcept:(NSString*)name
{
    NSFileManager* files = [NSFileManager defaultManager];
    for (NSString* package in [files contentsOfDirectoryAtPath:_directory error:NULL]) {
        if (![package isEqualToString:name])
            [files removeItemAtPath:[_directory stringByAppendingPathComponent:package] error:NULL];
    }
}

- (void)cancel
{
    if (_state != MHUpdaterDownloading && _state != MHUpdaterVerifying)
        return;
    _host->cancelUpdate();
    _downloaded = NO;
    [self setState:MHUpdaterAvailable];
}

- (void)install
{
    if (!_downloaded || ([[UIApplication sharedApplication] respondsToSelector:@selector(applicationState)] && [UIApplication sharedApplication].applicationState != UIApplicationStateActive))
        return;
    _downloaded = NO;
    _waitsForSaving = YES;
    [self setState:MHUpdaterInstalling];
    [self performSelector:@selector(stateWasSaved) withObject:nil afterDelay:kSavingTimeout];
    _host->persistAndReport();
}

- (void)stateWasSaved
{
    if (!_waitsForSaving)
        return;
    _waitsForSaving = NO;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(stateWasSaved) object:nil];
    [_delegate updaterWillInstall:self];
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:[self version] forKey:kInstallingVersionKey];
    [defaults synchronize];
    [self startInstallation];
}

- (void)startInstallation
{
    int channel[2];
    if (pipe(channel) != 0) {
        [self installerFinished:@"pipe"];
        return;
    }
    fcntl(channel[0], F_SETFD, FD_CLOEXEC);
    fcntl(channel[1], F_SETFD, FD_CLOEXEC);
    const char* const arguments[] = { [[[NSBundle mainBundle] executablePath] fileSystemRepresentation], kInstallerMode, kInstallerInstall,
        [_package fileSystemRepresentation], [[[NSBundle mainBundle] bundleIdentifier] UTF8String], nullptr };
    _installer = startInstaller(arguments, channel[1]);
    close(channel[1]);
    if (!_installer) {
        close(channel[0]);
        [self installerFinished:@"spawn"];
        return;
    }
    [self performSelector:@selector(stopInstaller) withObject:nil afterDelay:kInstallationTimeout];
    [self performSelectorInBackground:@selector(readInstaller:) withObject:[NSNumber numberWithInt:channel[0]]];
}

- (void)readInstaller:(NSNumber*)input
{
    NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
    FILE* stream = fdopen([input intValue], "r");
    NSString* problem = @"exit";
    char line[1024];
    while (stream && fgets(line, sizeof(line), stream)) {
        if (!strncmp(line, kInstallerSuccess, strlen(kInstallerSuccess)))
            _exit(0);
        if (!strncmp(line, kInstallerFailure, strlen(kInstallerFailure)))
            problem = [NSString stringWithUTF8String:line];
    }
    if (stream)
        fclose(stream);
    exitStatus(_installer);
    [self performSelectorOnMainThread:@selector(installerFinished:) withObject:problem waitUntilDone:NO];
    [pool release];
}

- (void)stopInstaller
{
    if (_installer)
        kill(_installer, SIGKILL);
}

- (void)installerFinished:(NSString*)problem
{
    NSLog(@"Matterhorn could not install the update: %@", problem);
    _installer = 0;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(stopInstaller) object:nil];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kInstallingVersionKey];
    [_delegate updaterDidNotInstall:self];
    [self failWithProblem:NSLocalizedString(@"The system did not accept the update.", nil)];
}

- (void)beginTask
{
    UIApplication* application = [UIApplication sharedApplication];
    if (_task == UIBackgroundTaskInvalid && [application respondsToSelector:@selector(beginBackgroundTaskWithExpirationHandler:)])
        _task = [application beginBackgroundTaskWithExpirationHandler:^{ [self endTask]; }];
}

- (void)endTask
{
    if (_task == UIBackgroundTaskInvalid)
        return;
    const UIBackgroundTaskIdentifier task = _task;
    _task = UIBackgroundTaskInvalid;
    [[UIApplication sharedApplication] endBackgroundTask:task];
}

@end
