#include <C2ComponentFactory.h>
#include <cstdio>
#include <dlfcn.h>

int main() {
    auto lib = dlopen("libcodec2_rkmpp.so", RTLD_NOW | RTLD_LOCAL);
    if (!lib) { fprintf(stderr, "%s\n", dlerror()); return 1; }
    auto create = reinterpret_cast<C2ComponentFactory::CreateCodec2FactoryFunc>(
            dlsym(lib, "CreateCodec2Factory"));
    auto destroy = reinterpret_cast<C2ComponentFactory::DestroyCodec2FactoryFunc>(
            dlsym(lib, "DestroyCodec2Factory"));
    if (!create || !destroy) return 2;
    auto factory = create();
    std::shared_ptr<C2ComponentInterface> intf;
    std::shared_ptr<C2Component> component;
    if (!factory || factory->createInterface(1, &intf) != C2_OK || !intf ||
        intf->getName() != "c2.rkmpp.avc.decoder" ||
        factory->createComponent(2, &component) != C2_OK || !component ||
        component->intf()->getName() != intf->getName()) return 3;
    printf("factory OK: %s\n", intf->getName().c_str());
    component->release();
    component.reset();
    intf.reset();
    destroy(factory);
    return 0;
}
