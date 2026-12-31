#pragma once

#include "base/compiler.h"

#include <signal.h>
#include <sys/socket.h>
#include <unistd.h>

namespace mh::fuzz {

inline int g_acceptedDescriptor = -1;

inline void closeServer()
{
    if (g_acceptedDescriptor >= 0)
        close(g_acceptedDescriptor);
    g_acceptedDescriptor = -1;
}

inline void drainServer()
{
    char discarded[4096];
    while (g_acceptedDescriptor >= 0 && recv(g_acceptedDescriptor, discarded, sizeof(discarded), MSG_DONTWAIT) > 0) { }
}

}

extern "C" int connect(int descriptor, const sockaddr*, socklen_t)
{
    int ends[2];
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK, 0, ends) < 0)
        return -1;
    signal(SIGPIPE, SIG_IGN);
    dup2(ends[0], descriptor);
    close(ends[0]);
    mh::fuzz::closeServer();
    mh::fuzz::g_acceptedDescriptor = ends[1];
    return 0;
}
