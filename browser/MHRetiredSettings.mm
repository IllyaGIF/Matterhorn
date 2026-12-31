#import "MHRetiredSettings.h"

#import <Security/Security.h>

namespace {

NSString* const kErasedPreference = @"MatterhornRetiredSettingsErased";
NSString* const kRetiredService = @"Matterhorn Microsoft Translator";
NSString* const kRetiredPreferencePrefix = @"MatterhornTranslation";

}

@implementation MHRetiredSettings

+ (void)eraseOnce
{
    NSUserDefaults* preferences = [NSUserDefaults standardUserDefaults];
    if ([preferences boolForKey:kErasedPreference])
        return;
    for (NSString* name in [[preferences dictionaryRepresentation] allKeys]) {
        if ([name hasPrefix:kRetiredPreferencePrefix])
            [preferences removeObjectForKey:name];
    }
    NSDictionary* item = [NSDictionary dictionaryWithObjectsAndKeys:
        (id)kSecClassGenericPassword, (id)kSecClass,
        kRetiredService, (id)kSecAttrService,
        nil];
    const OSStatus status = SecItemDelete((CFDictionaryRef)item);
    if (status == errSecSuccess || status == errSecItemNotFound)
        [preferences setBool:YES forKey:kErasedPreference];
}

@end
