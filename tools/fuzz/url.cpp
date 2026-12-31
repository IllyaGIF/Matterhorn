#include "fuzz_input.h"

#include "net/cache_policy.h"
#include "net/cookie_jar.h"
#include "net/data_url.h"
#include "net/hsts.h"
#include "net/http_date.h"
#include "net/mime_type.h"
#include "net/public_suffix.h"
#include "net/url.h"

#include <stdlib.h>

using namespace mh;

namespace {

void require(bool condition)
{
    if (!condition)
        abort();
}

}

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    fuzz::Input input(data, size);
    const StringView address = input.takeUntil('\n');
    const StringView relative = input.takeUntil('\n');
    net::Url url;
    if (net::Url::parse(address, nullptr, url)) {
        net::Url again;
        require(net::Url::parse(url.href(), nullptr, again) && again.href() == url.href());
        net::Url resolved;
        net::Url::parse(relative, &url, resolved);
        net::DataUrlResult body;
        net::processDataUrl(url, body);
        fuzz::consume(net::publicSuffix(url.hostname()));
        fuzz::consume(net::registrableDomain(url.hostname()));
    }
    const StringView header = input.takeUntil('\n');
    net::MimeType mime;
    if (net::MimeType::parse(header, mime)) {
        Vector<char> serialized;
        mime.serialize(serialized);
    }
    i64 seconds = 0;
    net::parseHttpDate(header, seconds);
    constexpr i64 now = 1800000000;
    if (!url.isValid())
        return 0;
    net::CookieJar cookies;
    net::HstsStore hsts;
    net::HeaderList headers;
    while (!input.isEmpty()) {
        const StringView line = input.takeUntil('\n');
        cookies.setFromHeader(url, line, {}, now);
        hsts.processHeader(url, line, now);
        const usize colon = line.find(':');
        if (colon != StringView::kNotFound && colon < 100)
            headers.add(line.substring(0, colon), line.substring(colon + 1));
    }
    Vector<char, Pool::Network> output;
    cookies.buildCookieHeader(url, {}, now, output);
    const net::CacheControl control = net::parseCacheControl(headers);
    net::freshnessLifetime(200, headers, control);
    net::currentAge(headers, now, now, now);
    net::hasValidators(headers);
    return 0;
}
