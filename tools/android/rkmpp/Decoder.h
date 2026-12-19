#pragma once

#include <cstddef>
#include <cstdint>
#include <functional>
#include <memory>

#include <rk_mpi.h>

namespace rk {

enum class Codec {
    Avc,
    Hevc,
    Vp9,
    Av1,
};

// Borrowed NV12. UV starts at stride * rows. Valid only inside output().
struct Frame {
    const uint8_t* data;
    size_t size;
    uint32_t width, height, stride, rows;
    int64_t id;
};

// Linear DRM NV15, one DMA-BUF for both planes. Borrow fd from owner. Keep a
// copy of this lease until the consumer release fence signals, then drop it
// before resetting/destroying the decoder. Never close the borrowed fd.
struct Nv15Frame {
    std::shared_ptr<void> owner;
    int fd;
    uint32_t width, height, stride, uvOffset;
    int64_t id;
};

class Decoder {
public:
    Decoder() = default;
    ~Decoder();
    Decoder(const Decoder&) = delete;
    Decoder& operator=(const Decoder&) = delete;

    bool open(Codec codec = Codec::Avc);
    bool flush();
    // Serialize calls. Supply one access unit or codec configuration.
    // Use id -1 for codec configuration to request MPP replay after reset.
    // EOS may be empty and waits for all delayed pictures before returning.
    bool submit(const uint8_t* data, size_t size, int64_t id, bool eos,
                const std::function<bool(const Frame&)>& output);

    // Use for the entire stream, including EOS. Reject incompatible layouts.
    bool submitNv15(const uint8_t* data, size_t size, int64_t id, bool eos,
                    const std::function<bool(const Nv15Frame&)>& output);

    // Borrow the frame inside MPP's CPU read interval. The callback must finish
    // reading before returning and must not issue its own buffer sync calls.
    using OutputAnyCb = std::function<bool(MppFrame)>;
    bool submitRaw(const uint8_t* data, size_t size, int64_t id, bool eos,
                   const OutputAnyCb& output);

private:
    bool pump(const uint8_t* data, size_t size, int64_t id, bool eos,
              const std::function<bool(MppFrame)>& deliverFrame, bool native);
    MppCtx ctx_ = nullptr;
    MppApi* api_ = nullptr;
};

}  // namespace rk
