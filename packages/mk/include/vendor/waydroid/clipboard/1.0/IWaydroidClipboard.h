#pragma once
#include <vendor/waydroid/hidl_common.h>
namespace vendor::waydroid::clipboard::V1_0 {
struct IWaydroidClipboard : public ::android::hidl::base::V1_0::IBase {
    virtual ::android::hardware::Return<void> sendClipboardData(const ::android::hardware::hidl_string& value) = 0;
    using getClipboardData_cb = std::function<void(const ::android::hardware::hidl_string& value)>;
    virtual ::android::hardware::Return<void> getClipboardData(getClipboardData_cb _hidl_cb) = 0;
    WAYDROID_HIDL_BASE_DECLS(IWaydroidClipboard)
};
}
