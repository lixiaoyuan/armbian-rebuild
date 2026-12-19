#pragma once
#include <vendor/waydroid/display/1.1/IWaydroidDisplay.h>
namespace vendor::waydroid::display::V1_2 {
struct IWaydroidDisplay : public ::vendor::waydroid::display::V1_1::IWaydroidDisplay {
    virtual ::android::hardware::Return<::android::hardware::graphics::composer::V2_1::Error> setMouseMetadata(uint32_t layer, int32_t style, float hotspotX, float hotspotY) = 0;
    WAYDROID_HIDL_BASE_DECLS(IWaydroidDisplay)
};
}
