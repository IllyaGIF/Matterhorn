#import "MHPreferences.h"

#import <UIKit/UIKit.h>

namespace {

constexpr NSInteger kNormalZoom = 100;
constexpr NSInteger kNarrowScreenZoom = 90;
constexpr CGFloat kNarrowestDesignedWidth = 360;
constexpr NSInteger kZoomLevels[] = { 80, 90, 100, 120, 140, 170 };
NSString* const kPageZoomKey = @"MatterhornPageZoom";
NSString* const kHomeAddressKey = @"MatterhornHomeAddress";
NSString* const kPopupsBlockedKey = @"MatterhornPopupsBlocked";
NSString* const kImagesDisabledKey = @"MatterhornImagesDisabled";
NSString* const kScriptsDisabledKey = @"MatterhornScriptsDisabled";

NSInteger defaultZoom()
{
    const CGSize screen = [UIScreen mainScreen].bounds.size;
    return MIN(screen.width, screen.height) < kNarrowestDesignedWidth ? kNarrowScreenZoom : kNormalZoom;
}

}

@implementation MHPreferences

+ (NSArray*)zoomLevels
{
    NSMutableArray* levels = [NSMutableArray array];
    for (NSInteger level : kZoomLevels)
        [levels addObject:[NSNumber numberWithInteger:level]];
    return levels;
}

+ (NSInteger)pageZoom
{
    const NSInteger saved = [[NSUserDefaults standardUserDefaults] integerForKey:kPageZoomKey];
    for (NSInteger level : kZoomLevels) {
        if (level == saved)
            return level;
    }
    return defaultZoom();
}

+ (void)setPageZoom:(NSInteger)percent
{
    [[NSUserDefaults standardUserDefaults] setInteger:percent forKey:kPageZoomKey];
}

+ (NSString*)homeAddress
{
    NSString* address = [[NSUserDefaults standardUserDefaults] stringForKey:kHomeAddressKey];
    return [address length] ? address : nil;
}

+ (void)setHomeAddress:(NSString*)address
{
    if (address)
        [[NSUserDefaults standardUserDefaults] setObject:address forKey:kHomeAddressKey];
    else
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:kHomeAddressKey];
}

+ (mh::page::Preferences)pagePreferences
{
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    mh::page::Preferences preferences;
    preferences.loadsImages = ![defaults boolForKey:kImagesDisabledKey];
    preferences.runsScripts = ![defaults boolForKey:kScriptsDisabledKey];
    preferences.blocksPopups = [defaults boolForKey:kPopupsBlockedKey];
    return preferences;
}

+ (void)setPagePreferences:(const mh::page::Preferences&)preferences
{
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:!preferences.loadsImages forKey:kImagesDisabledKey];
    [defaults setBool:!preferences.runsScripts forKey:kScriptsDisabledKey];
    [defaults setBool:preferences.blocksPopups forKey:kPopupsBlockedKey];
}

@end
