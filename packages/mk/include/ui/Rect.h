#pragma once
#include <cstdint>
namespace android {
class Rect {
public:
    int32_t left = 0, top = 0, right = 0, bottom = 0;
    Rect() = default;
    Rect(int32_t w, int32_t h) : left(0), top(0), right(w), bottom(h) {}
    Rect(int32_t l, int32_t t, int32_t r, int32_t b) : left(l), top(t), right(r), bottom(b) {}
};
}
