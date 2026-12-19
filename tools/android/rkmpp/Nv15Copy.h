#pragma once

#include <cstddef>
#include <cstdint>
#include <cstring>

namespace rk {

struct Nv15Layout {
    uint32_t yOffset, yStride, ySize;
    uint32_t uvOffset, uvStride, uvSize;
};

constexpr uint32_t kRkNv15 = 0x7F420015;

// Packed native_handle_t::data payload from WayDroid-ATV minigbm lineage-23.2
// cros_gralloc_handle.h. Reject other ABIs before copying this payload.
#pragma pack(push, 1)
struct Nv15Handle {
    int32_t fds[5];
    uint32_t strides[4], offsets[4], sizes[4];
    uint32_t id, width, height, format, tiling;
    uint64_t modifier, useFlags;
    uint32_t magic, pixelStride, droidFormat;
    int64_t usage;
    uint32_t planes;
    uint64_t reserved, total;

    bool valid(int numFds, uint32_t w, uint32_t h, uint64_t backing) const {
        return magic == 0xABCDDCBA && planes == 2 && numFds == (reserved ? 3 : 2) &&
               fds[0] >= 0 && fds[1] >= 0 && (!reserved || fds[2] >= 0) &&
               width == w && height == h && format == 0x3531564e /* DRM_FORMAT_NV15 */ &&
               droidFormat == kRkNv15 && !tiling && !modifier && !(usage & 0x4000) &&
               total > reserved && total - reserved <= backing && total - reserved <= SIZE_MAX;
    }
};
#pragma pack(pop)
static_assert(sizeof(Nv15Handle) == 144, "Unexpected CROS handle packing");

// Both destination planes belong to one linear DMA-BUF. Validate every span
// before the first write. Only the last packed group may extend past the crop.
inline bool copyNv15(const uint8_t* src, size_t srcSize, uint32_t stride, uint32_t rows,
                     uint8_t* dst, size_t dstSize, const Nv15Layout& d,
                     uint32_t width, uint32_t height) {
    if (!src || !dst || !width || !height || ((width | height) & 1) || rows < height)
        return false;
    const uint64_t bytes = ((uint64_t(width) + 3) / 4) * 5;
    auto fits = [bytes](uint32_t pitch, uint32_t lines, uint64_t size) {
        return pitch >= bytes && size >= bytes && (size - bytes) / pitch >= lines - 1;
    };
    const uint64_t uv = uint64_t(stride) * rows;
    if (uv > srcSize || !fits(stride, height, uv) || !fits(stride, height / 2, srcSize - uv) ||
        uint64_t(d.yOffset) + d.ySize > d.uvOffset || uint64_t(d.uvOffset) + d.uvSize > dstSize ||
        !fits(d.yStride, height, d.ySize) || !fits(d.uvStride, height / 2, d.uvSize))
        return false;
    auto copyPlane = [&](const uint8_t* in, uint8_t* out, uint32_t pitch, uint32_t lines) {
        for (size_t i = 0; i < lines; ++i)
            std::memcpy(out + i * pitch, in + i * stride, size_t(bytes));
    };
    copyPlane(src, dst + d.yOffset, d.yStride, height);
    copyPlane(src + size_t(uv), dst + d.uvOffset, d.uvStride, height / 2);
    return true;
}

}  // namespace rk
