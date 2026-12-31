#import "MHLanguage.h"

#import <objc/runtime.h>

namespace {

NSString* const kLanguageKey = @"MatterhornInterfaceLanguage";
NSBundle* chosenBundle;

void loadChosenBundle()
{
    [chosenBundle release];
    NSString* path = [[NSBundle mainBundle] pathForResource:[MHLanguage chosenLanguage].code ofType:@"lproj"];
    chosenBundle = path && [MHLanguage chosenLanguage] ? [[NSBundle alloc] initWithPath:path] : nil;
}

}

@interface MHInterfaceBundle : NSBundle

@end

@implementation MHInterfaceBundle

- (NSString*)localizedStringForKey:(NSString*)key value:(NSString*)value table:(NSString*)table
{
    return chosenBundle ? [chosenBundle localizedStringForKey:key value:value table:table] : [super localizedStringForKey:key value:value table:table];
}

@end

@interface MHLanguage ()

- (id)initWithCode:(NSString*)code name:(NSString*)name;

@end

@implementation MHLanguage

@synthesize code = _code;
@synthesize name = _name;

+ (void)install
{
    object_setClass([NSBundle mainBundle], [MHInterfaceBundle class]);
    loadChosenBundle();
}

+ (NSArray*)availableLanguages
{
    static NSArray* languages;
    if (!languages) {
        languages = [[NSArray alloc] initWithObjects:
            [[[self alloc] initWithCode:@"ru" name:@"Русский"] autorelease],
            [[[self alloc] initWithCode:@"uk" name:@"Українська"] autorelease],
            [[[self alloc] initWithCode:@"en" name:@"English"] autorelease], nil];
    }
    return languages;
}

+ (MHLanguage*)chosenLanguage
{
    NSString* code = [[NSUserDefaults standardUserDefaults] stringForKey:kLanguageKey];
    for (MHLanguage* language in [self availableLanguages]) {
        if ([language.code isEqualToString:code])
            return language;
    }
    return nil;
}

+ (void)chooseLanguage:(MHLanguage*)language
{
    if (language)
        [[NSUserDefaults standardUserDefaults] setObject:language.code forKey:kLanguageKey];
    else
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:kLanguageKey];
    loadChosenBundle();
}

- (id)initWithCode:(NSString*)code name:(NSString*)name
{
    self = [super init];
    if (self) {
        _code = [code copy];
        _name = [name copy];
    }
    return self;
}

- (void)dealloc
{
    [_code release];
    [_name release];
    [super dealloc];
}

@end
