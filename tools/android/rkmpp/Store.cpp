#include "Store.h"

#include <C2ComponentFactory.h>
#include <C2PlatformSupport.h>

#include <atomic>
#include <map>
#include <mutex>

extern "C" {
C2ComponentFactory* CreateCodec2FactoryByName(const char* name);
void DestroyCodec2Factory(C2ComponentFactory* factory);
}

namespace rk {
namespace {

constexpr char kStoreName[] = "rkmpp";

struct CodecEntry {
    const char* name;
    const char* mime;
};

constexpr CodecEntry kEntries[] = {
    {"c2.rkmpp.avc.decoder",  "video/avc"},
    {"c2.rkmpp.hevc.decoder", "video/hevc"},
    {"c2.rkmpp.vp9.decoder",  "video/x-vnd.on2.vp9"},
    {"c2.rkmpp.av1.decoder",  "video/av01"},
};

class RkMppComponentStore final : public C2ComponentStore {
public:
    RkMppComponentStore() : platform_(android::GetCodec2PlatformComponentStore()) {
        for (const auto& e : kEntries) {
            if (auto* f = CreateCodec2FactoryByName(e.name)) {
                factories_.emplace(e.name, f);
            }
        }
    }

    ~RkMppComponentStore() override {
        for (auto& kv : factories_) {
            if (kv.second) DestroyCodec2Factory(kv.second);
        }
        factories_.clear();
    }

    C2String getName() const override { return kStoreName; }

    c2_status_t createComponent(
            C2String name, std::shared_ptr<C2Component>* const component) override {
        if (!component) return C2_BAD_VALUE;
        component->reset();
        auto it = factories_.find(name);
        if (it == factories_.end()) return C2_NOT_FOUND;
        if (!it->second) return C2_NO_INIT;
        return it->second->createComponent(nextId_++, component);
    }

    c2_status_t createInterface(
            C2String name, std::shared_ptr<C2ComponentInterface>* const interface) override {
        if (!interface) return C2_BAD_VALUE;
        interface->reset();
        auto it = factories_.find(name);
        if (it == factories_.end()) return C2_NOT_FOUND;
        if (!it->second) return C2_NO_INIT;
        return it->second->createInterface(nextId_++, interface);
    }

    std::vector<std::shared_ptr<const C2Component::Traits>> listComponents() override {
        std::lock_guard<std::mutex> lock(mutex_);
        if (traits_.empty()) {
            for (const auto& e : kEntries) {
                auto t = std::make_shared<C2Component::Traits>();
                t->name = e.name;
                t->domain = C2Component::DOMAIN_VIDEO;
                t->kind = C2Component::KIND_DECODER;
                t->rank = 0;
                t->mediaType = e.mime;
                t->owner = kStoreName;
                traits_.push_back(std::move(t));
            }
        }
        return traits_;
    }

    c2_status_t copyBuffer(
            std::shared_ptr<C2GraphicBuffer> src,
            std::shared_ptr<C2GraphicBuffer> dst) override {
        return platform_ ? platform_->copyBuffer(std::move(src), std::move(dst)) : C2_OMITTED;
    }

    c2_status_t query_sm(
            const std::vector<C2Param*>& stackParams,
            const std::vector<C2Param::Index>& heapParamIndices,
            std::vector<std::unique_ptr<C2Param>>* const heapParams) const override {
        if (platform_) {
            return platform_->query_sm(stackParams, heapParamIndices, heapParams);
        }
        return stackParams.empty() && heapParamIndices.empty() ? C2_OK : C2_BAD_INDEX;
    }

    c2_status_t config_sm(
            const std::vector<C2Param*>& params,
            std::vector<std::unique_ptr<C2SettingResult>>* const failures) override {
        if (platform_) {
            return platform_->config_sm(params, failures);
        }
        return params.empty() ? C2_OK : C2_BAD_INDEX;
    }

    std::shared_ptr<C2ParamReflector> getParamReflector() const override {
        return platform_ ? platform_->getParamReflector() : nullptr;
    }

    c2_status_t querySupportedParams_nb(
            std::vector<std::shared_ptr<C2ParamDescriptor>>* const params) const override {
        if (platform_) return platform_->querySupportedParams_nb(params);
        if (params) params->clear();
        return C2_OK;
    }

    c2_status_t querySupportedValues_sm(
            std::vector<C2FieldSupportedValuesQuery>& fields) const override {
        if (platform_) return platform_->querySupportedValues_sm(fields);
        return fields.empty() ? C2_OK : C2_BAD_INDEX;
    }

private:
    std::shared_ptr<C2ComponentStore> platform_;
    std::map<C2String, C2ComponentFactory*> factories_;
    std::atomic<c2_node_id_t> nextId_{1};
    std::mutex mutex_;
    std::vector<std::shared_ptr<const C2Component::Traits>> traits_;
};

}  // namespace

std::shared_ptr<C2ComponentStore> CreateComponentStore() {
    return std::make_shared<RkMppComponentStore>();
}

}  // namespace rk
