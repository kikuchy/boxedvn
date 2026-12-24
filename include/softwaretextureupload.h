// iOS SDL window upload geometry. GPLv2; see license.txt.
#ifndef BOXEDVN_SOFTWARE_TEXTURE_UPLOAD_H
#define BOXEDVN_SOFTWARE_TEXTURE_UPLOAD_H

#include <cstddef>
#include <cstdint>

struct NativeDirtyRect {
    std::int32_t x, y, w, h;
};

namespace boxedvn {

struct SoftwareTextureUpload {
    NativeDirtyRect rect;
    std::size_t offset;
    std::uint64_t bytes;
};

// SDL expects a pointer to the first changed pixel, but keeps the original
// row pitch even when its upload rectangle is smaller than a full scanline.
inline SoftwareTextureUpload softwareTextureUpload(int width, int height,
        std::uint32_t pitch, const NativeDirtyRect* damage) {
    NativeDirtyRect rect{0, 0, width, height};
    if (damage && damage->x >= 0 && damage->y >= 0
            && damage->w > 0 && damage->h > 0
            && (std::int64_t)damage->x + damage->w <= width
            && (std::int64_t)damage->y + damage->h <= height) {
        rect = *damage;
    }
    return {rect, (std::size_t)rect.y * pitch + (std::size_t)rect.x * 4,
            (std::uint64_t)rect.w * rect.h * 4};
}

} // namespace boxedvn
#endif
