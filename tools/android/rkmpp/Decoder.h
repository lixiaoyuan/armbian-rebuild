#pragma once

#include <cstddef>
#include <cstdint>
#include <functional>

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

private:
    MppCtx ctx_ = nullptr;
    MppApi* api_ = nullptr;
};

}  // namespace rk
