#import "MHDesktopSites.h"

#import "MHSite.h"
#import "MHTab.h"

using namespace mh::browser;

namespace {

NSString* const kDesktopByDefaultKey = @"MatterhornDesktopByDefault";
NSString* const kDesktopSitesKey = @"MatterhornDesktopSites";

void appendChoices(NSDictionary* source, mh::app::DesktopSites::Choices& choices)
{
    for (NSString* site in source) {
        const mh::StringView name = mh::StringView::fromCString([site UTF8String]);
        mh::app::DesktopSites::Choice choice;
        choice.site.append(name.data(), name.length());
        choice.desktop = [[source objectForKey:site] boolValue];
        choices.sites.push(mh::move(choice));
    }
}

}

@interface MHDesktopSites ()

- (void)adoptTabs:(NSArray*)tabs;
- (void)saveChoices;
- (void)applyChoices;

@end

@implementation MHDesktopSites

@synthesize byDefault = _byDefault;

- (id)initWithHost:(mh::app::EngineHost*)host earlierTabs:(NSArray*)tabs
{
    self = [super init];
    if (!self)
        return nil;
    _host = host;
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    _byDefault = [defaults boolForKey:kDesktopByDefaultKey];
    _choices = [[NSMutableDictionary alloc] init];
    _confidentialChoices = [[NSMutableDictionary alloc] init];
    NSDictionary* saved = [defaults dictionaryForKey:kDesktopSitesKey];
    for (id site in saved) {
        id desktop = [saved objectForKey:site];
        if ([site isKindOfClass:[NSString class]] && [desktop isKindOfClass:[NSNumber class]])
            [_choices setObject:desktop forKey:site];
    }
    [self adoptTabs:tabs];
    [self applyChoices];
    return self;
}

- (void)dealloc
{
    [_choices release];
    [_confidentialChoices release];
    [super dealloc];
}

- (void)adoptTabs:(NSArray*)tabs
{
    const NSUInteger known = [_choices count];
    for (MHTab* tab in tabs) {
        NSString* site = tab.desktop ? siteOfAddress([tab currentEntry].address) : nil;
        if (site && ![_choices objectForKey:site])
            [_choices setObject:[NSNumber numberWithBool:YES] forKey:site];
    }
    if ([_choices count] == known)
        return;
    [self saveChoices];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)saveChoices
{
    [[NSUserDefaults standardUserDefaults] setObject:_choices forKey:kDesktopSitesKey];
}

- (void)applyChoices
{
    mh::app::DesktopSites::Choices ordinary;
    mh::app::DesktopSites::Choices confidential;
    ordinary.byDefault = _byDefault;
    confidential.byDefault = _byDefault;
    appendChoices(_choices, ordinary);
    appendChoices(_confidentialChoices, confidential);
    appendChoices(_choices, confidential);
    _host->desktopSites().set(mh::move(ordinary), mh::move(confidential));
}

- (void)setByDefault:(BOOL)byDefault
{
    _byDefault = byDefault;
    [[NSUserDefaults standardUserDefaults] setBool:byDefault forKey:kDesktopByDefaultKey];
    [self applyChoices];
}

- (BOOL)wantsDesktopOnAddress:(NSString*)address confidential:(BOOL)confidential
{
    NSString* site = siteOfAddress(address);
    NSNumber* choice = site && confidential ? [_confidentialChoices objectForKey:site] : nil;
    if (!choice && site)
        choice = [_choices objectForKey:site];
    return choice ? [choice boolValue] : _byDefault;
}

- (void)setDesktop:(BOOL)desktop onAddress:(NSString*)address confidential:(BOOL)confidential
{
    NSString* site = siteOfAddress(address);
    if (!site)
        return;
    [confidential ? _confidentialChoices : _choices setObject:[NSNumber numberWithBool:desktop] forKey:site];
    if (!confidential)
        [self saveChoices];
    [self applyChoices];
}

- (void)forgetConfidentialChoices
{
    if (![_confidentialChoices count])
        return;
    [_confidentialChoices removeAllObjects];
    [self applyChoices];
}

@end
