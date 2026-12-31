#pragma once

#include "release.h"

namespace mh::app {

bool packageHasDigest(const char* path, const u8 (&digest)[Release::kDigestLength]);
bool readPackageInformation(const char* path, Vector<u8>& information);

}
