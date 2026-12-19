// Linux RK3588 integration test. Register actual MPP buffers, never modeset.
#include "Decoder.h"
#include <drm_fourcc.h>
#include <xf86drm.h>
#include <xf86drmMode.h>
#include <fcntl.h>
#include <linux/dma-buf.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <cerrno>
#include <unistd.h>
#include <cstdio>
#include <fstream>
#include <set>
#include <vector>

// ffmpeg -i input.mkv -map 0:v:0 -frames:v 1 -pix_fmt yuv420p10le -f rawvideo first.yuv
static bool compareSamples(const rk::Nv15Frame& f, const uint8_t* data, const uint8_t* ref) {
    const size_t pixels = size_t(f.width) * f.height;
    size_t differences = 0;
    for (unsigned plane = 0; plane < 3; ++plane) {
        const unsigned w = plane ? f.width / 2 : f.width;
        const unsigned h = plane ? f.height / 2 : f.height;
        for (unsigned y = 0; y < h; ++y) {
            const auto row = data + (plane ? f.uvOffset : 0) + size_t(y) * f.stride;
            for (unsigned x = 0; x < w; ++x, ref += 2) {
                // NV15 packs four little-endian 10-bit samples in five bytes.
                const size_t i = plane ? 2 * x + plane - 1 : x;
                const auto p = row + i + i / 4;
                const unsigned value = ((p[0] | (p[1] << 8)) >> (2 * (i % 4))) & 1023;
                const unsigned expected = ref[0] | (ref[1] << 8);
                if (value != expected && ++differences == 1)
                    std::fprintf(stderr, "%c[%u,%u] NV15=%u reference=%u\n",
                                 "YUV"[plane], x, y, value, expected);
            }
        }
    }
    std::printf("first frame samples=%zu diff=%zu\n", pixels + pixels / 2, differences);
    return differences == 0;
}

static bool syncRead(int fd, uint64_t phase) {
    dma_buf_sync sync{DMA_BUF_SYNC_READ | phase};
    while (ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync) < 0) {
        if (errno == EINTR || errno == EAGAIN) continue;
        std::perror("DMA_BUF_IOCTL_SYNC READ");
        return false;
    }
    return true;
}

static bool compareFirst(const rk::Nv15Frame& f, const char* path) {
    // submitNv15 already validated pitch, offsets and the backing buffer size.
    const uint64_t length = f.uvOffset + uint64_t(f.stride) * (f.height / 2);
    const uint64_t bytes = uint64_t(f.width) * f.height * 3;
    std::ifstream input(path, std::ios::binary | std::ios::ate);
    if (length > SIZE_MAX || bytes > SIZE_MAX || !input || input.tellg() != std::streamoff(bytes)) {
        std::fprintf(stderr, "Expected one %ux%u yuv420p10le frame in %s\n", f.width, f.height, path);
        return false;
    }
    std::vector<uint8_t> ref(bytes);
    if (!input.seekg(0).read(reinterpret_cast<char*>(ref.data()), bytes)) {
        std::fprintf(stderr, "Cannot read %s\n", path);
        return false;
    }
    void* data = mmap(nullptr, length, PROT_READ, MAP_SHARED, f.fd, 0);
    if (data == MAP_FAILED) { std::perror("mmap NV15"); return false; }
    bool ok = syncRead(f.fd, DMA_BUF_SYNC_START);
    if (ok) {
        ok = compareSamples(f, static_cast<const uint8_t*>(data), ref.data());
        if (!syncRead(f.fd, DMA_BUF_SYNC_END)) ok = false;
    }
    if (munmap(data, length)) { std::perror("munmap NV15"); return false; }
    return ok;
}

int main(int argc, char** argv) {
    if (argc != 3 && argc != 4) {
        std::fprintf(stderr, "usage: nv15_test main10.aus /dev/dri/card0 [first.yuv]\n");
        return 2;
    }
    std::ifstream input(argv[1], std::ios::binary);
    int card = open(argv[2], O_RDWR | O_CLOEXEC);
    if (card < 0) { std::perror("open DRM"); return 1; }
    rk::Decoder decoder;
    if (!input || !decoder.open(rk::Codec::Hevc)) return 1;
    std::set<int64_t> pending;
    rk::Nv15Frame previous{};
    int64_t sent = 0, imported = 0;
    auto output = [&](const rk::Nv15Frame& f) {
        if (!pending.erase(f.id) || f.fd < 0 || !f.owner) return false;
        if (!imported && argc == 4 && !compareFirst(f, argv[3])) return false;
        // Keep the previous lease beyond its callback. A duplicate FD alone
        // does not stop MPP from reusing the backing store.
        if (previous.owner && (previous.owner == f.owner || fcntl(previous.fd, F_GETFD) < 0))
            return false;
        uint32_t handles[4]{}, fb = 0;
        if (drmPrimeFDToHandle(card, f.fd, handles)) { std::perror("PRIME import"); return false; }
        handles[1] = handles[0];
        uint32_t pitch[4]{f.stride, f.stride}, offsets[4]{0, f.uvOffset};
        int ret = drmModeAddFB2(card, f.width, f.height, DRM_FORMAT_NV15,
                                handles, pitch, offsets, &fb, 0);
        if (ret) std::perror("AddFB2 NV15");
        if (drmCloseBufferHandle(card, handles[0])) { std::perror("GEM close"); return false; }
        if (ret) return false;
        if (!imported) std::printf("NV15 %ux%u stride=%u UV=%u FB=%u\n",
                                   f.width, f.height, f.stride, f.uvOffset, fb);
        if (drmModeRmFB(card, fb)) { std::perror("RmFB"); return false; }
        previous = f;
        ++imported;
        return true;
    };
    while (input.peek() != EOF) {
        uint8_t b[4];
        if (!input.read(reinterpret_cast<char*>(b), 4)) return 2;
        uint32_t n = b[0] | (b[1] << 8) | (b[2] << 16) | (uint32_t(b[3]) << 24);
        if (!n || n > 64 * 1024 * 1024) return 2;
        std::vector<uint8_t> au(n);
        if (!input.read(reinterpret_cast<char*>(au.data()), n)) return 2;
        pending.insert(sent);
        if (!decoder.submitNv15(au.data(), n, sent++, false, output)) return 1;
    }
    if (input.bad() || !sent || !decoder.submitNv15(nullptr, 0, sent, true, output)) return 1;
    previous = {};
    close(card);
    std::printf("sent=%lld imported=%lld pending=%zu EOS\n", (long long)sent,
                (long long)imported, pending.size());
    return sent == imported && pending.empty() && decoder.flush() ? 0 : 1;
}
