#pragma once
#include <vendor/waydroid/hidl_common.h>
namespace vendor::waydroid::window::V1_0 {
struct IWaydroidWindow : public ::android::hidl::base::V1_0::IBase {
    virtual ::android::hardware::Return<bool> minimize(const ::android::hardware::hidl_string& packageName) = 0;
    WAYDROID_HIDL_BASE_DECLS(IWaydroidWindow)
};
}
