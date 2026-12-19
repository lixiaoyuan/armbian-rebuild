#pragma once
#include <vendor/waydroid/window/1.1/IWaydroidWindow.h>
namespace vendor::waydroid::window::V1_2 {
struct IWaydroidWindow : public ::vendor::waydroid::window::V1_1::IWaydroidWindow {
    virtual ::android::hardware::Return<void> setIdleInhibit(const ::android::hardware::hidl_string& taskID, bool enabled) = 0;
    WAYDROID_HIDL_BASE_DECLS(IWaydroidWindow)
};
}
