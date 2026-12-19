#include "Decoder.h"

#include <chrono>
#include <thread>

namespace rk {

static MppCodingType toMppCoding(Codec codec) {
    switch (codec) {
        case Codec::Avc:  return MPP_VIDEO_CodingAVC;
        case Codec::Hevc: return MPP_VIDEO_CodingHEVC;
        case Codec::Vp9:  return MPP_VIDEO_CodingVP9;
        case Codec::Av1:  return MPP_VIDEO_CodingAV1;
    }
    return MPP_VIDEO_CodingUnused;
}

Decoder::~Decoder() {
    if (ctx_) mpp_destroy(ctx_);
}

bool Decoder::open(Codec codec) {
    if (ctx_) return true;
    MppCodingType coding = toMppCoding(codec);
    if (coding == MPP_VIDEO_CodingUnused) return false;
    if (mpp_create(&ctx_, &api_) != MPP_OK) return false;
    // MPP defaults to whole access units, unsorted PTS and nonblocking queues.
    if (mpp_init(ctx_, MPP_CTX_DEC, coding) != MPP_OK) {
        mpp_destroy(ctx_);
        ctx_ = nullptr;
        return false;
    }
    return true;
}

bool Decoder::flush() {
    return ctx_ && api_->reset(ctx_) == MPP_OK;
}

static bool deliver(MppFrame frame, const std::function<bool(const Frame&)>& output) {
    MppBuffer buffer = mpp_frame_get_buffer(frame);
    if (!buffer) return mpp_frame_get_eos(frame) != 0;
    if (mpp_frame_get_errinfo(frame) || mpp_frame_get_discard(frame) ||
        (mpp_frame_get_fmt(frame) & MPP_FRAME_FMT_MASK) != MPP_FMT_YUV420SP) return false;

    Frame f{static_cast<const uint8_t*>(mpp_buffer_get_ptr(buffer)),
            mpp_buffer_get_size(buffer), mpp_frame_get_width(frame),
            mpp_frame_get_height(frame), mpp_frame_get_hor_stride(frame),
            mpp_frame_get_ver_stride(frame), mpp_frame_get_pts(frame)};
    if (!f.data || !f.width || !f.height || ((f.width | f.height) & 1) ||
        f.width > f.stride || f.height > f.rows ||
        f.size / f.stride < size_t(f.rows) + f.height / 2) return false;
    return output(f);
}

bool Decoder::submit(const uint8_t* data, size_t size, int64_t id, bool eos,
                     const std::function<bool(const Frame&)>& output) {
    if (!ctx_ || !output || (size && !data) || (!size && !eos)) return false;
    // MPP copies non-DMA packet bytes on successful enqueue, including CSD.
    MppPacket packet = nullptr;
    if (mpp_packet_init(&packet, const_cast<uint8_t*>(data), size) != MPP_OK) return false;
    mpp_packet_set_pts(packet, id);
    if (size && id == -1) mpp_packet_set_extra_data(packet);
    if (eos) mpp_packet_set_eos(packet);

    using Clock = std::chrono::steady_clock;
    const auto deadline = Clock::now() + std::chrono::seconds(2);
    bool sent = false;
    bool ok = false;
    while (Clock::now() < deadline) {
        if (!sent) {
            const auto ret = api_->decode_put_packet(ctx_, packet);
            if (ret != MPP_OK && ret != MPP_ERR_BUFFER_FULL) break;
            sent = ret == MPP_OK;
        }
        // Drain while the input queue is full. An unacknowledged resolution
        // change can stall the parser and prevent further enqueue attempts.
        MppFrame frame = nullptr;
        if (api_->decode_get_frame(ctx_, &frame) != MPP_OK) break;
        if (!frame) {
            if (sent && !eos) {
                ok = true;
                break;
            }
            std::this_thread::sleep_for(std::chrono::milliseconds(1));
            continue;
        }
        const bool change = mpp_frame_get_info_change(frame);
        const bool last = !change && mpp_frame_get_eos(frame);
        // Internal allocation keeps MPP responsible for replacing the pool.
        const bool accepted = change
                ? api_->control(ctx_, MPP_DEC_SET_INFO_CHANGE_READY, nullptr) == MPP_OK
                : deliver(frame, output);
        // Pinned MPP begins CPU read access inside decode_get_frame().
        if (auto buffer = mpp_frame_get_buffer(frame)) mpp_buffer_sync_ro_end(buffer);
        mpp_frame_deinit(&frame);
        if (!accepted) break;
        if (last) {
            ok = sent && eos;
            break;
        }
    }
    mpp_packet_deinit(&packet);
    return ok;
}

}  // namespace rk
