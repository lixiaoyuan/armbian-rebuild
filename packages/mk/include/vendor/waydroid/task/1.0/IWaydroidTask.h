#pragma once
#include <vendor/waydroid/hidl_common.h>
namespace vendor::waydroid::task::V1_0 {
struct IWaydroidTask : public ::android::hidl::base::V1_0::IBase {
    virtual ::android::hardware::Return<void> setFocusedTask(uint32_t taskID) = 0;
    virtual ::android::hardware::Return<void> removeTask(uint32_t taskID) = 0;
    virtual ::android::hardware::Return<void> removeAllVisibleRecentTasks() = 0;
    using getAppName_cb = std::function<void(const ::android::hardware::hidl_string& name)>;
    virtual ::android::hardware::Return<void> getAppName(const ::android::hardware::hidl_string& packageName, getAppName_cb _hidl_cb) = 0;
    WAYDROID_HIDL_BASE_DECLS(IWaydroidTask)
};
}
