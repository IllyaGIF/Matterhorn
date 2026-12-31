#pragma once

#include "base/string_view.h"
#include "base/vector.h"

namespace mh::app {

struct Release {
    static constexpr usize kDigestLength = 32;

    Vector<char> version;
    Vector<char> address;
    u64 size { 0 };
    u8 digest[kDigestLength] {};

    Release clone() const;
};

struct ReleaseSource {
    StringView feed;
    StringView packages;
};

bool isVersion(StringView text);
int compareVersions(StringView left, StringView right);
bool parseDigest(StringView text, u8 (&digest)[Release::kDigestLength]);
bool readRelease(StringView feed, StringView packages, Release& release);

}
