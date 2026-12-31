#include "engine_host.h"

#include "platform/browser_identity.h"
#include "platform/trace.h"
#include "virtual_device.h"

#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

namespace {

using Clock = std::chrono::steady_clock;

constexpr mh::i32 kTileSize = 256;
constexpr float kTabletWidth = 768;
constexpr auto kSettleTime = std::chrono::milliseconds(1500);
constexpr auto kPollInterval = std::chrono::milliseconds(100);
constexpr auto kSwipeStep = std::chrono::milliseconds(30);
constexpr auto kSnapshotQuietTime = std::chrono::milliseconds(25);
constexpr auto kSnapshotLimit = std::chrono::seconds(5);

struct Options {
    const char* address { nullptr };
    const char* screenshot { nullptr };
    const char* languages { "en-US,en;q=0.9" };
    std::string dataDirectory;
    float width { 320 };
    float height { 480 };
    float pixelRatio { 2 };
    double timeout { 30 };
    bool trace { true };
    bool control { false };
};

class MessageSignal final : public mh::app::HostListener {
public:
    void hostHasMessages() override
    {
        std::lock_guard lock(m_mutex);
        m_signalled = true;
        m_condition.notify_one();
    }

    void wait(std::chrono::milliseconds limit = kPollInterval)
    {
        std::unique_lock lock(m_mutex);
        m_condition.wait_for(lock, limit, [this] { return m_signalled; });
        m_signalled = false;
    }

    void addCommand(std::string line)
    {
        std::lock_guard lock(m_mutex);
        m_commands.push_back(std::move(line));
        m_signalled = true;
        m_condition.notify_one();
    }

    bool takeCommand(std::string& line)
    {
        std::lock_guard lock(m_mutex);
        if (m_commands.empty())
            return false;
        line = std::move(m_commands.front());
        m_commands.pop_front();
        return true;
    }

private:
    std::mutex m_mutex;
    std::condition_variable m_condition;
    std::deque<std::string> m_commands;
    bool m_signalled { false };
};

class Screen {
public:
    Screen(int width, int height)
        : m_width(width)
        , m_height(height)
        , m_pixels(static_cast<size_t>(width) * height, 0xffffffffu)
    {
    }

    void moveTo(int left, int top)
    {
        if (left == m_left && top == m_top)
            return;
        m_left = left;
        m_top = top;
        clear();
    }

    void clear() { std::fill(m_pixels.begin(), m_pixels.end(), 0xffffffffu); }

    mh::app::TileViewport tiles() const
    {
        return { m_left / kTileSize, m_top / kTileSize, (m_left + m_width - 1) / kTileSize, (m_top + m_height - 1) / kTileSize };
    }

    void draw(const mh::app::TileImage& tile)
    {
        for (int y = 0; y < tile.height(); ++y) {
            for (int x = 0; x < tile.width(); ++x) {
                const int column = tile.area.x0 + x - m_left;
                const int row = tile.area.y0 + y - m_top;
                if (column >= 0 && row >= 0 && column < m_width && row < m_height)
                    m_pixels[static_cast<size_t>(row) * m_width + column] = tile.pixels[y * tile.width() + x];
            }
        }
    }

    bool save(const char* path) const
    {
        FILE* file = fopen(path, "wb");
        if (!file)
            return false;
        fprintf(file, "P6\n%d %d\n255\n", m_width, m_height);
        std::vector<unsigned char> bytes;
        bytes.reserve(m_pixels.size() * 3);
        for (const uint32_t pixel : m_pixels) {
            bytes.push_back(static_cast<unsigned char>(pixel >> 16));
            bytes.push_back(static_cast<unsigned char>(pixel >> 8));
            bytes.push_back(static_cast<unsigned char>(pixel));
        }
        const bool written = fwrite(bytes.data(), 1, bytes.size(), file) == bytes.size();
        return fclose(file) == 0 && written;
    }

private:
    int m_width;
    int m_height;
    int m_left { 0 };
    int m_top { 0 };
    std::vector<uint32_t> m_pixels;
};

bool parseOptions(int argc, char** argv, Options& options)
{
    for (int index = 1; index < argc; ++index) {
        const std::string name = argv[index];
        if (name == "--control") {
            options.control = true;
            options.trace = false;
            continue;
        }
        if (name.rfind("--", 0) != 0) {
            options.address = argv[index];
            continue;
        }
        if (index + 1 == argc)
            return false;
        const char* value = argv[++index];
        if (name == "--screenshot")
            options.screenshot = value;
        else if (name == "--data")
            options.dataDirectory = value;
        else if (name == "--languages")
            options.languages = value;
        else if (name == "--width")
            options.width = strtof(value, nullptr);
        else if (name == "--height")
            options.height = strtof(value, nullptr);
        else if (name == "--pixel-ratio")
            options.pixelRatio = strtof(value, nullptr);
        else if (name == "--timeout")
            options.timeout = strtod(value, nullptr);
        else
            return false;
    }
    return options.address != nullptr || options.control;
}

std::string createDataDirectory()
{
    char path[] = "/tmp/matterhorn-XXXXXX";
    return mkdtemp(path) ? path : std::string();
}

struct Point {
    float x;
    float y;
};

class Browser {
public:
    explicit Browser(const Options& options)
        : m_options(options)
        , m_host(new mh::app::EngineHost(m_signal))
        , m_device(*m_host)
        , m_screen(static_cast<int>(options.width * options.pixelRatio), static_cast<int>(options.height * options.pixelRatio))
    {
    }

    bool start()
    {
        m_viewport.width = m_options.width;
        m_viewport.height = m_options.height;
        m_viewport.pixelRatio = m_options.pixelRatio;
        const char* directory = m_options.dataDirectory.c_str();
        m_host->setSupportsFullscreen(true);
        if (!m_host->start(directory, directory, mh::platform::mobileCompatibilityUserAgent(m_options.width >= kTabletWidth),
                mh::StringView::fromCString(m_options.languages), m_viewport))
            return false;
        m_host->setVisible(true);
        return true;
    }

    int visit()
    {
        load(m_options.address);
        const auto deadline = Clock::now() + std::chrono::duration_cast<Clock::duration>(std::chrono::duration<double>(m_options.timeout));
        while (Clock::now() < deadline && !(m_loaded && Clock::now() - m_lastChange > kSettleTime))
            pump(kPollInterval);
        const bool saved = !m_options.screenshot || m_screen.save(m_options.screenshot);
        fprintf(stderr, "%s\n", m_loaded ? "loaded" : "timed out");
        return !saved ? 1 : m_loaded ? 0 : 3;
    }

    int serve()
    {
        std::thread([this] { readCommands(); }).detach();
        for (;;) {
            pump(kPollInterval);
            sendSwipes();
            std::string line;
            while (m_signal.takeCommand(line)) {
                if (!execute(line))
                    return 0;
            }
        }
    }

private:
    void readCommands()
    {
        std::string line;
        for (int symbol; (symbol = fgetc(stdin)) != EOF;) {
            if (symbol != '\n') {
                line.push_back(static_cast<char>(symbol));
                continue;
            }
            m_signal.addCommand(std::move(line));
            line.clear();
        }
        m_signal.addCommand("quit");
    }

    bool execute(const std::string& line)
    {
        std::istringstream words(line);
        std::string name;
        words >> name;
        if (name == "quit")
            return false;
        if (name == "load") {
            std::string address;
            words >> address;
            load(address.c_str());
        } else if (name == "tab") {
            std::string address, kind;
            words >> address >> kind;
            const mh::u32 tab = m_host->openTab(kind == "private");
            m_host->loadInput(mh::StringView(address.data(), address.size()), tab);
            m_host->selectTab(tab);
        } else if (name == "select") {
            mh::u32 tab = 0;
            words >> tab;
            m_host->selectTab(tab);
        } else if (name == "snapshot") {
            std::string path;
            words >> path;
            const bool complete = finishTiles();
            fprintf(stderr, "[host] snapshot %s\n", !m_screen.save(path.c_str()) ? "failed" : complete ? "complete" : "partial");
        } else if (name == "tap") {
            float x = 0;
            float y = 0;
            words >> x >> y;
            m_taps.push_back({ x, y });
            sendTaps();
        } else if (name == "files") {
            m_files.clear();
            for (std::string path; words >> path;)
                m_files.push_back(path);
        } else if (name == "swipe") {
            std::vector<Point> points;
            for (Point point; words >> point.x >> point.y;)
                points.push_back(point);
            m_swipes.push_back(std::move(points));
            sendSwipes();
        } else if (name == "scroll") {
            words >> m_scrollX >> m_scrollY;
            m_scrollX = std::clamp(m_scrollX, 0.f, std::max(0.f, m_state.contentWidth - m_options.width));
            m_scrollY = std::clamp(m_scrollY, 0.f, std::max(0.f, m_state.contentHeight - m_options.height));
            m_host->setScrollPosition(m_scrollX, m_scrollY, m_state.documentId);
            requestTiles();
            m_lastChange = Clock::now();
        } else if (name == "key") {
            std::string key;
            words >> key;
            m_host->dialogKey(mh::StringView(key.data(), key.size()));
        } else if (name == "type") {
            std::string text;
            words >> text;
            type(decode(text));
        } else if (name == "press") {
            std::string key;
            words >> key;
            press(key);
        } else if (name == "orientation") {
            mh::u32 type = 0;
            words >> type >> m_viewport.orientation.angle;
            m_viewport.orientation.type = static_cast<mh::page::ScreenOrientation::Type>(type & 3);
            m_host->setScreen(m_viewport);
        } else if (name == "bars") {
            words >> m_viewport.coveredHeight >> m_viewport.revealedHeight;
            m_host->setScreen(m_viewport);
        } else if (name == "scheme") {
            std::string scheme;
            words >> scheme;
            m_viewport.darkColorScheme = scheme == "dark";
            m_host->setScreen(m_viewport);
        } else if (name == "back") {
            m_host->goBack();
        } else if (name == "reload") {
            m_host->reload();
        } else if (name == "memory") {
            m_host->systemWarnedAboutMemory();
        } else if (name == "article") {
            m_host->findArticle();
        } else if (name == "update") {
            controlUpdate(words);
        } else if (name == "reader") {
            std::string theme;
            mh::page::ReaderStyle style;
            words >> theme >> style.textStep;
            style.dark = theme == "dark";
            if (theme == "close")
                m_host->hideReader();
            else
                m_host->showReader(style);
        } else if (name == "preferences") {
            words >> m_viewport.preferences.loadsImages >> m_viewport.preferences.runsScripts >> m_viewport.preferences.blocksPopups;
            m_host->setScreen(m_viewport);
        } else if (name == "language") {
            mh::u32 language = 0;
            words >> language;
            m_viewport.preferences.language = static_cast<mh::dom::InterfaceLanguage>(language % 3);
            m_host->setScreen(m_viewport);
        } else if (name == "desktop") {
            setDesktopSites(words);
        } else if (name == "trace") {
            mh::platform::trace::setEnabled(true);
        } else if (name == "visible") {
            bool visible = true;
            words >> visible;
            m_host->setVisible(visible);
        } else if (m_device.execute(name, words)) {
            fprintf(stderr, "[host] device ready\n");
        } else {
            fprintf(stderr, "[host] unknown command %s\n", name.c_str());
        }
        return true;
    }

    void controlUpdate(std::istringstream& words)
    {
        std::string action, first, second;
        words >> action >> first >> second;
        if (action == "check")
            m_host->checkForUpdate({ mh::StringView(first.data(), first.size()), mh::StringView(second.data(), second.size()) });
        else if (action == "download")
            m_host->downloadUpdate(m_release, first.c_str());
        else if (action == "cancel")
            m_host->cancelUpdate();
    }

    void showUpdate(mh::app::UpdateState& update)
    {
        if (update.phase == mh::app::UpdatePhase::Checked)
            m_release = update.release.clone();
        fprintf(stderr, "[host] update phase=%d failure=%d received=%llu size=%llu version=%.*s information=%zu\n", static_cast<int>(update.phase), static_cast<int>(update.failure),
            static_cast<unsigned long long>(update.received), static_cast<unsigned long long>(update.release.size), static_cast<int>(update.release.version.size()),
            update.release.version.data(), static_cast<size_t>(update.information.size()));
    }

    void setDesktopSites(std::istringstream& words)
    {
        mh::app::DesktopSites::Choices choices;
        words >> choices.byDefault;
        std::string site;
        for (bool desktop; words >> site >> desktop;) {
            mh::app::DesktopSites::Choice choice;
            choice.site.append(site.data(), site.size());
            choice.desktop = desktop;
            choices.sites.push(mh::move(choice));
        }
        m_host->desktopSites().set(mh::move(choices), {});
    }

    void answerFiles(const mh::page::FileRequest& request)
    {
        fprintf(stderr, "[host] files accept=%.*s multiple=%d capture=%d front=%d\n", static_cast<int>(request.accept.size()), request.accept.data(), request.multiple, request.capture, request.frontCamera);
        mh::Vector<mh::page::ChosenFile> files;
        const auto copy = [](mh::Vector<char>& target, const std::string& text) { target.append(text.data(), text.size()); };
        for (const std::string& path : m_files) {
            mh::page::ChosenFile file;
            const std::string name = path.substr(path.find_last_of('/') + 1), extension = name.substr(name.find_last_of('.') + 1);
            copy(file.path, path);
            copy(file.name, name);
            copy(file.type, extension == "png" ? "image/png" : extension == "jpg" ? "image/jpeg" : extension == "txt" ? "text/plain" : "");
            file.modified = 1700000000000;
            files.push(mh::move(file));
            if (!request.multiple)
                break;
        }
        m_host->finishFiles(request.documentId, request.frame, request.session, mh::move(files));
    }

    void load(const char* address)
    {
        m_leavingDocument = m_state.documentId;
        m_leaving = !strchr(address, '#');
        m_taps.clear();
        m_swipes.clear();
        m_loaded = false;
        m_scrollX = 0;
        m_scrollY = 0;
        m_screen.moveTo(0, 0);
        m_screen.clear();
        m_host->loadInput(mh::StringView::fromCString(address));
        m_lastChange = Clock::now();
    }

    void sendTaps()
    {
        if (m_leaving)
            return;
        for (const auto& [x, y] : std::exchange(m_taps, {}))
            tap(x, y);
    }

    void sendSwipes()
    {
        if (m_leaving)
            return;
        for (const auto& points : std::exchange(m_swipes, {}))
            swipe(points);
    }

    void tap(float x, float y)
    {
        mh::page::TouchInput contact {};
        contact.identifier = ++m_contact;
        contact.clientX = contact.screenX = x;
        contact.clientY = contact.screenY = y;
        contact.primary = true;
        m_host->touch(mh::page::TouchPhase::Start, &contact, 1, m_state.documentId);
        m_host->touch(mh::page::TouchPhase::End, &contact, 1, m_state.documentId);
    }

    static std::string decode(const std::string& text)
    {
        std::string decoded;
        for (size_t index = 0; index < text.size(); ++index) {
            if (text[index] == '%' && index + 2 < text.size()) {
                decoded.push_back(static_cast<char>(strtol(text.substr(index + 1, 2).c_str(), nullptr, 16)));
                index += 2;
            } else {
                decoded.push_back(text[index]);
            }
        }
        return decoded;
    }

    void sendInput(const std::string& value, mh::u32 caret, mh::page::TextInputKey key)
    {
        if (!m_input.active)
            return;
        mh::page::TextInputEdit edit;
        edit.session = m_input.session;
        edit.revision = ++m_input.revision;
        edit.selectionStart = edit.selectionEnd = caret;
        edit.key = key;
        m_host->editTextInput(m_input.documentId, edit, mh::StringView(m_input.value.data(), m_input.value.size()), mh::StringView(value.data(), value.size()));
        m_input.value.clear();
        m_input.value.append(value.data(), value.size());
        m_input.selectionStart = m_input.selectionEnd = caret;
    }

    void replaceInput(mh::u32 start, mh::u32 end, const std::string& text)
    {
        const mh::StringView value(m_input.value.data(), m_input.value.size());
        const size_t first = mh::page::textInputOffset(value, start);
        const size_t last = mh::page::textInputOffset(value, end);
        sendInput(std::string(value.data(), first) + text + std::string(value.data() + last, value.length() - last),
            start + mh::page::textInputLength(mh::StringView(text.data(), text.size())), mh::page::TextInputKey::None);
    }

    void type(const std::string& text)
    {
        replaceInput(m_input.selectionStart, m_input.selectionEnd, text);
    }

    void press(const std::string& key)
    {
        const std::string value(m_input.value.data(), m_input.value.size());
        const mh::u32 start = m_input.selectionStart;
        const mh::u32 end = m_input.selectionEnd;
        if (key == "Enter")
            sendInput(value, end, mh::page::TextInputKey::Enter);
        else if (key == "Backspace" && !end)
            sendInput(value, end, mh::page::TextInputKey::Backspace);
        else if (key == "Backspace")
            replaceInput(start == end ? start - 1 : start, end, {});
    }

    void sendTouch(mh::page::TouchPhase phase, Point point)
    {
        mh::page::TouchInput contact {};
        contact.identifier = m_contact;
        contact.clientX = contact.screenX = point.x;
        contact.clientY = contact.screenY = point.y;
        contact.primary = true;
        contact.timestamp = static_cast<mh::u64>(std::chrono::duration_cast<std::chrono::microseconds>(Clock::now().time_since_epoch()).count());
        m_host->touch(phase, &contact, 1, m_state.documentId);
        for (auto left = kSwipeStep; left.count() > 0;) {
            const auto from = Clock::now();
            pump(left);
            left -= std::chrono::ceil<std::chrono::milliseconds>(Clock::now() - from);
        }
        if (m_pan.identifier != m_contact || m_pan.refused || m_pan.prevented)
            return;
        const float x = m_pan.horizontal ? m_pan.screenX - point.x : 0;
        const float y = m_pan.vertical ? m_pan.screenY - point.y : 0;
        if (m_pan.scroller) {
            m_host->setScrollPosition(std::clamp(m_pan.scrollX + x * m_pan.unitsX, m_pan.minimumX, m_pan.maximumX),
                std::clamp(m_pan.scrollY + y * m_pan.unitsY, m_pan.minimumY, m_pan.maximumY), m_state.documentId, m_pan.scroller);
        } else {
            m_host->setScrollPosition(std::clamp(m_panX + x, 0.f, std::max(0.f, m_state.contentWidth - m_options.width)),
                std::clamp(m_panY + y, 0.f, std::max(0.f, m_state.contentHeight - m_options.height)), m_state.documentId);
        }
    }

    void swipe(const std::vector<Point>& points)
    {
        if (points.empty())
            return;
        ++m_contact;
        m_panX = m_scrollX;
        m_panY = m_scrollY;
        sendTouch(mh::page::TouchPhase::Start, points.front());
        for (size_t index = 1; index < points.size(); ++index)
            sendTouch(mh::page::TouchPhase::Move, points[index]);
        sendTouch(mh::page::TouchPhase::End, points.back());
        m_host->finishPan(m_state.documentId);
    }

    float scale() const { return (m_state.initialScale > 0 ? m_state.initialScale : 1) * m_options.pixelRatio; }

    void requestTiles()
    {
        m_screen.moveTo(static_cast<int>(m_scrollX * scale()), static_cast<int>(m_scrollY * scale()));
        const mh::app::TileViewport viewport = m_screen.tiles();
        mh::Vector<mh::app::TileCoordinate> tiles;
        m_missing.clear();
        for (int row = viewport.firstRow; row <= viewport.lastRow; ++row) {
            for (int column = viewport.firstColumn; column <= viewport.lastColumn; ++column) {
                tiles.push({ column, row });
                m_missing.push_back({ column, row });
            }
        }
        m_host->requestTiles(m_state.generation, scale(), kTileSize, tiles.data(), static_cast<mh::u32>(tiles.size()), m_state.documentId, viewport);
    }

    void acceptTile(mh::app::TileImage& tile)
    {
        if (tile.pixels && tile.planeId() == 0 && tile.documentId == m_state.documentId) {
            m_screen.draw(tile);
            if (tile.generation == m_state.generation)
                std::erase(m_missing, mh::app::TileCoordinate { tile.column, tile.row });
        }
        mh::app::EngineHost::releaseTile(tile);
    }

    bool finishTiles()
    {
        const auto limit = Clock::now() + kSnapshotLimit;
        requestTiles();
        m_lastChange = Clock::now();
        while (Clock::now() < limit) {
            pump(std::chrono::milliseconds(10));
            if (m_missing.empty() && Clock::now() - m_lastChange > kSnapshotQuietTime)
                return true;
        }
        return false;
    }

    void pump(std::chrono::milliseconds limit)
    {
        m_signal.wait(limit);
        mh::Vector<mh::app::HostMessage> messages;
        m_host->takeMessages(messages);
        for (mh::app::HostMessage& message : messages) {
            switch (message.type) {
            case mh::app::MessageType::State:
                if (message.state.documentId != m_state.documentId && message.state.showsReader != m_state.showsReader) {
                    m_scrollX = message.state.scrollX;
                    m_scrollY = message.state.scrollY;
                    m_screen.clear();
                    fprintf(stderr, "[host] reader %s at %g\n", message.state.showsReader ? "shown" : "hidden", static_cast<double>(m_scrollY));
                }
                m_state = mh::move(message.state);
                m_leaving = m_leaving && (!m_state.hasContent || m_state.documentId == m_leavingDocument);
                sendTaps();
                if (const bool loaded = m_state.hasContent && !m_state.loading; loaded != m_loaded) {
                    m_loaded = loaded;
                    if (m_options.control)
                        fprintf(stderr, "[host] %s\n", loaded ? "loaded" : "loading");
                }
                requestTiles();
                m_lastChange = Clock::now();
                break;
            case mh::app::MessageType::Scroll:
                m_host->acceptScroll(message.scrollRequest);
                if (message.scrollDocumentId != m_state.documentId)
                    break;
                m_scrollX = message.x;
                m_scrollY = message.y;
                m_host->setScrollPosition(m_scrollX, m_scrollY, m_state.documentId);
                requestTiles();
                m_lastChange = Clock::now();
                break;
            case mh::app::MessageType::Pan:
                m_pan = message.pan;
                break;
            case mh::app::MessageType::Tile:
                acceptTile(message.tile);
                m_lastChange = Clock::now();
                break;
            case mh::app::MessageType::TextInput:
                if (message.textInput.active != m_input.active)
                    fprintf(stderr, "[host] keyboard %s\n", message.textInput.active ? "shown" : "hidden");
                if (message.textInput.session != m_input.session || message.textInput.revision >= m_input.revision)
                    m_input = std::move(message.textInput);
                break;
            case mh::app::MessageType::Dialog:
                m_host->answerDialog(true, mh::StringView());
                break;
            case mh::app::MessageType::Files:
                answerFiles(message.fileRequest);
                break;
            case mh::app::MessageType::Fullscreen:
                m_viewport.fullscreen = message.fullscreen;
                m_host->setScreen(m_viewport);
                break;
            case mh::app::MessageType::Article:
                fprintf(stderr, "[host] article %s\n", message.hasArticle ? "found" : "missing");
                break;
            case mh::app::MessageType::Update:
                showUpdate(message.update);
                break;
            case mh::app::MessageType::Device:
                m_device.handle(message.device);
                break;
            default:
                break;
            }
        }
    }

    const Options& m_options;
    MessageSignal m_signal;
    mh::app::EngineHost* m_host;
    host::VirtualDevice m_device;
    mh::page::Screen m_viewport;
    mh::app::Release m_release;
    Screen m_screen;
    mh::app::PageState m_state {};
    mh::page::TextInputState m_input;
    mh::page::PanGesture m_pan;
    float m_panX { 0 };
    float m_panY { 0 };
    std::vector<mh::app::TileCoordinate> m_missing;
    Clock::time_point m_lastChange { Clock::now() };
    std::vector<std::string> m_files;
    float m_scrollX { 0 };
    float m_scrollY { 0 };
    std::vector<std::pair<float, float>> m_taps;
    std::vector<std::vector<Point>> m_swipes;
    mh::u32 m_leavingDocument { 0 };
    bool m_leaving { false };
    mh::u32 m_contact { 0 };
    bool m_loaded { false };
};

}

int main(int argc, char** argv)
{
    Options options;
    if (!parseOptions(argc, argv, options)) {
        fprintf(stderr, "usage: %s ADDRESS | --control [--screenshot FILE.ppm] [--data DIRECTORY] [--languages LIST] [--width N] [--height N] [--pixel-ratio N] [--timeout SECONDS]\n", argv[0]);
        return 2;
    }
    if (options.dataDirectory.empty())
        options.dataDirectory = createDataDirectory();
    mh::platform::trace::setEnabled(options.trace);

    static Browser browser(options);
    if (!browser.start()) {
        fprintf(stderr, "engine did not start\n");
        return 1;
    }
    const int status = options.control ? browser.serve() : browser.visit();
    fflush(nullptr);
    _exit(status);
}
