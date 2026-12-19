#include <SimpleC2Component.h>
#include <SimpleC2Interface.h>
#include <C2ComponentFactory.h>
#include <C2PlatformSupport.h>
#include <android/log.h>
#include <chrono>
#include <cstring>
#include "Copy.h"
#include "Decoder.h"

namespace {
using namespace android;

constexpr uint32_t kFlexible420 = 0x23;  // HAL_PIXEL_FORMAT_YCbCr_420_888
constexpr uint32_t kMinSize = 16;
constexpr uint32_t kMaxWidth = 4096;
constexpr uint32_t kMaxHeight = 2304;
constexpr uint32_t kMaxInputBytes = 16 * 1024 * 1024;
using Size = C2StreamPictureSizeInfo::output;

struct CodecDesc {
    const char* name;
    const char* mime;
    rk::Codec codec;
    bool sendCsd;
};

constexpr CodecDesc kCodecs[] = {
    {"c2.rkmpp.avc.decoder",  "video/avc",           rk::Codec::Avc,  true},
    {"c2.rkmpp.hevc.decoder", "video/hevc",          rk::Codec::Hevc, true},
    {"c2.rkmpp.vp9.decoder",  "video/x-vnd.on2.vp9", rk::Codec::Vp9,  false},
    {"c2.rkmpp.av1.decoder",  "video/av01",          rk::Codec::Av1,  false},
};

const CodecDesc* findCodec(const char* name) {
    if (!name) return nullptr;
    for (const auto& c : kCodecs) {
        if (std::strcmp(c.name, name) == 0) return &c;
    }
    return nullptr;
}

class Params final : public SimpleInterface<void>::BaseParams {
    std::shared_ptr<Size> size;
    std::shared_ptr<C2StreamProfileLevelInfo::input> profileLevel;
    std::shared_ptr<C2StreamPixelFormatInfo::output> format;
    std::shared_ptr<C2StreamMaxBufferSizeInfo::input> maxInput;
    static C2R validate(bool, C2P<Size>& p) {
        auto r = p.F(p.v.width).validatePossible(p.v.width);
        r.plus(p.F(p.v.height).validatePossible(p.v.height));
        return r;
    }
    static C2R validateProfileLevel(bool, C2P<C2StreamProfileLevelInfo::input>& p) {
        (void)p;
        return C2R::Ok();
    }
public:
    Params(const std::shared_ptr<C2ReflectorHelper>& helper, const CodecDesc& desc)
        : BaseParams(helper, desc.name, C2Component::KIND_DECODER,
                     C2Component::DOMAIN_VIDEO, desc.mime) {
        noPrivateBuffers(); noInputReferences(); noOutputReferences();
        noInputLatency(); noTimeStretch();
        addParameter(DefineParam(mActualOutputDelay, C2_PARAMKEY_OUTPUT_DELAY)
            .withConstValue(new C2PortActualDelayTuning::output(20)).build());
        addParameter(DefineParam(mAttrib, C2_PARAMKEY_COMPONENT_ATTRIBUTES)
            .withConstValue(new C2ComponentAttributesSetting(C2Component::ATTRIB_IS_TEMPORAL)).build());
        addParameter(DefineParam(size, C2_PARAMKEY_PICTURE_SIZE)
            .withDefault(new Size(0u, 640, 360))
            .withFields({
                C2F(size, width).inRange(kMinSize, kMaxWidth, 2),
                C2F(size, height).inRange(kMinSize, kMaxHeight, 2),
            })
            .withSetter(validate).build());
        if (desc.codec == rk::Codec::Avc) {
            addParameter(DefineParam(profileLevel, C2_PARAMKEY_PROFILE_LEVEL)
                .withDefault(new C2StreamProfileLevelInfo::input(
                    0u, C2Config::PROFILE_AVC_HIGH, C2Config::LEVEL_AVC_5_2))
                .withFields({
                    C2F(profileLevel, profile).oneOf({
                        C2Config::PROFILE_AVC_CONSTRAINED_BASELINE,
                        C2Config::PROFILE_AVC_BASELINE,
                        C2Config::PROFILE_AVC_MAIN,
                        C2Config::PROFILE_AVC_CONSTRAINED_HIGH,
                        C2Config::PROFILE_AVC_PROGRESSIVE_HIGH,
                        C2Config::PROFILE_AVC_HIGH,
                    }),
                    C2F(profileLevel, level).oneOf({
                        C2Config::LEVEL_AVC_1, C2Config::LEVEL_AVC_1B,
                        C2Config::LEVEL_AVC_1_1, C2Config::LEVEL_AVC_1_2, C2Config::LEVEL_AVC_1_3,
                        C2Config::LEVEL_AVC_2, C2Config::LEVEL_AVC_2_1, C2Config::LEVEL_AVC_2_2,
                        C2Config::LEVEL_AVC_3, C2Config::LEVEL_AVC_3_1, C2Config::LEVEL_AVC_3_2,
                        C2Config::LEVEL_AVC_4, C2Config::LEVEL_AVC_4_1, C2Config::LEVEL_AVC_4_2,
                        C2Config::LEVEL_AVC_5, C2Config::LEVEL_AVC_5_1, C2Config::LEVEL_AVC_5_2,
                    }),
                })
                .withSetter(validateProfileLevel).build());
        } else if (desc.codec == rk::Codec::Hevc) {
            addParameter(DefineParam(profileLevel, C2_PARAMKEY_PROFILE_LEVEL)
                .withDefault(new C2StreamProfileLevelInfo::input(
                    0u, C2Config::PROFILE_HEVC_MAIN, C2Config::LEVEL_HEVC_HIGH_5_1))
                .withFields({
                    C2F(profileLevel, profile).oneOf({
                        C2Config::PROFILE_HEVC_MAIN,
                        C2Config::PROFILE_HEVC_MAIN_STILL,
                    }),
                    C2F(profileLevel, level).oneOf({
                        C2Config::LEVEL_HEVC_MAIN_1, C2Config::LEVEL_HEVC_MAIN_2,
                        C2Config::LEVEL_HEVC_MAIN_2_1, C2Config::LEVEL_HEVC_MAIN_3,
                        C2Config::LEVEL_HEVC_MAIN_3_1, C2Config::LEVEL_HEVC_MAIN_4,
                        C2Config::LEVEL_HEVC_MAIN_4_1, C2Config::LEVEL_HEVC_MAIN_5,
                        C2Config::LEVEL_HEVC_MAIN_5_1, C2Config::LEVEL_HEVC_HIGH_5_1,
                    }),
                })
                .withSetter(validateProfileLevel).build());
        } else if (desc.codec == rk::Codec::Vp9) {
            addParameter(DefineParam(profileLevel, C2_PARAMKEY_PROFILE_LEVEL)
                .withDefault(new C2StreamProfileLevelInfo::input(
                    0u, C2Config::PROFILE_VP9_0, C2Config::LEVEL_VP9_5_1))
                .withFields({
                    C2F(profileLevel, profile).oneOf({C2Config::PROFILE_VP9_0}),
                    C2F(profileLevel, level).oneOf({
                        C2Config::LEVEL_VP9_1, C2Config::LEVEL_VP9_1_1,
                        C2Config::LEVEL_VP9_2, C2Config::LEVEL_VP9_2_1,
                        C2Config::LEVEL_VP9_3, C2Config::LEVEL_VP9_3_1,
                        C2Config::LEVEL_VP9_4, C2Config::LEVEL_VP9_4_1,
                        C2Config::LEVEL_VP9_5, C2Config::LEVEL_VP9_5_1, C2Config::LEVEL_VP9_5_2,
                    }),
                })
                .withSetter(validateProfileLevel).build());
        } else if (desc.codec == rk::Codec::Av1) {
            addParameter(DefineParam(profileLevel, C2_PARAMKEY_PROFILE_LEVEL)
                .withDefault(new C2StreamProfileLevelInfo::input(
                    0u, C2Config::PROFILE_AV1_0, C2Config::LEVEL_AV1_5_1))
                .withFields({
                    C2F(profileLevel, profile).oneOf({C2Config::PROFILE_AV1_0}),
                    C2F(profileLevel, level).oneOf({
                        C2Config::LEVEL_AV1_2, C2Config::LEVEL_AV1_2_1,
                        C2Config::LEVEL_AV1_3, C2Config::LEVEL_AV1_3_1,
                        C2Config::LEVEL_AV1_4, C2Config::LEVEL_AV1_4_1,
                        C2Config::LEVEL_AV1_5, C2Config::LEVEL_AV1_5_1, C2Config::LEVEL_AV1_5_2,
                    }),
                })
                .withSetter(validateProfileLevel).build());
        }
        addParameter(DefineParam(format, C2_PARAMKEY_PIXEL_FORMAT)
            .withConstValue(new C2StreamPixelFormatInfo::output(0u, kFlexible420)).build());
        addParameter(DefineParam(maxInput, C2_PARAMKEY_INPUT_MAX_BUFFER_SIZE)
            .withConstValue(new C2StreamMaxBufferSizeInfo::input(0u, kMaxInputBytes)).build());
    }
};

// MPP owns the source until the callback returns. Map the destination for CPU
// writes and delegate to the NEON / memcpy fast paths.
bool copyFrame(const rk::Frame& f, C2GraphicView& view, bool logLayout) {
    auto layout = view.layout();
    auto dst = view.data();
    if (!dst || layout.type != C2PlanarLayout::TYPE_YUV || layout.numPlanes != 3) return false;
    rk::PlaneSpec planes[3];
    for (unsigned i = 0; i < 3; ++i) {
        const auto& p = layout.planes[i];
        unsigned sub = i ? 2 : 1;
        if (!dst[i] || p.bitDepth != 8 || p.allocatedDepth != 8 || p.colInc < 1 ||
            p.rowInc < 1 || p.colSampling != sub || p.rowSampling != sub) return false;
        planes[i] = {p.colInc, p.rowInc};
    }
    auto t0 = logLayout ? std::chrono::steady_clock::now() : std::chrono::steady_clock::time_point{};
    bool ok = rk::copyNv12ToPlanar(f, dst, planes);
    if (logLayout && ok) {
        auto us = std::chrono::duration_cast<std::chrono::microseconds>(
                std::chrono::steady_clock::now() - t0).count();
        ptrdiff_t uvDiff = dst[2] - dst[1];
        __android_log_print(ANDROID_LOG_INFO, "c2-rkmpp-copy",
                            "%ux%u srcStride=%u dstRow=%d/%d/%d col=%d/%d/%d uvDiff=%td copy=%lldus",
                            f.width, f.height, f.stride,
                            planes[0].rowInc, planes[1].rowInc, planes[2].rowInc,
                            planes[0].colInc, planes[1].colInc, planes[2].colInc,
                            uvDiff, static_cast<long long>(us));
    }
    return ok;
}

class VideoDec final : public SimpleC2Component {
    CodecDesc desc_;
    std::unique_ptr<rk::Decoder> decoder;
    uint32_t width = 0, height = 0;
    bool ended = false;
    c2_status_t onInit() override {
        decoder = std::make_unique<rk::Decoder>();
        return decoder->open(desc_.codec) ? C2_OK : C2_NO_INIT;
    }
    c2_status_t onFlush_sm() override {
        width = height = 0;
        ended = false;
        return !decoder || decoder->flush() ? C2_OK : C2_CORRUPTED;
    }
    c2_status_t onStop() override { return onFlush_sm(); }
    void onReset() override { onStop(); }
    void onRelease() override { decoder.reset(); }
    using Work = std::unique_ptr<C2Work>;
    static void complete(const Work& work, bool eos) {
        auto& out = work->worklets.front()->output;
        out.ordinal = work->input.ordinal;
        out.flags = eos ? C2FrameData::FLAG_END_OF_STREAM : C2FrameData::flags_t(0);
        work->workletsProcessed = 1;
    }
    bool emit(const rk::Frame& f, const std::shared_ptr<C2BlockPool>& pool, const Work& current) {
        if (!pool || f.width < kMinSize || f.width > kMaxWidth ||
            f.height < kMinSize || f.height > kMaxHeight ||
            ((f.width | f.height) & 1)) return false;
        std::shared_ptr<C2GraphicBlock> block;
        C2MemoryUsage usage = {C2MemoryUsage::CPU_READ, C2MemoryUsage::CPU_WRITE};
        if (pool->fetchGraphicBlock(f.width, f.height, kFlexible420, usage, &block) != C2_OK) return false;
        bool changed = f.width != width || f.height != height;
        {
            C2GraphicView view = block->map().get();
            if (view.error() || !copyFrame(f, view, changed)) return false;
        }
        Size size(0u, f.width, f.height);
        if (changed) {
            std::vector<std::unique_ptr<C2SettingResult>> errors;
            if (intf()->config_vb({&size}, C2_MAY_BLOCK, &errors) != C2_OK || !errors.empty()) return false;
            width = f.width; height = f.height;
        }
        auto fill = [&](const Work& w) {
            auto& out = w->worklets.front()->output;
            if (changed) out.configUpdate.push_back(C2Param::Copy(size));
            out.buffers.push_back(createGraphicBuffer(block, C2Rect(f.width, f.height)));
            complete(w, false);
        };
        if (current && current->input.ordinal.frameIndex.peeku() == uint64_t(f.id)) fill(current);
        else finish(f.id, fill);
        return true;
    }
    void process(const Work& w, const std::shared_ptr<C2BlockPool>& pool) override {
        w->result = C2_OK;
        w->workletsProcessed = 0;
        const auto flags = w->input.flags;
        bool eos = flags & C2FrameData::FLAG_END_OF_STREAM;
        bool csd = flags & C2FrameData::FLAG_CODEC_CONFIG;
        const auto& buffers = w->input.buffers;
        auto send = [&](const uint8_t* data, size_t n) {
            int64_t id = csd ? int64_t(-1) : int64_t(w->input.ordinal.frameIndex.peeku());
            return decoder->submit(data, n, id, eos,
                [&](const rk::Frame& f) { return emit(f, pool, w); });
        };
        if (ended || !decoder) w->result = C2_BAD_STATE;
        else if (csd && !desc_.sendCsd) {
            // MP4 vpcC/av1C boxes are not raw bitstreams; skip CSD for VP9/AV1.
            if (eos && !send(nullptr, 0)) w->result = C2_CORRUPTED;
        } else if (buffers.empty()) {
            if (eos && !send(nullptr, 0)) w->result = C2_CORRUPTED;
        } else if (buffers.size() != 1 || !buffers[0] || buffers[0]->data().linearBlocks().size() != 1) {
            w->result = C2_BAD_VALUE;
        } else {
            C2ReadView input = buffers[0]->data().linearBlocks().front().map().get();
            if (input.error()) w->result = input.error();
            else if (!send(input.data(), input.capacity())) w->result = C2_CORRUPTED;
        }
        if (eos || csd || buffers.empty() || w->result != C2_OK) complete(w, eos && w->result == C2_OK);
        ended |= eos || w->result != C2_OK;
    }
    c2_status_t drain(uint32_t mode, const std::shared_ptr<C2BlockPool>& pool) override {
        if (mode == NO_DRAIN) return C2_OK;
        if (mode == DRAIN_CHAIN) return C2_OMITTED;
        if (!decoder || ended) return C2_BAD_STATE;
        if (!decoder->submit(nullptr, 0, -1, true,
                [&](const rk::Frame& f) { return emit(f, pool, nullptr); })) return C2_CORRUPTED;
        if (mode == DRAIN_COMPONENT_WITH_EOS) { ended = true; return C2_OK; }
        return onFlush_sm();
    }
public:
    VideoDec(const std::shared_ptr<C2ComponentInterface>& iface, const CodecDesc& desc)
        : SimpleC2Component(iface), desc_(desc) {}
};

class Factory final : public C2ComponentFactory {
    CodecDesc desc_;
    std::shared_ptr<C2ReflectorHelper> helper = std::static_pointer_cast<C2ReflectorHelper>(
            GetCodec2PlatformComponentStore()->getParamReflector());
public:
    explicit Factory(const CodecDesc& desc) : desc_(desc) {}
    c2_status_t createInterface(c2_node_id_t id, std::shared_ptr<C2ComponentInterface>* out,
                                InterfaceDeleter deleter) override {
        out->reset(new SimpleInterface<Params>(
                desc_.name, id, std::make_shared<Params>(helper, desc_)), deleter);
        return C2_OK;
    }
    c2_status_t createComponent(c2_node_id_t id, std::shared_ptr<C2Component>* out,
                                ComponentDeleter deleter) override {
        auto iface = std::make_shared<SimpleInterface<Params>>(
                desc_.name, id, std::make_shared<Params>(helper, desc_));
        out->reset(new VideoDec(iface, desc_), deleter);
        return C2_OK;
    }
};

}  // namespace

extern "C" C2ComponentFactory* CreateCodec2FactoryByName(const char* name) {
    const CodecDesc* desc = findCodec(name);
    return desc ? new Factory(*desc) : nullptr;
}
extern "C" C2ComponentFactory* CreateCodec2Factory() {
    return CreateCodec2FactoryByName("c2.rkmpp.avc.decoder");
}
extern "C" void DestroyCodec2Factory(C2ComponentFactory* factory) { delete factory; }
