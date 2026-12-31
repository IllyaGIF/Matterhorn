#include "net/root_store.h"

#include "test_root.inc"

namespace mh::net {

RootRange rootsWithSubjectHash(u32)
{
    return { 0, kRootCertificateCount };
}

}
