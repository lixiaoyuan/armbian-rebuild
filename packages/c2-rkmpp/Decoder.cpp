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

bool Decoder::submitRaw(const uint8_t* data, size_t size, int64_t id, bool eos,
                        const OutputAnyCb& output) {
    return output && pump(data, size, id, eos, output, false);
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
        f.size / f.stride < uint64_t(f.rows) + f.height / 2) return false;
    return output(f);
}

bool Decoder::submit(const uint8_t* data, size_t size, int64_t id, bool eos,
                     const std::function<bool(const Frame&)>& output) {
    return output && pump(data, size, id, eos,
            [&](MppFrame frame) { return deliver(frame, output); }, false);
}

bool Decoder::submitNv15(const uint8_t* data, size_t size, int64_t id, bool eos,
                         const std::function<bool(const Nv15Frame&)>& output) {
    return output && pump(data, size, id, eos, [&](MppFrame frame) {
        MppBuffer buffer = mpp_frame_get_buffer(frame);
        if (!buffer) return mpp_frame_get_eos(frame) != 0;
        // Reject AFBC, tiled and alternate byte orders, even with the same base format.
        if (mpp_frame_get_fmt(frame) != MPP_FMT_YUV420SP_10BIT ||
            mpp_frame_get_errinfo(frame) || mpp_frame_get_discard(frame) ||
            mpp_frame_get_offset_x(frame) || mpp_frame_get_offset_y(frame)) return false;
        const uint32_t w = mpp_frame_get_width(frame), h = mpp_frame_get_height(frame);
        const uint32_t pitch = mpp_frame_get_hor_stride(frame), rows = mpp_frame_get_ver_stride(frame);
        const uint64_t uv = uint64_t(pitch) * rows;
        const int fd = mpp_buffer_get_fd(buffer);
        if (fd < 0 || !w || !h || w % 4 || h % 2 || rows < h ||
            uint64_t(w / 4) * 5 > pitch || uv > UINT32_MAX ||
            uv + uint64_t(pitch) * (h / 2) > mpp_buffer_get_size(buffer)) return false;
        if (mpp_buffer_inc_ref(buffer) != MPP_OK) return false;
        std::shared_ptr<void> owner(buffer, [](MppBuffer b) { mpp_buffer_put(b); });
        return output({owner, fd, w, h, pitch, uint32_t(uv), mpp_frame_get_pts(frame)});
    }, true);
}

bool Decoder::pump(const uint8_t* data, size_t size, int64_t id, bool eos,
                   const std::function<bool(MppFrame)>& deliverFrame, bool native) {
    if (!ctx_ || (size && !data) || (!size && !eos)) return false;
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
        // Pinned MPP starts CPU read access in decode_get_frame(). End it before
        // device handoff, or after the synchronous CPU callback for either format.
        MppBuffer buffer = mpp_frame_get_buffer(frame);
        const bool ready = !native || !buffer || mpp_buffer_sync_ro_end(buffer) == MPP_OK;
        bool accepted = false;
        if (ready) {
            if (change) {
                accepted = api_->control(ctx_, MPP_DEC_SET_INFO_CHANGE_READY, nullptr) == MPP_OK;
            } else {
                accepted = deliverFrame(frame);
            }
        }
        if (!native && buffer && mpp_buffer_sync_ro_end(buffer) != MPP_OK) accepted = false;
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
