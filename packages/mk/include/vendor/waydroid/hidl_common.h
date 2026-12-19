#pragma once
#include <android/hidl/base/1.0/IBase.h>
#define WAYDROID_HIDL_BASE_DECLS(CLS) \
    virtual bool isRemote() const override { return false; } \
    virtual ::android::hardware::Return<void> interfaceChain(interfaceChain_cb _hidl_cb) override; \
    virtual ::android::hardware::Return<void> debug(const ::android::hardware::hidl_handle& fd, const ::android::hardware::hidl_vec<::android::hardware::hidl_string>& options) override; \
    virtual ::android::hardware::Return<void> interfaceDescriptor(interfaceDescriptor_cb _hidl_cb) override; \
    virtual ::android::hardware::Return<void> getHashChain(getHashChain_cb _hidl_cb) override; \
    virtual ::android::hardware::Return<void> setHALInstrumentation() override; \
    virtual ::android::hardware::Return<bool> linkToDeath(const ::android::sp<::android::hardware::hidl_death_recipient>& recipient, uint64_t cookie) override; \
    virtual ::android::hardware::Return<void> ping() override; \
    virtual ::android::hardware::Return<void> getDebugInfo(getDebugInfo_cb _hidl_cb) override; \
    virtual ::android::hardware::Return<void> notifySyspropsChanged() override; \
    virtual ::android::hardware::Return<bool> unlinkToDeath(const ::android::sp<::android::hardware::hidl_death_recipient>& recipient) override; \
    static ::android::sp<CLS> getService(const std::string& serviceName = "default", bool getStub = false); \
    ::android::status_t registerAsService(const std::string& serviceName = "default");
