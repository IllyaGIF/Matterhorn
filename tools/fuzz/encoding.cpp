#include "fuzz_input.h"

#include "net/content_decoder.h"

using namespace mh;

namespace {

class Sink final : public net::DecodedSink {
public:
    explicit Sink(u8 pausePeriod)
        : m_pausePeriod(pausePeriod)
    {
    }

    void onDecodedData(const u8* data, usize length) override
    {
        fuzz::consume(data, length);
        total += length;
        paused = m_pausePeriod && ++m_calls % m_pausePeriod == 0;
    }

    bool shouldPauseDecoded() const override { return paused; }

    usize total { 0 };
    bool paused { false };

private:
    u8 m_pausePeriod;
    u32 m_calls { 0 };
};

}

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    fuzz::Input input(data, size);
    constexpr net::ContentEncoding encodings[] = { net::ContentEncoding::Gzip, net::ContentEncoding::Deflate, net::ContentEncoding::Brotli };
    net::ContentDecoder decoder;
    Sink sink(input.byte() % 4);
    const usize step = 1 + input.byte() * 16u;
    if (decoder.begin(encodings[input.byte() % 3]) != net::DecodeStatus::Ok)
        return 0;
    while (!input.isEmpty() && sink.total < (8u << 20)) {
        const StringView chunk = input.take(step);
        if (decoder.decode(reinterpret_cast<const u8*>(chunk.data()), chunk.length(), sink) != net::DecodeStatus::Ok)
            return 0;
        while (decoder.isPaused() && sink.total < (8u << 20)) {
            sink.paused = false;
            if (decoder.resume(sink) != net::DecodeStatus::Ok)
                return 0;
        }
    }
    sink.paused = false;
    decoder.finish(sink);
    return 0;
}
