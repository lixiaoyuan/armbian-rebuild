#pragma once
#include <android-base/unique_fd.h>
#include <cutils/native_handle.h>
#include <ui/Rect.h>
#include <utils/Errors.h>
#include <utils/Singleton.h>
namespace android {
class GraphicBufferMapper : public Singleton<GraphicBufferMapper> {
public:
    GraphicBufferMapper();
    status_t lock(buffer_handle_t handle, uint32_t usage, const Rect& bounds, void** vaddr);
    status_t unlock(buffer_handle_t handle, base::unique_fd* outFence = nullptr);
    static GraphicBufferMapper& get() { return getInstance(); }
};
}
