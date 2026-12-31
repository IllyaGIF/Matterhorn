#pragma once

#include "base/compiler.h"
#include "base/string_view.h"

#include <string.h>

namespace mh::fuzz {

class Input {
public:
    Input(const u8* data, usize size)
        : m_data(data)
        , m_size(size)
    {
    }

    usize remaining() const { return m_size; }
    bool isEmpty() const { return !m_size; }

    u8 byte()
    {
        if (!m_size)
            return 0;
        --m_size;
        return *m_data++;
    }

    u32 word()
    {
        u32 value = 0;
        for (u32 index = 0; index < 4; ++index)
            value = (value << 8) | byte();
        return value;
    }

    u32 below(u32 limit) { return limit ? word() % limit : 0; }

    StringView take(usize wanted)
    {
        const usize count = wanted < m_size ? wanted : m_size;
        const StringView taken(reinterpret_cast<const char*>(m_data), count);
        m_data += count;
        m_size -= count;
        return taken;
    }

    StringView takeUntil(char separator)
    {
        const void* found = m_size ? memchr(m_data, separator, m_size) : nullptr;
        if (!found)
            return take(m_size);
        const StringView taken = take(static_cast<usize>(static_cast<const u8*>(found) - m_data));
        byte();
        return taken;
    }

    StringView rest() { return take(m_size); }

private:
    const u8* m_data;
    usize m_size;
};

inline void consume(const void* data, usize size)
{
    static volatile u8 sink;
    const u8* bytes = static_cast<const u8*>(data);
    u8 mixed = 0;
    for (usize index = 0; index < size; ++index)
        mixed = static_cast<u8>(mixed * 31 + bytes[index]);
    if (mixed == 0x5a)
        sink = mixed;
}

inline void consume(StringView text) { consume(text.data(), text.length()); }

}
