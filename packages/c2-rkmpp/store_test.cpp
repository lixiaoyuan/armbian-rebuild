#include "Store.h"

#include <C2Config.h>
#include <cstdio>
#include <cstring>

struct ExpectedCodec {
    const char* name;
    const char* mime;
};

int main() {
    auto store = rk::CreateComponentStore();
    if (!store || store->getName() != "rkmpp") {
        std::fprintf(stderr, "FAIL: bad store name\n");
        return 1;
    }

    const ExpectedCodec expected[] = {
        {"c2.rkmpp.avc.decoder", "video/avc"},
        {"c2.rkmpp.hevc.decoder", "video/hevc"},
        {"c2.rkmpp.vp9.decoder", "video/x-vnd.on2.vp9"},
        {"c2.rkmpp.av1.decoder", "video/av01"},
    };

    auto traits = store->listComponents();
    if (traits.size() != 4) {
        std::fprintf(stderr, "FAIL: expected 4 components, got %zu\n", traits.size());
        return 2;
    }

    for (size_t i = 0; i < 4; ++i) {
        if (!traits[i] ||
            traits[i]->name != expected[i].name ||
            traits[i]->domain != C2Component::DOMAIN_VIDEO ||
            traits[i]->kind != C2Component::KIND_DECODER ||
            traits[i]->mediaType != expected[i].mime) {
            std::fprintf(stderr, "FAIL: bad traits at index %zu\n", i);
            return 3;
        }

        std::shared_ptr<C2ComponentInterface> intf;
        if (store->createInterface(expected[i].name, &intf) != C2_OK || !intf ||
            intf->getName() != expected[i].name) {
            std::fprintf(stderr, "FAIL: createInterface failed for %s\n", expected[i].name);
            return 4;
        }

        // Verify 4K (3840x2160) picture size is accepted by each decoder interface.
        C2StreamPictureSizeInfo::output size4k(0u, 3840, 2160);
        std::vector<std::unique_ptr<C2SettingResult>> errors;
        if (intf->config_vb({&size4k}, C2_MAY_BLOCK, &errors) != C2_OK || !errors.empty()) {
            std::fprintf(stderr, "FAIL: 4K config rejected for %s\n", expected[i].name);
            return 5;
        }

        std::shared_ptr<C2Component> comp;
        if (store->createComponent(expected[i].name, &comp) != C2_OK || !comp ||
            comp->intf()->getName() != expected[i].name) {
            std::fprintf(stderr, "FAIL: createComponent failed for %s\n", expected[i].name);
            return 6;
        }
        comp->release();
    }

    std::shared_ptr<C2Component> missing;
    if (store->createComponent("c2.rkmpp.unknown.decoder", &missing) != C2_NOT_FOUND || missing) {
        std::fprintf(stderr, "FAIL: unknown component should return C2_NOT_FOUND\n");
        return 7;
    }
    if (!store->getParamReflector()) {
        std::fprintf(stderr, "FAIL: missing param reflector\n");
        return 8;
    }
    std::printf("store OK: %s (4 codecs, 4K verified)\n", store->getName().c_str());
    return 0;
}
