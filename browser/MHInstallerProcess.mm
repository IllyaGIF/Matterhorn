#import "MHInstallerProcess.h"

#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

namespace {

constexpr int kUsageStatus = 64;
constexpr int kUnavailableStatus = 69;
constexpr int kFailureStatus = 1;
constexpr useconds_t kExitPollInterval = 50000;
constexpr int kExitPolls = 400;
constexpr useconds_t kLaunchInterval = 500000;
constexpr int kLaunchAttempts = 20;
constexpr pid_t kAdoptingProcess = 1;

using StatusCallback = void (*)(CFDictionaryRef, void*);
using InstallFunction = int (*)(CFStringRef, CFDictionaryRef, StatusCallback, void*);
using LaunchFunction = int (*)(CFStringRef, Boolean);

template <typename Function>
Function privateFunction(const char* framework, const char* name)
{
    char path[256];
    snprintf(path, sizeof(path), "/System/Library/PrivateFrameworks/%s.framework/%s", framework, framework);
    void* const library = dlopen(path, RTLD_LAZY);
    return library ? reinterpret_cast<Function>(dlsym(library, name)) : nullptr;
}

InstallFunction daemonInstall()
{
    return privateFunction<InstallFunction>("MobileInstallation", "MobileInstallationInstall");
}

id workspaceResponding(SEL selector)
{
    Class workspaces = NSClassFromString(@"LSApplicationWorkspace");
    if (!workspaces) {
        dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_LAZY);
        workspaces = NSClassFromString(@"LSApplicationWorkspace");
    }
    SEL const shared = @selector(defaultWorkspace);
    if (![workspaces respondsToSelector:shared])
        return nil;
    id workspace = reinterpret_cast<id (*)(id, SEL)>(objc_msgSend)(workspaces, shared);
    return [workspace respondsToSelector:selector] ? workspace : nil;
}

void report(const char* event, const char* detail)
{
    printf("%s %s\n", event, detail);
    fflush(stdout);
}

NSString* singleLine(NSString* text)
{
    return [[text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] componentsJoinedByString:@" "];
}

void daemonStatusChanged(CFDictionaryRef dictionary, void* context)
{
    NSDictionary* const status = (NSDictionary*)dictionary;
    NSMutableString* const problem = static_cast<NSMutableString*>(context);
    if (NSString* const error = [status objectForKey:@"Error"])
        [problem setString:[NSString stringWithFormat:@"%@ %@", error, [status objectForKey:@"ErrorDescription"]]];
}

bool installThroughWorkspace(id workspace, NSString* package, NSString* identifier, NSMutableString* problem)
{
    using Install = BOOL (*)(id, SEL, NSURL*, NSDictionary*, NSError**);
    NSURL* const url = [NSURL fileURLWithPath:package];
    NSDictionary* const options = [NSDictionary dictionaryWithObject:identifier forKey:@"CFBundleIdentifier"];
    NSError* error = nil;
    const BOOL installed = reinterpret_cast<Install>(objc_msgSend)(workspace, @selector(installApplication:withOptions:error:), url, options, &error);
    if (!installed)
        [problem setString:error ? [error description] : @"workspace"];
    return installed;
}

id installingWorkspace()
{
    return workspaceResponding(@selector(installApplication:withOptions:error:));
}

bool installThroughDaemon(InstallFunction function, NSString* package, NSMutableString* problem)
{
    NSDictionary* const options = [NSDictionary dictionaryWithObject:@"User" forKey:@"ApplicationType"];
    [problem setString:@""];
    const int status = function((CFStringRef)package, (CFDictionaryRef)options, &daemonStatusChanged, problem);
    if (status != 0 && ![problem length])
        [problem setString:[NSString stringWithFormat:@"status %d", status]];
    return status == 0;
}

bool installPackage(NSString* package, NSString* identifier, NSMutableString* problem)
{
    id const workspace = installingWorkspace();
    if (workspace && installThroughWorkspace(workspace, package, identifier, problem))
        return true;
    const InstallFunction function = daemonInstall();
    return function && installThroughDaemon(function, package, problem);
}

bool launch(NSString* identifier)
{
    using Open = BOOL (*)(id, SEL, NSString*);
    const LaunchFunction function = privateFunction<LaunchFunction>("SpringBoardServices", "SBSLaunchApplicationWithIdentifier");
    if (function && function((CFStringRef)identifier, false) == 0)
        return true;
    const SEL open = @selector(openApplicationWithBundleID:);
    id const workspace = workspaceResponding(open);
    return workspace && reinterpret_cast<Open>(objc_msgSend)(workspace, open, identifier);
}

void relaunch(NSString* identifier)
{
    for (int poll = 0; poll < kExitPolls && getppid() != kAdoptingProcess; ++poll)
        usleep(kExitPollInterval);
    if (getppid() != kAdoptingProcess)
        return;
    for (int attempt = 0; attempt < kLaunchAttempts && !launch(identifier); ++attempt)
        usleep(kLaunchInterval);
}

int install(NSString* package, NSString* identifier)
{
    signal(SIGPIPE, SIG_IGN);
    signal(SIGHUP, SIG_IGN);
    setsid();
    NSMutableString* const problem = [NSMutableString string];
    if (!installPackage(package, identifier, problem)) {
        report(kInstallerFailure, [singleLine(problem) UTF8String]);
        return kFailureStatus;
    }
    report(kInstallerSuccess, [identifier UTF8String]);
    relaunch(identifier);
    return 0;
}

bool isAvailable()
{
    return installingWorkspace() || daemonInstall();
}

}

@implementation MHInstallerProcess

+ (BOOL)isRequestedByArguments:(char**)arguments count:(int)count
{
    return count > 1 && !strcmp(arguments[1], kInstallerMode);
}

+ (int)runWithArguments:(char**)arguments count:(int)count
{
    NSAutoreleasePool* const pool = [[NSAutoreleasePool alloc] init];
    int status = kUsageStatus;
    if (count == 3 && !strcmp(arguments[2], kInstallerCheck))
        status = isAvailable() ? 0 : kUnavailableStatus;
    else if (count == 5 && !strcmp(arguments[2], kInstallerInstall))
        status = install([NSString stringWithUTF8String:arguments[3]], [NSString stringWithUTF8String:arguments[4]]);
    [pool release];
    return status;
}

@end
