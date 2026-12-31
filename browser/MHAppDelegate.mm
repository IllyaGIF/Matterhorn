#import "MHAppDelegate.h"

#import "MHAppIcon.h"
#import "MHAppearance.h"
#import "MHMinimalBrowserController.h"
#import "MHRetiredSettings.h"
#import "MHRunningMark.h"

namespace {

NSString* const kBrowserScheme = @"matterhorn";

NSString* addressFromURL(NSURL* url)
{
    if ([[url scheme] caseInsensitiveCompare:kBrowserScheme] != NSOrderedSame)
        return [url absoluteString];
    NSString* address = [[url absoluteString] substringFromIndex:[kBrowserScheme length] + 1];
    return [address hasPrefix:@"//"] ? [address substringFromIndex:2] : address;
}

}

@implementation MHAppDelegate

- (BOOL)application:(UIApplication*)application didFinishLaunchingWithOptions:(NSDictionary*)options
{
    _window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    _window.backgroundColor = mh::browser::baseColor();
    _browser = [[MHMinimalBrowserController alloc] init];
    [MHRetiredSettings eraseOnce];
    if ([options objectForKey:UIApplicationLaunchOptionsURLKey] || [options objectForKey:UIApplicationLaunchOptionsLocalNotificationKey])
        [_browser skipWelcome];
    _window.rootViewController = _browser;
    [_window makeKeyAndVisible];
    UILocalNotification* notification = [options objectForKey:UIApplicationLaunchOptionsLocalNotificationKey];
    if (notification)
        [_browser openLocalNotification:notification];
    return YES;
}

#if __IPHONE_OS_VERSION_MIN_REQUIRED < 40000
- (void)applicationDidFinishLaunching:(UIApplication*)application
{
    [self application:application didFinishLaunchingWithOptions:nil];
}

- (BOOL)application:(UIApplication*)application handleOpenURL:(NSURL*)url
{
    [_browser openAddressInNewTab:addressFromURL(url)];
    return YES;
}
#endif

- (void)application:(UIApplication*)application didReceiveLocalNotification:(UILocalNotification*)notification
{
    if (application.applicationState != UIApplicationStateActive)
        [_browser openLocalNotification:notification];
}

- (BOOL)application:(UIApplication*)application openURL:(NSURL*)url sourceApplication:(NSString*)sourceApplication annotation:(id)annotation
{
    [_browser openAddressInNewTab:addressFromURL(url)];
    return YES;
}

- (void)applicationDidBecomeActive:(UIApplication*)application
{
    [MHAppIcon followAppearance];
}

- (void)applicationWillTerminate:(UIApplication*)application
{
    [MHRunningMark remove];
    [_browser persist];
    [_browser shutdown];
}

- (void)dealloc
{
    [_browser release];
    [_window release];
    [super dealloc];
}

@end
