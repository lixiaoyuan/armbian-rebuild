#pragma once
#include <cutils/native_handle.h>
#include <log/log.h>
#include <utils/RefBase.h>
#include <android/native_window.h>
#include <cstdint>
struct ANativeWindowBuffer;
namespace android {
typedef int32_t PixelFormat;
class GraphicBuffer : public RefBase {
public:
    static constexpr uint64_t USAGE_HW_TEXTURE = 0x00000100;
    enum HandleWrapMethod : uint8_t {
        WRAP_HANDLE, TAKE_HANDLE, TAKE_UNREGISTERED_HANDLE, CLONE_HANDLE
    };
    GraphicBuffer(const native_handle_t* inHandle, HandleWrapMethod method,
                  uint32_t inWidth, uint32_t inHeight, PixelFormat inFormat,
                  uint32_t inLayerCount, uint64_t inUsage, uint32_t inStride);
    ANativeWindowBuffer* getNativeBuffer() const;
    uint8_t _pad[512];
};
}
