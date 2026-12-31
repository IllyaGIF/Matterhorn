#import "MHSite.h"

#include "host_blocker.h"
#include "net/url.h"

namespace mh::browser {

NSString* siteOfAddress(NSString* address)
{
    net::Url url;
    if (!address || !net::Url::parse(StringView::fromCString([address UTF8String]), nullptr, url) || url.hostname().isEmpty())
        return nil;
    const StringView site = app::HostBlocker::siteOf(url.hostname());
    return [[[NSString alloc] initWithBytes:site.data() length:site.length() encoding:NSUTF8StringEncoding] autorelease];
}

}
