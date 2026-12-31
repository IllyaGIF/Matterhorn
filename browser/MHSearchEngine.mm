#import "MHSearchEngine.h"

namespace {

NSString* const kSelectedEngineKey = @"MatterhornSearchEngine";

}

@interface MHSearchEngine ()

- (id)initWithIdentifier:(NSString*)identifier name:(NSString*)name addressPrefix:(NSString*)addressPrefix;

@end

@implementation MHSearchEngine

@synthesize identifier = _identifier;
@synthesize name = _name;

+ (NSArray*)availableEngines
{
    static NSArray* engines;
    if (!engines) {
        engines = [[NSArray alloc] initWithObjects:
            [[[self alloc] initWithIdentifier:@"duckduckgo" name:@"DuckDuckGo" addressPrefix:@"https://html.duckduckgo.com/html/?q="] autorelease],
            [[[self alloc] initWithIdentifier:@"google" name:@"Google" addressPrefix:@"https://www.google.com/search?q="] autorelease],
            [[[self alloc] initWithIdentifier:@"yandex" name:@"Яндекс" addressPrefix:@"https://yandex.ru/search/?text="] autorelease],
            [[[self alloc] initWithIdentifier:@"bing" name:@"Bing" addressPrefix:@"https://www.bing.com/search?q="] autorelease], nil];
    }
    return engines;
}

+ (MHSearchEngine*)selectedEngine
{
    NSString* identifier = [[NSUserDefaults standardUserDefaults] stringForKey:kSelectedEngineKey];
    for (MHSearchEngine* engine in [self availableEngines]) {
        if ([engine.identifier isEqualToString:identifier])
            return engine;
    }
    return [[self availableEngines] objectAtIndex:0];
}

+ (void)selectEngine:(MHSearchEngine*)engine
{
    [[NSUserDefaults standardUserDefaults] setObject:engine.identifier forKey:kSelectedEngineKey];
}

+ (BOOL)isAddress:(NSString*)input
{
    if ([input rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound)
        return [input rangeOfString:@"://"].location != NSNotFound;
    return [input rangeOfString:@"."].location != NSNotFound || [input rangeOfString:@":"].location != NSNotFound || [input hasPrefix:@"localhost"];
}

- (id)initWithIdentifier:(NSString*)identifier name:(NSString*)name addressPrefix:(NSString*)addressPrefix
{
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _name = [name copy];
        _addressPrefix = [addressPrefix copy];
    }
    return self;
}

- (void)dealloc
{
    [_identifier release];
    [_name release];
    [_addressPrefix release];
    [super dealloc];
}

- (NSString*)addressForQuery:(NSString*)query
{
    CFStringRef escaped = CFURLCreateStringByAddingPercentEscapes(kCFAllocatorDefault, (CFStringRef)query, NULL, CFSTR("!*'();:@&=+$,/?#[]"), kCFStringEncodingUTF8);
    if (!escaped)
        return nil;
    NSString* address = [_addressPrefix stringByAppendingString:(NSString*)escaped];
    CFRelease(escaped);
    return address;
}

@end
