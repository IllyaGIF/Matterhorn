#import "MHAppIcon.h"

#import "MHAppearance.h"

#import <objc/message.h>

#include <dlfcn.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <stdio.h>
#include <unistd.h>

@interface UIApplication (AlternateIcons)

- (BOOL)supportsAlternateIcons;
- (NSString*)alternateIconName;
- (void)setAlternateIconName:(NSString*)name completionHandler:(void (^)(NSError* error))completion;

@end

namespace {

using HomeScreenPort = mach_port_t (*)();
using IconReload = kern_return_t (*)(mach_port_t port, const char* identifier);

const char* const kHomeScreenServices = "/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices";
NSString* const kLightIconName = @"Light";
NSString* const kDarkIconName = @"Dark";
NSString* const kStagedSuffix = @".staged";
NSString* const kLightIconShownKey = @"MatterhornLightIconShown";

NSString* pathInBundle(NSString* name)
{
    return [[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:name];
}

bool writeWhole(NSData* data, const char* path)
{
    const int file = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (file < 0)
        return false;
    const ssize_t length = static_cast<ssize_t>([data length]);
    const bool written = write(file, [data bytes], length) == length && !fsync(file);
    return !close(file) && written;
}

NSString* stagedPath(NSString* name)
{
    return pathInBundle([name stringByAppendingString:kStagedSuffix]);
}

void discardStagedFiles(NSArray* names)
{
    for (NSString* name in names)
        unlink([stagedPath(name) fileSystemRepresentation]);
}

bool replaceFiles(NSDictionary* files)
{
    NSArray* names = [files allKeys];
    for (NSString* name in names) {
        if (!writeWhole([files objectForKey:name], [stagedPath(name) fileSystemRepresentation])) {
            discardStagedFiles(names);
            return false;
        }
    }
    for (NSString* name in names) {
        if (rename([stagedPath(name) fileSystemRepresentation], [pathInBundle(name) fileSystemRepresentation])) {
            discardStagedFiles(names);
            return false;
        }
    }
    return true;
}

bool keepDarkFiles(NSArray* names)
{
    NSMutableDictionary* files = [NSMutableDictionary dictionary];
    for (NSString* name in names) {
        NSString* kept = [kDarkIconName stringByAppendingString:name];
        if (!access([pathInBundle(kept) fileSystemRepresentation], F_OK))
            continue;
        NSData* data = [NSData dataWithContentsOfFile:pathInBundle(name)];
        if (![data length])
            return false;
        [files setObject:data forKey:kept];
    }
    return replaceFiles(files);
}

bool showFiles(NSArray* names, NSString* prefix, bool& changed)
{
    NSMutableDictionary* files = [NSMutableDictionary dictionary];
    for (NSString* name in names) {
        NSData* wanted = [NSData dataWithContentsOfFile:pathInBundle([prefix stringByAppendingString:name])];
        if (![wanted length])
            return false;
        if (![wanted isEqualToData:[NSData dataWithContentsOfFile:pathInBundle(name)]])
            [files setObject:wanted forKey:name];
    }
    changed = changed || [files count];
    return replaceFiles(files);
}

void forgetCachedIcon(NSString* identifier)
{
    Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
    const SEL shared = NSSelectorFromString(@"defaultWorkspace");
    const SEL invalidate = NSSelectorFromString(@"invalidateIconCache:");
    if (![workspaceClass respondsToSelector:shared])
        return;
    id workspace = reinterpret_cast<id (*)(id, SEL)>(objc_msgSend)(workspaceClass, shared);
    if ([workspace respondsToSelector:invalidate])
        reinterpret_cast<void (*)(id, SEL, id)>(objc_msgSend)(workspace, invalidate, identifier);
}

void followWithFiles(bool light)
{
    if (access([[[NSBundle mainBundle] bundlePath] fileSystemRepresentation], W_OK))
        return;
    void* services = dlopen(kHomeScreenServices, RTLD_LAZY);
    if (!services)
        return;
    const HomeScreenPort homeScreenPort = reinterpret_cast<HomeScreenPort>(dlsym(services, "SBSSpringBoardServerPort"));
    IconReload reload = reinterpret_cast<IconReload>(dlsym(services, "SBReloadIconForIdentifier"));
    if (!reload)
        reload = reinterpret_cast<IconReload>(dlsym(services, "SBReloadIconForDisplayIdentifier"));
    if (!homeScreenPort || !reload)
        return;
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    NSArray* names = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleIconFiles"];
    bool changed = [defaults boolForKey:kLightIconShownKey] != light;
    if (!keepDarkFiles(names) || !showFiles(names, light ? kLightIconName : kDarkIconName, changed) || !changed)
        return;
    NSString* identifier = [[NSBundle mainBundle] bundleIdentifier];
    forgetCachedIcon(identifier);
    if (reload(homeScreenPort(), [identifier UTF8String]) != KERN_SUCCESS)
        return;
    [defaults setBool:light forKey:kLightIconShownKey];
    [defaults synchronize];
}

void followWithSystem(UIApplication* application, bool light)
{
    NSString* name = light ? kLightIconName : nil;
    NSString* shown = [application alternateIconName];
    if (shown != name && ![shown isEqualToString:name])
        [application setAlternateIconName:name completionHandler:nil];
}

dispatch_queue_t iconQueue()
{
    static dispatch_queue_t queue = dispatch_queue_create("matterhorn.app.icon", nullptr);
    return queue;
}

}

@implementation MHAppIcon

+ (void)followAppearance
{
    UIApplication* application = [UIApplication sharedApplication];
    const bool light = mh::browser::lightAppearance();
    if ([application respondsToSelector:@selector(supportsAlternateIcons)]) {
        if ([application supportsAlternateIcons])
            followWithSystem(application, light);
        return;
    }
    dispatch_async(iconQueue(), ^{
        NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
        followWithFiles(light);
        [pool drain];
    });
}

@end
