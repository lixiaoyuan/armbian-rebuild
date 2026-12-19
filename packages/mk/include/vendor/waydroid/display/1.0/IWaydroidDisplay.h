#pragma once
#include <vendor/waydroid/hidl_common.h>
#include <android/hardware/graphics/composer/2.1/types.h>
namespace vendor::waydroid::display::V1_0 {
struct IWaydroidDisplay : public ::android::hidl::base::V1_0::IBase {
    virtual ::android::hardware::Return<::android::hardware::graphics::composer::V2_1::Error> setLayerName(uint32_t layer, const ::android::hardware::hidl_string& name) = 0;
    virtual ::android::hardware::Return<::android::hardware::graphics::composer::V2_1::Error> setLayerHandleInfo(uint32_t layer, uint32_t format, uint32_t stride) = 0;
    virtual ::android::hardware::Return<::android::hardware::graphics::composer::V2_1::Error> setTargetLayerHandleInfo(uint32_t format, uint32_t stride) = 0;
    WAYDROID_HIDL_BASE_DECLS(IWaydroidDisplay)
};
}
