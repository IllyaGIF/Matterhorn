#pragma once

#include "media_backend.h"
#include "platform/clock.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iterator>
#include <sstream>
#include <string>
#include <vector>

namespace host {

class VirtualMedia final : public mh::media::Player {
public:
    static bool execute(std::istringstream& words)
    {
        std::string state;
        words >> state;
        if (state == "fail") {
            words >> state;
            if (state != "network" && state != "decode")
                return false;
            for (VirtualMedia* player : s_players) {
                player->m_playing = false;
                player->m_state.status = state == "network" ? 3 : 4;
            }
            return true;
        }
        if (state == "speed") {
            double rate = 0;
            words >> rate;
            for (VirtualMedia* player : s_players)
                player->m_state.maximumRate = rate;
            return true;
        }
        if (state != "virtual" && state != "off" && state != "relay")
            return false;
        s_showsRelay = state == "relay";
        mh::media::playerFactory = state == "off" ? nullptr : &open;
        return true;
    }

    VirtualMedia() { s_players.push_back(this); }
    ~VirtualMedia() override { s_players.erase(std::find(s_players.begin(), s_players.end(), this)); }

    void configure(bool, double) override { }
    void setPlaybackRate(double rate) override
    {
        anchor();
        m_rate = rate;
    }
    void play() override
    {
        anchor();
        m_playing = m_state.status == 1;
    }
    void pause() override
    {
        anchor();
        m_playing = false;
    }
    void setResting(bool resting) override
    {
        anchor();
        m_resting = resting;
    }
    void seek(double seconds) override
    {
        m_position = std::min(seconds, m_state.duration);
        m_anchor = now();
    }

    mh::media::Snapshot snapshot() override
    {
        anchor();
        mh::media::Snapshot result = m_state;
        result.time = m_position;
        result.ended = m_state.status == 1 && m_position >= m_state.duration;
        result.playing = m_playing && !m_resting && !result.ended;
        return result;
    }

    mh::Ref<mh::image::Image> frame(mh::media::FrameUse use) override
    {
        if (use == mh::media::FrameUse::Preview || m_state.status != 1 || !m_state.width || !m_state.height)
            return {};
        std::vector<mh::u32> pixels(static_cast<size_t>(m_state.width) * m_state.height);
        for (size_t index = 0; index < pixels.size(); ++index) {
            const bool right = index % m_state.width >= m_state.width / 2, below = index / m_state.width >= m_state.height / 2;
            pixels[index] = below ? (right ? 0xffffffff : 0xff0000ff) : (right ? 0xff00ff00 : 0xffff0000);
        }
        return mh::image::Image::createFromOpaqueBgra(reinterpret_cast<const mh::u8*>(pixels.data()), m_state.width * 4, m_state.width, m_state.height, 1);
    }

    mh::u32 tracks(mh::media::Track* out, mh::u32 capacity) override
    {
        const mh::u32 count = std::min<mh::u32>(capacity, m_tracks.size());
        std::copy_n(m_tracks.begin(), count, out);
        return count;
    }
    void chooseTrack(mh::u32 index, bool enabled) override
    {
        if (index < m_tracks.size())
            m_tracks[index].enabled = enabled;
    }

private:
    static double now() { return static_cast<double>(mh::platform::monotonicMicroseconds()) / 1000000; }

    static mh::media::Player* open(mh::StringView path, bool video, bool file)
    {
        auto* const player = new VirtualMedia;
        if (s_showsRelay && !file && path.startsWith("http://127.0.0.1:")) {
            fprintf(stderr, "[relay] %.*s\n", static_cast<int>(path.length()), path.data());
            return player;
        }
        player->m_state.status = file && player->probe(std::string(path.data(), path.length()), video) ? 1 : 2;
        return player;
    }

    void anchor()
    {
        const double current = now();
        if (m_playing && !m_resting)
            m_position = std::min(m_position + (current - m_anchor) * m_rate, m_state.duration);
        m_anchor = current;
    }

    struct Box {
        const unsigned char* data { nullptr };
        size_t size { 0 };

        unsigned number(size_t offset) const
        {
            return offset + 4 > size ? 0 : data[offset] << 24 | data[offset + 1] << 16 | data[offset + 2] << 8 | data[offset + 3];
        }
        template <class Visit> void each(const char* name, Visit visit) const
        {
            for (size_t offset = 0; offset + 8 <= size;) {
                const size_t length = number(offset);
                if (length < 8 || length > size - offset)
                    return;
                if (!memcmp(data + offset + 4, name, 4))
                    visit(Box { data + offset + 8, length - 8 });
                offset += length;
            }
        }
        Box child(const char* name) const
        {
            Box result;
            each(name, [&](const Box& found) { result = found; });
            return result;
        }
    };

    bool probe(const std::string& path, bool video)
    {
        std::ifstream file(path, std::ios::binary);
        const std::string bytes((std::istreambuf_iterator<char>(file)), {});
        const Box movie = Box { reinterpret_cast<const unsigned char*>(bytes.data()), bytes.size() }.child("moov");
        const Box header = movie.child("mvhd");
        const bool wide = header.size && header.data[0] == 1;
        const unsigned scale = header.number(wide ? 20 : 12);
        if (!scale)
            return false;
        m_state.duration = static_cast<double>(header.number(wide ? 28 : 16)) / scale;
        bool chosen[2] { false, false };
        movie.each("trak", [&](const Box& box) {
            const Box media = box.child("mdia"), handler = media.child("hdlr"), details = media.child("mdhd"), position = box.child("tkhd");
            const bool sound = handler.size >= 12 && !memcmp(handler.data + 8, "soun", 4);
            const bool picture = handler.size >= 12 && !memcmp(handler.data + 8, "vide", 4);
            if (!sound && !picture)
                return;
            mh::media::Track track;
            track.id = position.number(position.size && position.data[0] == 1 ? 20 : 12);
            track.audio = sound;
            track.enabled = !chosen[sound];
            chosen[sound] = true;
            const unsigned language = details.number(details.size && details.data[0] == 1 ? 32 : 20) >> 16;
            for (int index = 0; index < 3; ++index)
                track.language[index] = static_cast<char>((language >> (10 - 5 * index) & 31) + 0x60);
            if (!strcmp(track.language, "und"))
                track.language[0] = 0;
            if (picture && video && position.size >= 8) {
                m_state.width = position.number(position.size - 8) >> 16;
                m_state.height = position.number(position.size - 4) >> 16;
            }
            m_tracks.push_back(track);
        });
        return m_state.duration > 0 && !m_tracks.empty();
    }

    static inline std::vector<VirtualMedia*> s_players;
    static inline bool s_showsRelay { false };
    mh::media::Snapshot m_state {};
    std::vector<mh::media::Track> m_tracks;
    double m_position { 0 };
    double m_anchor { now() };
    double m_rate { 1 };
    bool m_playing { false };
    bool m_resting { false };
};

}
