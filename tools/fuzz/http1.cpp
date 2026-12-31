#include "fuzz_input.h"

#include "net/http1_parser.h"

using namespace mh;

namespace {

class Sink final : public net::HttpResponseSink {
public:
    void onResponseStart(u16, StringView reason) override { fuzz::consume(reason); }
    void onResponseHeader(StringView name, StringView value) override
    {
        fuzz::consume(name);
        fuzz::consume(value);
    }
    void onResponseHeadersComplete() override {}
    void onResponseData(const u8* data, usize length) override { fuzz::consume(data, length); }
};

}

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    fuzz::Input input(data, size);
    const u8 mode = input.byte();
    const usize step = mode & 2 ? 1 + input.byte() : size;
    Sink sink;
    net::Http1ResponseParser parser(sink);
    parser.reset(mode & 1);
    while (!input.isEmpty()) {
        const StringView chunk = input.take(step);
        usize offset = 0;
        while (offset < chunk.length()) {
            usize consumed = 0;
            const auto result = parser.feed(reinterpret_cast<const u8*>(chunk.data()) + offset, chunk.length() - offset, consumed);
            offset += consumed;
            if (result == net::Http1ResponseParser::Result::Failed)
                return 0;
            if (result == net::Http1ResponseParser::Result::Complete)
                parser.reset(false);
            else if (!consumed)
                break;
        }
    }
    parser.finishAtEof(mode & 4);
    return 0;
}
