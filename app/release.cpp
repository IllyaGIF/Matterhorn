#include "release.h"

#include "base/utf8.h"

namespace mh::app {

namespace {

constexpr StringView kPackageSuffix = ".ipa";
constexpr StringView kDigestPrefix = "sha256:";
constexpr StringView kUploadedState = "uploaded";
constexpr usize kMaximumVersionParts = 4;
constexpr usize kMaximumPartDigits = 6;
constexpr u32 kMaximumDepth = 32;

int hexDigit(char character)
{
    if (isAsciiDigit(character))
        return character - '0';
    const char lower = asciiToLower(character);
    return lower >= 'a' && lower <= 'f' ? lower - 'a' + 10 : -1;
}

StringView viewOf(const Vector<char>& text)
{
    return StringView(text.data(), text.size());
}

bool startsWith(StringView text, StringView prefix)
{
    return text.length() >= prefix.length() && text.substring(0, prefix.length()) == prefix;
}

bool endsWith(StringView text, StringView suffix)
{
    return text.length() >= suffix.length() && text.substring(text.length() - suffix.length()).equalsIgnoringAsciiCase(suffix);
}

class JsonReader {
public:
    explicit JsonReader(StringView text)
        : m_text(text)
    {
    }

    template <typename Visitor> bool readObject(Visitor visit)
    {
        if (!take('{'))
            return false;
        if (take('}'))
            return true;
        do {
            Vector<char> name;
            if (!readString(name) || !take(':') || !visit(viewOf(name)))
                return false;
        } while (take(','));
        return take('}');
    }

    template <typename Visitor> bool readArray(Visitor visit)
    {
        if (!take('['))
            return false;
        if (take(']'))
            return true;
        do {
            if (!visit())
                return false;
        } while (take(','));
        return take(']');
    }

    bool readString(Vector<char>& output)
    {
        output.clear();
        if (!take('"'))
            return false;
        while (m_position < m_text.length()) {
            const char character = m_text[m_position++];
            if (character == '"')
                return true;
            if (static_cast<u8>(character) < 0x20)
                return false;
            if (character != '\\')
                output.push(character);
            else if (!readEscape(output))
                return false;
        }
        return false;
    }

    bool readText(Vector<char>& output)
    {
        if (peek() == '"')
            return readString(output);
        output.clear();
        return skipValue();
    }

    bool readFlag(bool& flag)
    {
        flag = peek() == 't';
        return skipValue();
    }

    bool readSize(u64& size)
    {
        size = 0;
        if (!isAsciiDigit(peek()))
            return skipValue();
        const usize start = m_position;
        if (!skipValue())
            return false;
        for (const char character : m_text.substring(start, m_position - start)) {
            if (!isAsciiDigit(character) || size > (~0ull - 9) / 10) {
                size = 0;
                return true;
            }
            size = size * 10 + static_cast<u64>(character - '0');
        }
        return true;
    }

    bool skipValue()
    {
        if (m_depth == kMaximumDepth)
            return false;
        ++m_depth;
        const bool skipped = skipAnyValue();
        --m_depth;
        return skipped;
    }

    bool isFinished() { return peek() == '\0' && m_position == m_text.length(); }

private:
    char peek()
    {
        while (m_position < m_text.length() && isAsciiWhitespace(m_text[m_position]))
            ++m_position;
        return m_position < m_text.length() ? m_text[m_position] : '\0';
    }

    bool take(char character)
    {
        if (peek() != character || m_position == m_text.length())
            return false;
        ++m_position;
        return true;
    }

    bool skipAnyValue()
    {
        const char first = peek();
        if (first == '{')
            return readObject([this](StringView) { return skipValue(); });
        if (first == '[')
            return readArray([this] { return skipValue(); });
        if (first == '"') {
            Vector<char> ignored;
            return readString(ignored);
        }
        const usize start = m_position;
        while (m_position < m_text.length() && isScalar(m_text[m_position]))
            ++m_position;
        return m_position > start;
    }

    static bool isScalar(char character)
    {
        return isAsciiDigit(character) || isAsciiAlpha(character) || character == '-' || character == '+' || character == '.';
    }

    bool readUnit(u32& unit)
    {
        unit = 0;
        for (int count = 0; count < 4; ++count) {
            const int digit = m_position < m_text.length() ? hexDigit(m_text[m_position++]) : -1;
            if (digit < 0)
                return false;
            unit = unit * 16 + static_cast<u32>(digit);
        }
        return true;
    }

    bool readEscape(Vector<char>& output)
    {
        if (m_position == m_text.length())
            return false;
        const char escape = m_text[m_position++];
        switch (escape) {
        case '"':
        case '\\':
        case '/':
            output.push(escape);
            return true;
        case 'b':
            output.push('\b');
            return true;
        case 'f':
            output.push('\f');
            return true;
        case 'n':
            output.push('\n');
            return true;
        case 'r':
            output.push('\r');
            return true;
        case 't':
            output.push('\t');
            return true;
        case 'u':
            return readUnicodeEscape(output);
        default:
            return false;
        }
    }

    bool readUnicodeEscape(Vector<char>& output)
    {
        u32 codePoint = 0;
        if (!readUnit(codePoint))
            return false;
        if (codePoint >= 0xD800 && codePoint < 0xDC00 && m_text.substring(m_position, 2) == "\\u") {
            const usize start = m_position;
            u32 low = 0;
            m_position += 2;
            if (!readUnit(low))
                return false;
            if (low >= 0xDC00 && low < 0xE000)
                codePoint = 0x10000 + ((codePoint - 0xD800) << 10) + (low - 0xDC00);
            else
                m_position = start;
        }
        if (codePoint >= 0xD800 && codePoint < 0xE000)
            codePoint = kReplacementCharacter;
        u8 encoded[4];
        output.append(reinterpret_cast<const char*>(encoded), encodeUtf8(codePoint, encoded));
        return true;
    }

    StringView m_text;
    usize m_position { 0 };
    u32 m_depth { 0 };
};

struct Asset {
    Vector<char> name;
    Vector<char> state;
    Vector<char> address;
    Vector<char> digest;
    u64 size { 0 };
};

bool readAsset(JsonReader& reader, Asset& asset)
{
    return reader.readObject([&](StringView name) {
        if (name == "name")
            return reader.readText(asset.name);
        if (name == "state")
            return reader.readText(asset.state);
        if (name == "browser_download_url")
            return reader.readText(asset.address);
        if (name == "digest")
            return reader.readText(asset.digest);
        if (name == "size")
            return reader.readSize(asset.size);
        return reader.skipValue();
    });
}

bool isPackage(const Asset& asset, StringView packages)
{
    return asset.size && endsWith(viewOf(asset.name), kPackageSuffix) && viewOf(asset.state) == kUploadedState
        && startsWith(viewOf(asset.address), packages);
}

u32 nextVersionPart(StringView version, usize& position)
{
    u32 part = 0;
    while (position < version.length() && version[position] != '.')
        part = part * 10 + static_cast<u32>(version[position++] - '0');
    if (position < version.length())
        ++position;
    return part;
}

}

Release Release::clone() const
{
    Release copy;
    copy.version.append(version.data(), version.size());
    copy.address.append(address.data(), address.size());
    copy.size = size;
    memcpy(copy.digest, digest, sizeof(digest));
    return copy;
}

bool isVersion(StringView text)
{
    usize parts = 1;
    usize digits = 0;
    for (const char character : text) {
        if (character == '.') {
            if (!digits || ++parts > kMaximumVersionParts)
                return false;
            digits = 0;
        } else if (!isAsciiDigit(character) || ++digits > kMaximumPartDigits) {
            return false;
        }
    }
    return digits != 0;
}

int compareVersions(StringView left, StringView right)
{
    usize leftPosition = 0;
    usize rightPosition = 0;
    while (leftPosition < left.length() || rightPosition < right.length()) {
        const u32 leftPart = nextVersionPart(left, leftPosition);
        const u32 rightPart = nextVersionPart(right, rightPosition);
        if (leftPart != rightPart)
            return leftPart < rightPart ? -1 : 1;
    }
    return 0;
}

bool parseDigest(StringView text, u8 (&digest)[Release::kDigestLength])
{
    if (!startsWith(text, kDigestPrefix))
        return false;
    const StringView digits = text.substring(kDigestPrefix.length());
    if (digits.length() != Release::kDigestLength * 2)
        return false;
    for (usize index = 0; index < Release::kDigestLength; ++index) {
        const int high = hexDigit(digits[index * 2]);
        const int low = hexDigit(digits[index * 2 + 1]);
        if (high < 0 || low < 0)
            return false;
        digest[index] = static_cast<u8>(high * 16 + low);
    }
    return true;
}

bool readRelease(StringView feed, StringView packages, Release& release)
{
    JsonReader reader(feed);
    Vector<char> tag;
    Vector<Asset> assets;
    bool draft = false;
    bool prerelease = false;
    const bool complete = reader.readObject([&](StringView name) {
        if (name == "tag_name")
            return reader.readText(tag);
        if (name == "draft")
            return reader.readFlag(draft);
        if (name == "prerelease")
            return reader.readFlag(prerelease);
        if (name == "assets")
            return reader.readArray([&] { return readAsset(reader, assets.emplace()); });
        return reader.skipValue();
    });
    if (!complete || !reader.isFinished() || draft || prerelease)
        return false;
    StringView version = viewOf(tag);
    if (startsWith(version, "v"))
        version = version.substring(1);
    if (!isVersion(version))
        return false;
    for (const Asset& asset : assets) {
        if (!isPackage(asset, packages) || !parseDigest(viewOf(asset.digest), release.digest))
            continue;
        release.version.clear();
        release.version.append(version.data(), version.length());
        release.address.clear();
        release.address.append(asset.address.data(), asset.address.size());
        release.size = asset.size;
        return true;
    }
    return false;
}

}
