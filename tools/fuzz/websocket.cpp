#include "fake_server.h"
#include "fuzz_input.h"

#include "net/connection_pool.h"
#include "net/websocket.h"

#include <mbedtls/sha1.h>
#include <stdio.h>

using namespace mh;

namespace {

class Delegate final : public net::WebSocketDelegate {
public:
    void onWebSocketOpen(StringView, StringView) override {}
    void onWebSocketMessage(const u8* data, usize length, bool isBinary) override
    {
        fuzz::consume(data, length);
        if (echoes && client)
            client->send(data, length < 200 ? length : 200, isBinary);
        if (closes && client)
            client->close(1000, StringView("bye", 3));
    }
    void onWebSocketError() override {}
    void onWebSocketClose(u16, StringView reason, bool) override
    {
        fuzz::consume(reason);
        closed = true;
    }

    net::WebSocketClient* client { nullptr };
    bool echoes { false };
    bool closes { false };
    bool closed { false };
};

usize encodeBase64(const u8* bytes, usize length, char* output)
{
    constexpr char alphabet[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    usize written = 0;
    for (usize index = 0; index < length; index += 3) {
        const usize available = length - index;
        const u32 group = bytes[index] << 16 | (available > 1 ? bytes[index + 1] << 8 : 0) | (available > 2 ? bytes[index + 2] : 0);
        output[written++] = alphabet[group >> 18];
        output[written++] = alphabet[group >> 12 & 63];
        output[written++] = available > 1 ? alphabet[group >> 6 & 63] : '=';
        output[written++] = available > 2 ? alphabet[group & 63] : '=';
    }
    return written;
}

void answerUpgrade()
{
    char request[2048];
    const ssize_t length = recv(fuzz::g_acceptedDescriptor, request, sizeof(request) - 1, MSG_DONTWAIT);
    if (length <= 0)
        return;
    request[length] = 0;
    const char* found = strstr(request, "Sec-WebSocket-Key: ");
    if (!found)
        return;
    char accepted[80];
    memcpy(accepted, found + 19, 24);
    memcpy(accepted + 24, "258EAFA5-E914-47DA-95CA-C5AB0DC85B11", 36);
    u8 digest[20];
    mbedtls_sha1(reinterpret_cast<const u8*>(accepted), 60, digest);
    char encoded[40];
    const usize encodedLength = encodeBase64(digest, sizeof(digest), encoded);
    char response[256];
    const int written = snprintf(response, sizeof(response), "HTTP/1.1 101 OK\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %.*s\r\n\r\n",
        static_cast<int>(encodedLength), encoded);
    send(fuzz::g_acceptedDescriptor, response, static_cast<size_t>(written), 0);
}

}

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    if (size > (128u << 10))
        return 0;
    static net::EventLoop loop;
    static net::Resolver resolver;
    static net::TlsClientConfig tls;
    static const bool initialized = loop.initialize() && resolver.start();
    static net::ConnectionPool pool(loop);
    static net::NetworkContext context { loop, resolver, tls, pool, {}, {} };
    static net::Url url;
    static const bool parsed = net::Url::parse(StringView("ws://127.0.0.1/", 15), nullptr, url);
    if (!initialized || !parsed)
        return 0;
    fuzz::Input input(data, size);
    const u8 mode = input.byte();
    Delegate delegate;
    delegate.echoes = mode & 1;
    delegate.closes = mode & 2;
    net::WebSocketClient client(context, delegate);
    delegate.client = &client;
    fuzz::closeServer();
    if (!client.connect(url, StringView("http://a", 8), StringView("chat", 4), StringView("a=b", 3)))
        return 0;
    for (u32 attempt = 0; attempt < 100 && fuzz::g_acceptedDescriptor < 0; ++attempt)
        loop.runOnce(20);
    loop.runOnce(0);
    if (!(mode & 4))
        answerUpgrade();
    const usize step = mode & 8 ? 1 + input.byte() * 4u : size;
    while (!input.isEmpty() && !delegate.closed && fuzz::g_acceptedDescriptor >= 0) {
        const StringView chunk = input.take(step);
        send(fuzz::g_acceptedDescriptor, chunk.data(), chunk.length(), 0);
        loop.runOnce(0);
        fuzz::drainServer();
    }
    fuzz::closeServer();
    loop.runOnce(0);
    client.abort();
    loop.runOnce(0);
    return 0;
}
