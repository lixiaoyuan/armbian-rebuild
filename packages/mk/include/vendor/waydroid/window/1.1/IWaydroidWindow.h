#pragma once
#include <vendor/waydroid/window/1.0/IWaydroidWindow.h>
namespace vendor::waydroid::window::V1_1 {
struct IWaydroidWindow : public ::vendor::waydroid::window::V1_0::IWaydroidWindow {
    virtual ::android::hardware::Return<void> setPointerCapture(const ::android::hardware::hidl_string& packageName, bool enabled) = 0;
    WAYDROID_HIDL_BASE_DECLS(IWaydroidWindow)
};
}
