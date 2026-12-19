#include "Store.h"

#include <android/log.h>
#include <utils/Errors.h>
#include <utils/RefBase.h>
#include <utils/StrongPointer.h>

#include <cstddef>
#include <new>
#include <string>

namespace android {
namespace hardware {

void configureRpcThreadpool(size_t maxThreads, bool callerWillJoin);
void joinRpcThreadpool();

namespace media {
namespace c2 {
namespace V1_2 {

struct IComponentStore : virtual public ::android::RefBase {
    status_t registerAsService(const std::string& serviceName = "default");
};

namespace utils {

// Matches libcodec2_hidl@1.2.so complete-object constructor & size (0x120 bytes
// verified against vendor android.hardware.media.c2-ffmpeg-service on Android 16).
struct ComponentStore : public IComponentStore {
    explicit ComponentStore(const std::shared_ptr<C2ComponentStore>& store);
    alignas(8) unsigned char opaque_[0x120];
};

}  // namespace utils
}  // namespace V1_2
}  // namespace c2
}  // namespace media
}  // namespace hardware
}  // namespace android

int main() {
    constexpr char kTag[] = "c2-rkmpp-service";
    __android_log_print(ANDROID_LOG_INFO, kTag, "starting RKMPP Codec2 HIDL 1.2 service");

    android::hardware::configureRpcThreadpool(8, true /* callerWillJoin */);

    auto c2Store = rk::CreateComponentStore();
    if (!c2Store) {
        __android_log_print(ANDROID_LOG_ERROR, kTag, "failed to create C2ComponentStore");
        return 1;
    }

    // Allocate exact 0x120 bytes expected by libcodec2_hidl@1.2.so ComponentStore.
    void* mem = ::operator new(0x120);
    auto* raw = new (mem) android::hardware::media::c2::V1_2::utils::ComponentStore(c2Store);
    android::sp<android::hardware::media::c2::V1_2::IComponentStore> service(raw);

    android::status_t status = service->registerAsService("rkmpp");
    if (status != android::OK) {
        __android_log_print(ANDROID_LOG_ERROR, kTag,
                            "registerAsService(\"rkmpp\") failed: %d", status);
        return 2;
    }

    __android_log_print(ANDROID_LOG_INFO, kTag,
                        "registered android.hardware.media.c2@1.2::IComponentStore/rkmpp");
    android::hardware::joinRpcThreadpool();
    return 0;
}
