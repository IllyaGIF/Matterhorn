#include "fuzz_input.h"

#include "image/image.h"
#include "image/image_encoder.h"

using namespace mh;

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    image::ImageInfo info;
    if (!image::readImageInfo(data, size, info) || info.format == image::ImageFormat::Svg)
        return 0;
    if (static_cast<u64>(info.width) * info.height > (1u << 22))
        return 0;
    for (u32 level = 0; level <= image::kMaximumLevel; ++level) {
        image::Bitmap bitmap {};
        if (image::decodeImage(data, size, info, level, bitmap)) {
            fuzz::consume(bitmap.pixels, static_cast<usize>(bitmap.width) * bitmap.height * sizeof(u32));
            image::releaseBitmap(bitmap);
        }
    }
    auto picture = image::Image::create();
    const usize half = size / 2;
    if (!picture->append(data, half) || !picture->append(data + half, size - half))
        return 0;
    picture->finish(true);
    image::ImageCache cache(1u << 20);
    constexpr u32 levels[] = { 0, 2, 0 };
    for (const u32 level : levels)
        picture->decoded(level, cache);
    return 0;
}
