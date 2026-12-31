#include "fuzz_input.h"

#include "text/font.h"
#include "text/glyph_cache.h"
#include "text/shaper.h"

#include <hb.h>

using namespace mh;

namespace {

constexpr u32 kCharacters[] = { 'A', 'g', 'f', 'i', '1', ' ', 0xe9, 0x416, 0x5d0, 0x627, 0x644, 0x915, 0x94d, 0x937, 0x4e2d, 0x1f600, 0x200d, 0xfe0f };

void shape(const text::Font& font, const u32* characters, u32 count)
{
    hb_buffer_t* buffer = hb_buffer_create();
    hb_buffer_add_codepoints(buffer, characters, static_cast<int>(count), 0, static_cast<int>(count));
    hb_buffer_guess_segment_properties(buffer);
    hb_shape(font.harfBuzzFont(), buffer, nullptr, 0);
    hb_buffer_destroy(buffer);
}

}

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    if (size > (1u << 20))
        return 0;
    Vector<u8, Pool::Font> bytes;
    bytes.append(data, size);
    auto content = text::FontData::fromWeb(bytes);
    if (!content)
        return 0;
    const u32 faces = text::sfntFaceCount(content->bytes, content->size);
    for (u32 index = 0; index < faces && index < 2; ++index) {
        auto face = text::FontFace::create(content, index);
        if (!face)
            continue;
        const text::FontVariation variation { text::makeTag('w', 'g', 'h', 't'), 650 };
        text::FontRequest request;
        auto font = text::Font::create(face, 23, request, text::kSyntheticBold | text::kSyntheticOblique, &variation, 1);
        if (!font)
            continue;
        const u32 count = sizeof(kCharacters) / sizeof(kCharacters[0]);
        shape(*font, kCharacters, count);
        for (const u32 character : kCharacters)
            shape(*font, &character, 1);
        text::GlyphCache glyphs;
        for (u32 glyph = 0; glyph < 24; ++glyph) {
            const text::GlyphBitmap* bitmap = glyphs.glyph(*font, glyph, glyph % text::kSubpixelSteps, 2, glyph % 5 == 4 ? 64 : 0);
            if (bitmap && bitmap->pixels)
                fuzz::consume(bitmap->pixels, static_cast<usize>(bitmap->width) * bitmap->height * (bitmap->format == text::kGlyphColor ? 4 : 1));
            font->glyphAdvance(glyph);
        }
        for (const u32 character : kCharacters)
            glyphs.outline(font->rasterFont(), font->glyphFor(character));
    }
    return 0;
}
