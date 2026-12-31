#include "fuzz_input.h"

#include "css/sheet_store.h"
#include "image/image.h"
#include "paint/svg_document.h"
#include "text/font_cascade.h"

using namespace mh;

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    static auto& fonts = *new text::FontContext;
    static auto& sheets = *new css::SheetStore;
    static auto& images = *new paint::SvgImages(sheets, fonts);
    image::ImageInfo info;
    if (!image::readImageInfo(data, size, info) || info.format != image::ImageFormat::Svg)
        return 0;
    const auto picture = image::Image::create();
    picture->finish(picture->append(data, size));
    image::ImageCache unused(0);
    if (const auto drawn = images.pixels(*picture, info.width > 512 ? 512 : info.width, info.height > 512 ? 512 : info.height)) {
        if (const auto* bitmap = drawn->decoded(0, unused))
            fuzz::consume(bitmap->pixels, static_cast<usize>(bitmap->width) * bitmap->height * sizeof(u32));
    }
    images.clear();
    return 0;
}
