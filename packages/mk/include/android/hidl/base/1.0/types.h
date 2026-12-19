#pragma once
#include <cstdint>
#include <hidl/HidlSupport.h>
namespace android::hidl::base::V1_0 {
struct DebugInfo {
    enum class Architecture : int32_t { UNKNOWN = 0, IS_64BIT = 1, IS_32BIT = 2 };
    int32_t pid;
    uint64_t ptr;
    Architecture arch;
};
}
