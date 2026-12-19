// Host test: c++ -std=c++17 nv15_copy_test.cpp && ./a.out
#include <cassert>
#include <cstdint>
#include <cstring>
#include <vector>
#include "Nv15Copy.h"

static void check(uint32_t w, uint32_t h, uint32_t pitch, uint32_t rows, uint32_t dstPitch) {
    const uint32_t bytes = ((w + 3) / 4) * 5;
    const uint32_t uv = dstPitch * rows;
    std::vector<uint8_t> src(pitch * (rows + h / 2), 0xee);
    std::vector<uint8_t> dst(uv + dstPitch * (h / 2), 0xaa), expected(dst);
    for (uint32_t i = 0; i < h + h / 2; ++i) {
        const size_t row = i < h ? i : rows + i - h;
        for (uint32_t j = 0; j < bytes; ++j) {
            src[row * pitch + j] = expected[row * dstPitch + j] = uint8_t(i + j);
        }
    }
    rk::Nv15Layout layout{0, dstPitch, uv, uv, dstPitch, dstPitch * (h / 2)};
    auto copy = [&](size_t srcSize, size_t dstSize, uint32_t stride, uint32_t scanlines) {
        return rk::copyNv15(src.data(), srcSize, stride, scanlines, dst.data(), dstSize, layout, w, h);
    };
    assert(copy(src.size(), dst.size(), pitch, rows));
    assert(dst == expected);
    assert(!copy(src.size(), dst.size(), UINT32_MAX, UINT32_MAX - 5));
    assert(!copy(src.size() - (pitch - bytes) - 1, dst.size(), pitch, rows));
    assert(!copy(src.size(), dst.size() - 1, pitch, rows));
    assert(!copy(src.size(), dst.size(), bytes - 1, rows));
    assert(!copy(src.size(), dst.size(), pitch, h - 1));
    --layout.uvOffset;
    assert(!copy(src.size(), dst.size(), pitch, rows));
    ++layout.uvOffset;
    layout.uvStride = bytes - 1;
    assert(!copy(src.size(), dst.size(), pitch, rows));
    layout.uvStride = dstPitch;
    layout.ySize = dstPitch * (h - 1) + bytes - 1;
    assert(!copy(src.size(), dst.size(), pitch, rows));
    assert(dst == expected);
}

static void checkHandle() {
    rk::Nv15Handle h{};
    h.fds[0] = 4; h.fds[1] = 5; h.fds[2] = 6;
    h.width = 1920; h.height = 1080;
    h.magic = 0xABCDDCBA;
    h.format = 0x3531564e;
    h.droidFormat = 0x7F420015;
    h.planes = 2;
    h.reserved = 4096;
    h.total = 4177920 + h.reserved;
    assert(h.valid(3, 1920, 1080, 4177920));
    assert(!h.valid(3, 1920, 1080, 4177919));
    assert(!h.valid(2, 1920, 1080, 4177920));
    h.reserved = 0;
    h.total = 4177920;
    assert(h.valid(2, 1920, 1080, 4177920));
    h.modifier = 1;
    assert(!h.valid(2, 1920, 1080, 4177920));
    h.modifier = 0;
    h.magic = 0;
    assert(!h.valid(2, 1920, 1080, 4177920));
}

int main() {
    checkHandle();
    check(3840, 2160, 4864, 2160, 4864);
    check(1920, 1080, 2432, 1088, 2560);
    check(1918, 1080, 2432, 1088, 2560);
    check(4096, 2304, 5376, 2304, 5120);
    check(16, 16, 20, 16, 20);
}
