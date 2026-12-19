#include "Copy.h"

#include <chrono>
#include <cstdio>
#include <cstring>
#include <vector>

static void fillNv12(std::vector<uint8_t>& buf, uint32_t w, uint32_t h,
                     uint32_t stride, uint32_t rows) {
    buf.assign(size_t(stride) * (rows + h / 2), 0xCC);
    for (uint32_t y = 0; y < h; ++y) {
        for (uint32_t x = 0; x < w; ++x) {
            buf[size_t(y) * stride + x] = uint8_t((x * 7 + y * 13) & 0xFF);
        }
    }
    uint8_t* uv = buf.data() + size_t(rows) * stride;
    for (uint32_t y = 0; y < h / 2; ++y) {
        for (uint32_t x = 0; x < w / 2; ++x) {
            uv[size_t(y) * stride + x * 2]     = uint8_t((x * 3 + y * 5 + 17) & 0xFF);
            uv[size_t(y) * stride + x * 2 + 1] = uint8_t((x * 11 + y * 19 + 41) & 0xFF);
        }
    }
}

static bool checkResult(const rk::Frame& f, uint8_t* const dst[3],
                        const rk::PlaneSpec planes[3]) {
    for (uint32_t y = 0; y < f.height; ++y) {
        for (uint32_t x = 0; x < f.width; ++x) {
            uint8_t exp = f.data[size_t(y) * f.stride + x];
            uint8_t got = dst[0][size_t(y) * planes[0].rowInc + size_t(x) * planes[0].colInc];
            if (got != exp) return false;
        }
    }
    const uint8_t* uv = f.data + size_t(f.rows) * f.stride;
    for (uint32_t y = 0; y < f.height / 2; ++y) {
        for (uint32_t x = 0; x < f.width / 2; ++x) {
            uint8_t expU = uv[size_t(y) * f.stride + x * 2];
            uint8_t expV = uv[size_t(y) * f.stride + x * 2 + 1];
            uint8_t gotU = dst[1][size_t(y) * planes[1].rowInc + size_t(x) * planes[1].colInc];
            uint8_t gotV = dst[2][size_t(y) * planes[2].rowInc + size_t(x) * planes[2].colInc];
            if (gotU != expU || gotV != expV) return false;
        }
    }
    return true;
}

static bool testLayout(const char* label, uint32_t w, uint32_t h,
                       uint32_t srcStride, uint32_t srcRows,
                       int mode, int iters) {
    std::vector<uint8_t> src;
    fillNv12(src, w, h, srcStride, srcRows);
    rk::Frame f{src.data(), src.size(), w, h, srcStride, srcRows, 0};

    uint32_t dstStride = (w + 63) & ~63u;
    std::vector<uint8_t> outBuf;
    uint8_t* dst[3] = {};
    rk::PlaneSpec planes[3] = {};

    if (mode == 0) {
        // NV12 semi-planar
        outBuf.assign(size_t(dstStride) * (h + h / 2), 0);
        dst[0] = outBuf.data();
        dst[1] = outBuf.data() + size_t(dstStride) * h;
        dst[2] = dst[1] + 1;
        planes[0] = {1, int32_t(dstStride)};
        planes[1] = {2, int32_t(dstStride)};
        planes[2] = {2, int32_t(dstStride)};
    } else if (mode == 1) {
        // NV21 semi-planar (VU interleaved)
        outBuf.assign(size_t(dstStride) * (h + h / 2), 0);
        dst[0] = outBuf.data();
        dst[2] = outBuf.data() + size_t(dstStride) * h;
        dst[1] = dst[2] + 1;
        planes[0] = {1, int32_t(dstStride)};
        planes[1] = {2, int32_t(dstStride)};
        planes[2] = {2, int32_t(dstStride)};
    } else {
        // I420 planar
        uint32_t uvStride = dstStride / 2;
        outBuf.assign(size_t(dstStride) * h + size_t(uvStride) * h, 0);
        dst[0] = outBuf.data();
        dst[1] = outBuf.data() + size_t(dstStride) * h;
        dst[2] = dst[1] + size_t(uvStride) * (h / 2);
        planes[0] = {1, int32_t(dstStride)};
        planes[1] = {1, int32_t(uvStride)};
        planes[2] = {1, int32_t(uvStride)};
    }

    auto t0 = std::chrono::steady_clock::now();
    for (int i = 0; i < iters; ++i) {
        if (!rk::copyNv12ToPlanar(f, dst, planes)) {
            std::fprintf(stderr, "FAIL: copy returned false for %s\n", label);
            return false;
        }
    }
    auto t1 = std::chrono::steady_clock::now();
    double ms = std::chrono::duration<double, std::milli>(t1 - t0).count() / iters;
    if (!checkResult(f, dst, planes)) {
        std::fprintf(stderr, "FAIL: pixel mismatch for %s\n", label);
        return false;
    }
    std::printf("PASS %-18s %ux%u avg=%.3f ms/frame\n", label, w, h, ms);
    return true;
}

int main() {
    bool ok = true;
    // Odd-multiple width (not divisible by 32) to exercise NEON tail loop.
    ok &= testLayout("NV12 tail",  658,  362,  704,  384, 0, 2);
    ok &= testLayout("NV21 tail",  658,  362,  704,  384, 1, 2);
    ok &= testLayout("I420 tail",  658,  362,  704,  384, 2, 2);
    // 1080p benchmarks
    ok &= testLayout("NV12 1080p", 1920, 1080, 1920, 1088, 0, 60);
    ok &= testLayout("NV21 1080p", 1920, 1080, 1920, 1088, 1, 60);
    ok &= testLayout("I420 1080p", 1920, 1080, 1920, 1088, 2, 60);
    // 4K benchmarks
    ok &= testLayout("NV12 4K",    3840, 2160, 3840, 2176, 0, 20);
    ok &= testLayout("NV21 4K",    3840, 2160, 3840, 2176, 1, 20);
    ok &= testLayout("I420 4K",    3840, 2160, 3840, 2176, 2, 20);
    return ok ? 0 : 1;
}
