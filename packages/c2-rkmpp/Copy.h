#pragma once

#include "Decoder.h"
#include <cstdint>

namespace rk {

struct PlaneSpec {
    int32_t colInc;
    int32_t rowInc;
};

// Copies a decoded NV12 frame into a 3-plane YUV 4:2:0 destination (Y, U, V)
// with fast paths for NV12 memcpy, NEON NV21 byte-swap, and NEON I420 deinterleave.
bool copyNv12ToPlanar(const Frame& f, uint8_t* const dst[3], const PlaneSpec planes[3]);

}  // namespace rk
