#include "package_archive.h"

#include "platform/file.h"

#include <mbedtls/sha256.h>
#include <zlib.h>

namespace mh::app {

namespace {

constexpr usize kReadChunk = 128 * 1024;
constexpr usize kMaximumDirectory = 4 * 1024 * 1024;
constexpr usize kMaximumInformation = 1024 * 1024;
constexpr usize kEndRecordLength = 22;
constexpr usize kMaximumCommentLength = 0xFFFF;
constexpr usize kDirectoryEntryLength = 46;
constexpr usize kLocalHeaderLength = 30;
constexpr u32 kEndRecordSignature = 0x06054B50;
constexpr u32 kDirectoryEntrySignature = 0x02014B50;
constexpr u32 kLocalHeaderSignature = 0x04034B50;
constexpr u16 kStored = 0;
constexpr u16 kDeflated = 8;
constexpr StringView kApplicationsDirectory = "Payload/";
constexpr StringView kInformationSuffix = ".app/Info.plist";

struct ArchiveEntry {
    u16 method { 0 };
    u32 checksum { 0 };
    u32 packedSize { 0 };
    u32 size { 0 };
    u32 offset { 0 };
};

u16 readU16(const u8* data)
{
    return static_cast<u16>(data[0] | data[1] << 8);
}

u32 readU32(const u8* data)
{
    return static_cast<u32>(data[0]) | static_cast<u32>(data[1]) << 8 | static_cast<u32>(data[2]) << 16 | static_cast<u32>(data[3]) << 24;
}

bool isApplicationInformation(StringView name)
{
    if (name.length() <= kApplicationsDirectory.length() + kInformationSuffix.length())
        return false;
    const usize suffix = name.length() - kInformationSuffix.length();
    if (name.substring(0, kApplicationsDirectory.length()) != kApplicationsDirectory || name.substring(suffix) != kInformationSuffix)
        return false;
    return name.substring(kApplicationsDirectory.length(), suffix - kApplicationsDirectory.length()).find("/") == StringView::kNotFound;
}

bool readDirectory(const platform::File& file, Vector<u8>& directory)
{
    const i64 size = file.size();
    if (size < static_cast<i64>(kEndRecordLength))
        return false;
    const u64 length = static_cast<u64>(size);
    const usize tailLength = static_cast<usize>(length < kEndRecordLength + kMaximumCommentLength ? length : kEndRecordLength + kMaximumCommentLength);
    Vector<u8> tail;
    if (!file.readExactlyAt(length - tailLength, tail.appendUninitialized(tailLength), tailLength))
        return false;
    for (usize position = tailLength - kEndRecordLength + 1; position-- > 0;) {
        const u8* const record = tail.data() + position;
        if (readU32(record) != kEndRecordSignature || position + kEndRecordLength + readU16(record + 20) != tailLength)
            continue;
        const u32 directoryLength = readU32(record + 12);
        const u32 directoryOffset = readU32(record + 16);
        if (directoryLength > kMaximumDirectory || static_cast<u64>(directoryOffset) + directoryLength > length)
            return false;
        return file.readExactlyAt(directoryOffset, directory.appendUninitialized(directoryLength), directoryLength);
    }
    return false;
}

template <typename Visitor> bool visitEntries(const Vector<u8>& directory, Visitor visit)
{
    usize position = 0;
    while (position < directory.size()) {
        const usize available = directory.size() - position;
        const u8* const record = directory.data() + position;
        if (available < kDirectoryEntryLength || readU32(record) != kDirectoryEntrySignature)
            return false;
        const usize nameLength = readU16(record + 28);
        const usize length = kDirectoryEntryLength + nameLength + readU16(record + 30) + readU16(record + 32);
        if (length > available)
            return false;
        ArchiveEntry entry;
        entry.method = readU16(record + 10);
        entry.checksum = readU32(record + 16);
        entry.packedSize = readU32(record + 20);
        entry.size = readU32(record + 24);
        entry.offset = readU32(record + 42);
        if (!visit(StringView(reinterpret_cast<const char*>(record + kDirectoryEntryLength), nameLength), entry))
            return false;
        position += length;
    }
    return true;
}

class EntryReader {
public:
    EntryReader()
    {
        m_packed.appendUninitialized(kReadChunk);
        m_contents.appendUninitialized(kReadChunk);
    }

    template <typename Sink> bool read(const platform::File& file, const ArchiveEntry& entry, Sink sink)
    {
        u8 header[kLocalHeaderLength];
        if (!file.readExactlyAt(entry.offset, header, sizeof(header)) || readU32(header) != kLocalHeaderSignature)
            return false;
        const u64 offset = static_cast<u64>(entry.offset) + kLocalHeaderLength + readU16(header + 26) + readU16(header + 28);
        m_checksum = crc32(0, nullptr, 0);
        m_size = 0;
        const bool complete = entry.method == kStored ? copy(file, offset, entry, sink) : entry.method == kDeflated && inflateContents(file, offset, entry, sink);
        return complete && m_size == entry.size && m_checksum == entry.checksum;
    }

private:
    template <typename Sink> bool deliver(const u8* data, usize length, const ArchiveEntry& entry, Sink& sink)
    {
        if (length > entry.size - m_size)
            return false;
        m_size += length;
        m_checksum = crc32(m_checksum, data, static_cast<uInt>(length));
        sink(data, length);
        return true;
    }

    template <typename Sink> bool copy(const platform::File& file, u64 offset, const ArchiveEntry& entry, Sink& sink)
    {
        for (usize position = 0; position < entry.packedSize;) {
            const usize length = chunkLength(entry.packedSize - position);
            if (!file.readExactlyAt(offset + position, m_packed.data(), length) || !deliver(m_packed.data(), length, entry, sink))
                return false;
            position += length;
        }
        return true;
    }

    template <typename Sink> bool inflateContents(const platform::File& file, u64 offset, const ArchiveEntry& entry, Sink& sink)
    {
        z_stream stream {};
        if (inflateInit2(&stream, -MAX_WBITS) != Z_OK)
            return false;
        int status = Z_OK;
        usize position = 0;
        while (status == Z_OK) {
            if (!stream.avail_in) {
                const usize length = chunkLength(entry.packedSize - position);
                if (!length || !file.readExactlyAt(offset + position, m_packed.data(), length))
                    break;
                position += length;
                stream.next_in = m_packed.data();
                stream.avail_in = static_cast<uInt>(length);
            }
            stream.next_out = m_contents.data();
            stream.avail_out = static_cast<uInt>(m_contents.size());
            status = inflate(&stream, Z_NO_FLUSH);
            if ((status == Z_OK || status == Z_STREAM_END) && !deliver(m_contents.data(), m_contents.size() - stream.avail_out, entry, sink))
                break;
        }
        inflateEnd(&stream);
        return status == Z_STREAM_END;
    }

    static usize chunkLength(usize remaining) { return remaining < kReadChunk ? remaining : kReadChunk; }

    Vector<u8> m_packed;
    Vector<u8> m_contents;
    uLong m_checksum { 0 };
    usize m_size { 0 };
};

}

bool packageHasDigest(const char* path, const u8 (&digest)[Release::kDigestLength])
{
    platform::File file;
    if (!file.openForReading(path))
        return false;
    Vector<u8> chunk;
    chunk.appendUninitialized(kReadChunk);
    mbedtls_sha256_context context;
    mbedtls_sha256_init(&context);
    bool complete = mbedtls_sha256_starts(&context, 0) == 0;
    u64 offset = 0;
    while (complete) {
        const isize length = file.readAt(offset, chunk.data(), chunk.size());
        if (length <= 0) {
            complete = length == 0;
            break;
        }
        complete = mbedtls_sha256_update(&context, chunk.data(), static_cast<usize>(length)) == 0;
        offset += static_cast<u64>(length);
    }
    u8 actual[Release::kDigestLength];
    complete = complete && mbedtls_sha256_finish(&context, actual) == 0;
    mbedtls_sha256_free(&context);
    return complete && memcmp(actual, digest, sizeof(actual)) == 0;
}

bool readPackageInformation(const char* path, Vector<u8>& information)
{
    platform::File file;
    Vector<u8> directory;
    information.clear();
    if (!file.openForReading(path) || !readDirectory(file, directory))
        return false;
    EntryReader reader;
    const bool intact = visitEntries(directory, [&](StringView name, const ArchiveEntry& entry) {
        const bool wanted = isApplicationInformation(name);
        if (wanted && (!information.isEmpty() || entry.size > kMaximumInformation))
            return false;
        return reader.read(file, entry, [&](const u8* data, usize length) {
            if (wanted)
                information.append(data, length);
        });
    });
    return intact && !information.isEmpty();
}

}
