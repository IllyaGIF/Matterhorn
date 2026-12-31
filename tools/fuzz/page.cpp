#include "engine_host.h"
#include "fuzz_input.h"
#include "platform/browser_identity.h"
#include "platform/clock.h"

#include <arpa/inet.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <unistd.h>

using namespace mh;

namespace {

constexpr u32 kPageMilliseconds = 1500;
constexpr u32 kNavigationMilliseconds = 15000;
constexpr i32 kTileSize = 256;
constexpr char kFinalPage[] = "<!doctype html><title>finished</title><p>finished";

class Listener final : public app::HostListener {
public:
    void hostHasMessages() override { }
};

class PageServer {
public:
    bool start()
    {
        signal(SIGPIPE, SIG_IGN);
        m_listener = socket(AF_INET, SOCK_STREAM, 0);
        sockaddr_in address {};
        address.sin_family = AF_INET;
        address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        socklen_t length = sizeof(address);
        if (bind(m_listener, reinterpret_cast<sockaddr*>(&address), length) != 0 || listen(m_listener, 64) != 0)
            return false;
        getsockname(m_listener, reinterpret_cast<sockaddr*>(&address), &length);
        m_port = ntohs(address.sin_port);
        pthread_t thread;
        return pthread_create(&thread, nullptr, &PageServer::serve, this) == 0;
    }

    u16 port() const { return m_port; }

    void setPage(const u8* data, usize length)
    {
        pthread_mutex_lock(&m_mutex);
        m_page.clear();
        m_page.append(data, length);
        pthread_mutex_unlock(&m_mutex);
    }

private:
    static void* serve(void* opaque)
    {
        auto& server = *static_cast<PageServer*>(opaque);
        while (true) {
            const int client = accept(server.m_listener, nullptr, nullptr);
            if (client < 0)
                continue;
            char request[4096] {};
            const ssize_t received = recv(client, request, sizeof(request) - 1, 0);
            Vector<u8> body;
            if (received > 0) {
                if (strstr(request, "GET /finished")) {
                    body.append(reinterpret_cast<const u8*>(kFinalPage), sizeof(kFinalPage) - 1);
                } else {
                    pthread_mutex_lock(&server.m_mutex);
                    body.append(server.m_page.data(), server.m_page.size());
                    pthread_mutex_unlock(&server.m_mutex);
                }
            }
            char header[160];
            const int written = snprintf(header, sizeof(header), "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: %zu\r\nConnection: close\r\n\r\n", body.size());
            send(client, header, static_cast<size_t>(written), 0);
            send(client, body.data(), body.size(), 0);
            close(client);
        }
    }

    int m_listener { -1 };
    u16 m_port { 0 };
    pthread_mutex_t m_mutex = PTHREAD_MUTEX_INITIALIZER;
    Vector<u8> m_page;
};

PageServer g_server;
Listener g_listener;
app::EngineHost* g_host;

void open(const char* path, u32 number)
{
    char address[96];
    const int length = snprintf(address, sizeof(address), "http://127.0.0.1:%u/%s?%u", g_server.port(), path, number);
    g_host->loadInput(StringView(address, static_cast<usize>(length)));
}

bool waitForPage(StringView path, u32 milliseconds)
{
    const u64 deadline = platform::monotonicMilliseconds() + milliseconds;
    while (platform::monotonicMilliseconds() < deadline) {
        Vector<app::HostMessage> messages;
        g_host->takeMessages(messages);
        bool loaded = false;
        for (app::HostMessage& message : messages) {
            if (message.type == app::MessageType::Tile) {
                if (message.tile.pixels)
                    fuzz::consume(message.tile.pixels, static_cast<usize>(message.tile.width()) * message.tile.height() * sizeof(u32));
                app::EngineHost::releaseTile(message.tile);
            } else if (message.type == app::MessageType::Dialog) {
                g_host->answerDialog(true, StringView());
            } else if (message.type == app::MessageType::State) {
                constexpr app::TileCoordinate tiles[] = { { 0, 0 }, { 0, 1 } };
                g_host->requestTiles(message.state.generation, 1, kTileSize, tiles, 2, message.state.documentId, { 0, 0, 1, 1 });
                const StringView shown(message.state.url.data(), message.state.url.size());
                loaded |= message.state.hasContent && !message.state.loading && shown.find(path) != StringView::kNotFound;
            }
        }
        if (loaded)
            return true;
        usleep(2000);
    }
    return false;
}

page::Screen screenOf(float width, float height)
{
    page::Screen screen;
    screen.width = width;
    screen.height = height;
    screen.pixelRatio = 1;
    return screen;
}

bool startHost()
{
    static char directory[] = "/tmp/matterhorn-fuzz-XXXXXX";
    static const bool prepared = mkdtemp(directory) && g_server.start();
    if (!prepared)
        return false;
    g_host = new app::EngineHost(g_listener);
    const page::Screen screen = screenOf(320, 480);
    if (!g_host->start(directory, directory, platform::mobileCompatibilityUserAgent(false), StringView("en-US", 5), screen))
        return false;
    g_host->setVisible(true);
    return true;
}

bool restartHost()
{
    g_host->shutdown();
    delete g_host;
    return startHost();
}

void interrupt(u32 choice, u32 number)
{
    switch (choice % 9) {
    case 0:
        g_host->setVisible(false);
        g_host->persist();
        usleep(3000);
        g_host->setVisible(true);
        break;
    case 1:
        g_host->suspend();
        usleep(3000);
        g_host->resume();
        break;
    case 2:
        g_host->stopLoading();
        break;
    case 3:
        g_host->reload();
        break;
    case 4:
        g_host->goBack();
        g_host->goForward();
        break;
    case 5:
        g_host->resetPage();
        break;
    case 6:
        g_host->setScreen(screenOf(480, 320));
        g_host->setScreen(screenOf(320, 480));
        break;
    case 7:
        g_host->purgeMemory();
        break;
    case 8:
        if (number % 4 == 0 && !restartHost())
            abort();
        break;
    }
}

u32 choiceFor(const u8* data, usize size)
{
    u32 choice = 2166136261u;
    for (usize index = 0; index < size; ++index)
        choice = (choice ^ data[index]) * 16777619u;
    return choice >> 8;
}

}

extern "C" void* mmap(void* address, size_t length, int protection, int flags, int descriptor, off_t offset)
{
    void* wanted = flags & MAP_FIXED ? address : nullptr;
    return reinterpret_cast<void*>(syscall(SYS_mmap, wanted, length, protection, flags, descriptor, offset));
}

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    static const bool started = startHost();
    static u32 number = 0;
    if (!started)
        abort();
    ++number;
    g_server.setPage(data, size);
    open("page", number);
    const u32 choice = choiceFor(data, size);
    if (choice & 1) {
        usleep(choice / 2 % 40000);
        interrupt(choice / 16, number);
    } else if (waitForPage(StringView("/page", 5), kPageMilliseconds)) {
        g_host->tap(20, 20);
        g_host->setScrollPosition(0, 100);
        waitForPage(StringView("/none", 5), 30);
        interrupt(choice / 16, number);
    }
    open("finished", number);
    if (!waitForPage(StringView("/finished", 9), kNavigationMilliseconds))
        abort();
    if (number % 64 == 0)
        g_host->purgeMemory();
    return 0;
}
