// Input records: little-endian uint32 length followed by an Annex B AVC AU.
#include "Decoder.h"

#include <cstdio>
#include <fstream>
#include <set>
#include <vector>

// A parameter-set-only record must not consume an output frame.
static bool hasPicture(const std::vector<uint8_t>& au) {
    for (size_t i = 3; i < au.size(); ++i) {
        if (!au[i - 3] && !au[i - 2] && au[i - 1] == 1) {
            unsigned type = au[i] & 31;
            if (type >= 1 && type <= 5) return true;
        }
    }
    return false;
}

int main(int argc, char** argv) {
    if (argc != 3) {
        std::fprintf(stderr, "usage: decoder_test input.aus output.nv12\n");
        return 2;
    }
    std::ifstream in(argv[1], std::ios::binary);
    std::ofstream out(argv[2], std::ios::binary);
    rk::Decoder decoder;
    if (!in || !out || !decoder.open()) return 1;
    std::set<int64_t> pending;
    int64_t id = 0;
    auto write = [&](const rk::Frame& f) {
        if (!pending.erase(f.id)) return false;
        for (unsigned plane = 0; plane < 2; ++plane) {
            const auto* src = f.data + size_t(plane) * f.stride * f.rows;
            for (uint32_t y = 0; y < (f.height >> plane); ++y) {
                out.write(reinterpret_cast<const char*>(src + size_t(y) * f.stride), f.width);
            }
        }
        std::printf("%lld\n", static_cast<long long>(f.id));
        return out.good();
    };
    while (in.peek() != EOF) {
        uint8_t b[4];
        if (!in.read(reinterpret_cast<char*>(b), 4)) return 2;
        uint32_t n = b[0] | (b[1] << 8) | (b[2] << 16) | (uint32_t(b[3]) << 24);
        if (!n || n > 64 * 1024 * 1024) return 2;
        std::vector<uint8_t> au(n);
        if (!in.read(reinterpret_cast<char*>(au.data()), n)) return 2;
        if (hasPicture(au)) pending.insert(id);
        if (!decoder.submit(au.data(), n, id++, false, write)) return 1;
    }
    if (in.bad() || !id || !decoder.submit(nullptr, 0, id, true, write)) return 1;
    out.close();
    return out && pending.empty() && decoder.flush() ? 0 : 1;
}
