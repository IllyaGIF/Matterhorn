#include "fake_server.h"
#include "fuzz_input.h"

#include "net/connection_pool.h"

using namespace mh;

namespace {

class Client final : public net::Http2StreamClient {
public:
    void onStreamBodySent(usize) override {}
    void onStreamResponseStart(u16) override {}
    void onStreamHeader(StringView name, StringView value) override
    {
        fuzz::consume(name);
        fuzz::consume(value);
    }
    void onStreamHeadersComplete() override {}
    void onStreamData(const u8* data, usize length) override { fuzz::consume(data, length); }
    void onStreamClosed(net::StreamEnd) override {}
};

class Observer final : public net::Http2SessionObserver {
public:
    void onSessionStateChanged(net::HttpConnection&) override {}
};

}

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    static net::EventLoop loop;
    static const bool initialized = loop.initialize();
    static u8 readBuffer[net::ConnectionPool::kSessionReadBufferSize];
    if (!initialized || size > (128u << 10))
        return 0;
    fuzz::Input input(data, size);
    const u8 mode = input.byte();
    sockaddr_in name {};
    name.sin_family = AF_INET;
    platform::SocketAddress address;
    platform::SocketAddress::fromSockaddr(reinterpret_cast<const sockaddr*>(&name), sizeof(name), address);
    Observer observer;
    Client clients[3];
    net::HttpConnection* connection = net::HttpConnection::create(StringView("https://a", 9));
    if (connection->socket().beginConnect(address) == 0 && connection->startHttp2(loop, observer, readBuffer, sizeof(readBuffer))) {
        const net::Http2Header headers[] = {
            { StringView(":method", 7), StringView("GET", 3) },
            { StringView(":scheme", 7), StringView("https", 5) },
            { StringView(":authority", 10), StringView("a", 1) },
            { StringView(":path", 5), StringView("/", 1) },
        };
        i32 streams[3];
        for (u32 index = 0; index < 3; ++index)
            streams[index] = connection->http2()->submit(headers, 4, clients[index]);
        constexpr char settings[] = "\0\0\0\4\0\0\0\0\0";
        if (mode & 1)
            send(fuzz::g_acceptedDescriptor, settings, 9, 0);
        const usize step = mode & 2 ? 1 + input.byte() * 8u : size;
        while (!input.isEmpty() && !connection->http2()->isClosed()) {
            const StringView chunk = input.take(step);
            send(fuzz::g_acceptedDescriptor, chunk.data(), chunk.length(), 0);
            loop.runOnce(0);
            loop.runOnce(0);
            fuzz::drainServer();
            if (mode & 4 && streams[1] > 0) {
                connection->http2()->cancel(streams[1]);
                streams[1] = 0;
            }
        }
        fuzz::closeServer();
        loop.runOnce(0);
    }
    net::HttpConnection::destroy(connection);
    loop.runOnce(0);
    return 0;
}
