// BoxedVN - partial SDL window uploads. GPLv2; see license.txt.
#include "boxedvn_test.h"
#include "softwaretextureupload.h"

BOXEDVN_TEST(software_texture_upload_preserves_padded_source_rows) {
    constexpr int pitch = 1600 * 4 + 16;
    const NativeDirtyRect damage{20, 30, 32, 48};
    const auto upload = boxedvn::softwareTextureUpload(1600, 1200, pitch, &damage);
    CHECK_EQ(upload.rect.x, 20);
    CHECK_EQ(upload.rect.y, 30);
    CHECK_EQ(upload.rect.w, 32);
    CHECK_EQ(upload.rect.h, 48);
    CHECK_EQ(upload.offset, 30u * pitch + 20u * 4);
    CHECK_EQ(upload.bytes, 6144u);
}

BOXEDVN_TEST(software_texture_upload_falls_back_to_full_on_unknown_damage) {
    const NativeDirtyRect invalid[]{{-1,0,10,10}, {0,0,0,1}, {31,20,2,1},
                                    {0,23,1,2}, {2147483647,0,2,1}};
    auto checkFull = [](const NativeDirtyRect* damage) {
        const auto upload = boxedvn::softwareTextureUpload(32, 24, 128, damage);
        CHECK_EQ(upload.rect.x, 0);
        CHECK_EQ(upload.rect.y, 0);
        CHECK_EQ(upload.rect.w, 32);
        CHECK_EQ(upload.rect.h, 24);
        CHECK_EQ(upload.offset, 0u);
        CHECK_EQ(upload.bytes, 3072u);
    };
    checkFull(nullptr);
    for (const auto& damage : invalid) checkFull(&damage);
}
