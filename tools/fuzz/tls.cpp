#include "fake_server.h"
#include "fuzz_input.h"

#include "net/tls.h"

#include <mbedtls/x509_crt.h>

using namespace mh;

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    if (size > (64u << 10))
        return 0;
    static const bool initialized = net::initializeTls();
    static net::TlsClientConfig config;
    static constexpr const char* protocols[] = { "h2", "http/1.1", nullptr };
    static const bool configured = config.initialize(protocols);
    if (!initialized || !configured)
        return 0;
    fuzz::Input input(data, size);
    if (input.byte() & 1) {
        mbedtls_x509_crt certificate;
        mbedtls_x509_crt_init(&certificate);
        if (mbedtls_x509_crt_parse_der(&certificate, data + 1, size - 1) == 0) {
            u32 flags = 0;
            mbedtls_x509_crt_verify(&certificate, &certificate, nullptr, "example.com", &flags, nullptr, nullptr);
        }
        mbedtls_x509_crt_free(&certificate);
        return 0;
    }
    sockaddr_in name {};
    name.sin_family = AF_INET;
    platform::SocketAddress address;
    platform::SocketAddress::fromSockaddr(reinterpret_cast<const sockaddr*>(&name), sizeof(name), address);
    platform::TcpSocket socket;
    net::TlsConnection connection(config);
    if (socket.beginConnect(address) != 0 || !connection.begin(socket, StringView("example.com", 11)))
        return 0;
    connection.handshake();
    const StringView answer = input.rest();
    send(fuzz::g_acceptedDescriptor, answer.data(), answer.length(), 0);
    shutdown(fuzz::g_acceptedDescriptor, SHUT_WR);
    net::TlsStatus status = net::TlsStatus::WantRead;
    for (u32 turn = 0; turn < 64 && (status == net::TlsStatus::WantRead || status == net::TlsStatus::WantWrite); ++turn) {
        status = connection.handshake();
        fuzz::drainServer();
    }
    if (status == net::TlsStatus::Done) {
        char buffer[4096];
        connection.read(buffer, sizeof(buffer));
    }
    connection.failure();
    fuzz::closeServer();
    return 0;
}
