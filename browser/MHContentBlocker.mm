#import "MHContentBlocker.h"

#import "MHSite.h"

using namespace mh::browser;

namespace {

NSString* const kDisabledKey = @"MatterhornAdBlockingDisabled";
NSString* const kAllowedSitesKey = @"MatterhornAdBlockingAllowedSites";

}

@interface MHContentBlocker ()

- (void)applyAllowedSites;

@end

@implementation MHContentBlocker

@synthesize enabled = _enabled;

- (id)initWithPath:(NSString*)path
{
    self = [super init];
    if (!self)
        return nil;
    _hosts = mh::constructAt<mh::app::HostBlocker>(mh::memory::allocate(mh::Pool::Base, sizeof(mh::app::HostBlocker)));
    if (!path || !_hosts->open([path fileSystemRepresentation])) {
        NSLog(@"Matterhorn could not open the list of blocked hosts");
        [self release];
        return nil;
    }
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    _enabled = ![defaults boolForKey:kDisabledKey];
    _hosts->setEnabled(_enabled);
    _allowedSites = [[NSMutableArray alloc] init];
    for (id site in [defaults arrayForKey:kAllowedSitesKey]) {
        if ([site isKindOfClass:[NSString class]])
            [_allowedSites addObject:site];
    }
    [self applyAllowedSites];
    return self;
}

- (void)dealloc
{
    if (_hosts) {
        mh::destroyAt(_hosts);
        mh::memory::deallocate(mh::Pool::Base, _hosts, sizeof(mh::app::HostBlocker));
    }
    [_allowedSites release];
    [super dealloc];
}

- (mh::net::RequestFilter*)requestFilter
{
    return _hosts;
}

- (void)applyAllowedSites
{
    mh::Vector<mh::Vector<char>> sites;
    for (NSString* site in _allowedSites) {
        const mh::StringView text = mh::StringView::fromCString([site UTF8String]);
        mh::Vector<char> host;
        host.append(text.data(), text.length());
        sites.push(mh::move(host));
    }
    _hosts->setAllowedSites(sites);
}

- (void)setEnabled:(BOOL)enabled
{
    _enabled = enabled;
    _hosts->setEnabled(enabled);
    [[NSUserDefaults standardUserDefaults] setBool:!enabled forKey:kDisabledKey];
}

- (BOOL)blocksOnAddress:(NSString*)address
{
    NSString* site = siteOfAddress(address);
    return _enabled && site && ![_allowedSites containsObject:site];
}

- (void)setBlocks:(BOOL)blocks onAddress:(NSString*)address
{
    NSString* site = siteOfAddress(address);
    if (!site)
        return;
    [_allowedSites removeObject:site];
    if (!blocks)
        [_allowedSites addObject:site];
    [self applyAllowedSites];
    [[NSUserDefaults standardUserDefaults] setObject:_allowedSites forKey:kAllowedSitesKey];
}

@end
