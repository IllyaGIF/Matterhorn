#include "fuzz_input.h"

#include "media/hls.h"
#include "media/media_source.h"

using namespace mh;

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    fuzz::Input input(data, size);
    static const int owner = 0;
    const u8 mode = input.byte();
    const u32 session = media::createMseSession(&owner);
    const u32 buffers[] = { media::addMseBuffer(session, &owner, false), media::addMseBuffer(session, &owner, mode & 1) };
    Vector<u8, Pool::Image> output;
    const auto readStream = [&](i64 target) {
        const auto stream = media::HlsStream::create(media::findMseSession(session, &owner), target);
        if (!stream)
            return;
        output.resize(0);
        stream->playlist(output);
        for (u64 index = 0; index < 4 && stream->contains(index); ++index) {
            media::HlsStream::Segment segment(index, stream->hasVideo(), stream->hasAudio());
            for (usize batch = 0; batch < 256; ++batch) {
                output.resize(0);
                const auto result = stream->read(segment, output);
                fuzz::consume(output.data(), output.size());
                if (result != media::HlsStream::Read::Frames)
                    break;
            }
        }
    };
    const usize step = mode & 2 ? 64 + input.byte() * 64u : size;
    if (mode & 4)
        media::setMseTiming(session, &owner, buffers[0], true, static_cast<i32>(input.word()) / 1000.0, true);
    while (!input.isEmpty()) {
        const StringView chunk = input.take(step);
        const u32 buffer = buffers[mode & 8 ? chunk[0] & 1 : 0];
        if (!media::prepareMseAppend(session, &owner, buffer, chunk.length()))
            break;
        media::appendMseBuffer(session, &owner, buffer, reinterpret_cast<const u8*>(chunk.data()), chunk.length(), 0, __builtin_inf());
        readStream(chunk[0] * 100000);
        media::mseRanges(session, &owner, 0);
        if (mode & 16)
            media::removeMseFrames(session, &owner, buffer, chunk[0] & 15, 20);
    }
    media::endMseSession(session, &owner);
    readStream(0);
    media::mseRanges(session, &owner, 0);
    media::setMseDuration(session, &owner, 5);
    media::destroyMseSession(session, &owner);
    return 0;
}
