#pragma once
#include <cstdint>
namespace android::hardware::graphics::composer::V2_1 {
enum class Error : int32_t {
    NONE = 0, BAD_CONFIG = 1, BAD_DISPLAY = 2, BAD_LAYER = 3,
    BAD_PARAMETER = 4, HAS_CHANGES = 5, NO_RESOURCES = 6,
    NOT_VALIDATED = 7, UNSUPPORTED = 8,
};
}
