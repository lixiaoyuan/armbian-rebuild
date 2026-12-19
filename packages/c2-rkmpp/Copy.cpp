#include "Copy.h"

#include <cstring>

#if defined(__ARM_NEON) || defined(__aarch64__)
#include <arm_neon.h>
#endif

namespace rk {

static void copyPlane2D(uint8_t* dst, int32_t dstStride,
                        const uint8_t* src, uint32_t srcStride,
                        uint32_t widthBytes, uint32_t height) {
    if (uint32_t(dstStride) == srcStride && widthBytes == srcStride) {
        std::memcpy(dst, src, size_t(srcStride) * height);
        return;
    }
    for (uint32_t y = 0; y < height; ++y) {
        std::memcpy(dst + size_t(y) * dstStride, src + size_t(y) * srcStride, widthBytes);
    }
}

static void copyUvToNv21Row(uint8_t* dstVu, const uint8_t* srcUv, uint32_t widthBytes) {
    uint32_t x = 0;
#if defined(__ARM_NEON) || defined(__aarch64__)
    for (; x + 16 <= widthBytes; x += 16) {
        uint8x16_t v = vld1q_u8(srcUv + x);
        vst1q_u8(dstVu + x, vrev16q_u8(v));
    }
#endif
    for (; x + 2 <= widthBytes; x += 2) {
        dstVu[x] = srcUv[x + 1];
        dstVu[x + 1] = srcUv[x];
    }
}

static void copyUvToI420Row(uint8_t* dstU, uint8_t* dstV,
                            const uint8_t* srcUv, uint32_t chromaWidth) {
    uint32_t x = 0;
#if defined(__ARM_NEON) || defined(__aarch64__)
    for (; x + 16 <= chromaWidth; x += 16) {
        uint8x16x2_t uv = vld2q_u8(srcUv + x * 2);
        vst1q_u8(dstU + x, uv.val[0]);
        vst1q_u8(dstV + x, uv.val[1]);
    }
#endif
    for (; x < chromaWidth; ++x) {
        dstU[x] = srcUv[x * 2];
        dstV[x] = srcUv[x * 2 + 1];
    }
}

bool copyNv12ToPlanar(const Frame& f, uint8_t* const dst[3], const PlaneSpec planes[3]) {
    if (!f.data || !dst || !planes || !f.width || !f.height || ((f.width | f.height) & 1) ||
        f.width > f.stride || f.height > f.rows || f.rows > f.size / f.stride ||
        f.size / f.stride - f.rows < f.height / 2) {
        return false;
    }
    for (unsigned i = 0; i < 3; ++i) {
        unsigned sub = i ? 2 : 1;
        if (!dst[i] || planes[i].colInc < 1 || planes[i].rowInc < 1 ||
            uint64_t(planes[i].rowInc) < (f.width / sub - 1) * uint64_t(planes[i].colInc) + 1) {
            return false;
        }
    }

    // Plane 0: Y
    if (planes[0].colInc == 1) {
        copyPlane2D(dst[0], planes[0].rowInc, f.data, f.stride, f.width, f.height);
    } else {
        for (uint32_t y = 0; y < f.height; ++y) {
            uint8_t* row = dst[0] + size_t(y) * planes[0].rowInc;
            const uint8_t* in = f.data + size_t(y) * f.stride;
            for (uint32_t x = 0; x < f.width; ++x) {
                row[size_t(x) * planes[0].colInc] = in[x];
            }
        }
    }

    // Planes 1 & 2: UV
    const uint8_t* uvSrc = f.data + size_t(f.rows) * f.stride;
    const uint32_t chromaW = f.width / 2;
    const uint32_t chromaH = f.height / 2;
    const auto& pU = planes[1];
    const auto& pV = planes[2];

    if (pU.colInc == 2 && pV.colInc == 2 && pU.rowInc == pV.rowInc && dst[2] == dst[1] + 1) {
        // Destination is NV12 semi-planar: direct memcpy.
        copyPlane2D(dst[1], pU.rowInc, uvSrc, f.stride, f.width, chromaH);
    } else if (pU.colInc == 2 && pV.colInc == 2 && pU.rowInc == pV.rowInc && dst[1] == dst[2] + 1) {
        // Destination is NV21 semi-planar: NEON byte-pair swap.
        for (uint32_t y = 0; y < chromaH; ++y) {
            copyUvToNv21Row(dst[2] + size_t(y) * pV.rowInc, uvSrc + size_t(y) * f.stride, f.width);
        }
    } else if (pU.colInc == 1 && pV.colInc == 1) {
        // Destination is I420 planar: NEON deinterleave.
        for (uint32_t y = 0; y < chromaH; ++y) {
            copyUvToI420Row(dst[1] + size_t(y) * pU.rowInc,
                            dst[2] + size_t(y) * pV.rowInc,
                            uvSrc + size_t(y) * f.stride, chromaW);
        }
    } else {
        // Generic strided fallback.
        for (uint32_t y = 0; y < chromaH; ++y) {
            uint8_t* rowU = dst[1] + size_t(y) * pU.rowInc;
            uint8_t* rowV = dst[2] + size_t(y) * pV.rowInc;
            const uint8_t* in = uvSrc + size_t(y) * f.stride;
            for (uint32_t x = 0; x < chromaW; ++x) {
                rowU[size_t(x) * pU.colInc] = in[x * 2];
                rowV[size_t(x) * pV.colInc] = in[x * 2 + 1];
            }
        }
    }
    return true;
}

}  // namespace rk
