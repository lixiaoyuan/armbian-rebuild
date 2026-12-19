#pragma once
#include <vendor/waydroid/display/1.0/IWaydroidDisplay.h>
namespace vendor::waydroid::display::V1_1 {
struct IWaydroidDisplay : public ::vendor::waydroid::display::V1_0::IWaydroidDisplay {
    virtual ::android::hardware::Return<::android::hardware::graphics::composer::V2_1::Error> setLayerSize(uint32_t layer, uint32_t width, uint32_t height) = 0;
    virtual ::android::hardware::Return<::android::hardware::graphics::composer::V2_1::Error> setTargetLayerSize(uint32_t width, uint32_t height) = 0;
    WAYDROID_HIDL_BASE_DECLS(IWaydroidDisplay)
};
}
