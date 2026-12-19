// RK3588 lab client for Weston direct display. No GPU or conversion fallback.
#include "Decoder.h"
#include "linux-dmabuf-v1.h"
#include "weston-direct-display.h"
#include "viewporter.h"
#include "presentation-time.h"
#include "xdg-shell.h"
#include <drm_fourcc.h>
#include <chrono>
#include <cerrno>
#include <poll.h>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <thread>
#include <type_traits>
#include <vector>

namespace {
struct Slot { wl_buffer* buffer{}; rk::Nv15Frame frame{}; bool failed{}; } slots[4];
wl_compositor* compositor;
xdg_wm_base* shell;
wp_viewporter* viewporter;
wp_presentation* presentation;
unsigned presented, discarded, zeroCopy, released;
using Clock = std::chrono::steady_clock;

// This single-threaded client is the only reader of the default event queue.
template<class Done>
bool waitUntil(wl_display* display, const char* event, Done done) {
    const auto deadline = Clock::now() + std::chrono::seconds(5);
    pollfd fd{wl_display_get_fd(display), POLLIN, 0};
    for (;;) {
        if (wl_display_dispatch_pending(display) < 0) break;
        if (done()) return true;
        fd.events = POLLIN;
        if (wl_display_flush(display) < 0) {
            if (errno != EAGAIN) break;
            fd.events |= POLLOUT;
        }
        const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(deadline - Clock::now());
        if (ms.count() <= 0) {
            std::fprintf(stderr, "Timeout waiting for %s\n", event);
            return false;
        }
        if (poll(&fd, 1, static_cast<int>(ms.count())) < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (fd.revents & (POLLERR | POLLHUP | POLLNVAL)) {
            std::fprintf(stderr, "Disconnected waiting for %s\n", event);
            return false;
        }
        if ((fd.revents & POLLIN) && wl_display_dispatch(display) < 0) break;
    }
    std::perror(event);
    return false;
}
const wp_presentation_feedback_listener feedbackListener{
    [](void*, struct wp_presentation_feedback*, wl_output*){},
    [](void*, struct wp_presentation_feedback* f, uint32_t, uint32_t, uint32_t, uint32_t,
       uint32_t, uint32_t, uint32_t flags){
        ++presented;
        if (flags & WP_PRESENTATION_FEEDBACK_KIND_ZERO_COPY) ++zeroCopy;
        wp_presentation_feedback_destroy(f);
    },
    [](void*, struct wp_presentation_feedback* f){ ++discarded; wp_presentation_feedback_destroy(f); }
};
weston_direct_display_v1* direct;
zwp_linux_dmabuf_v1* dma;
bool configured, closed;
int width, height;
void global(void*, wl_registry* registry, uint32_t id, const char* name, uint32_t version) {
    auto bind = [&](auto& obj, const wl_interface& type, uint32_t required = 1) {
        if (version >= required && !std::strcmp(name, type.name))
            obj = static_cast<std::remove_reference_t<decltype(obj)>>(wl_registry_bind(registry, id, &type, required));
    };
    bind(compositor, wl_compositor_interface);
    bind(shell, xdg_wm_base_interface);
    bind(viewporter, wp_viewporter_interface);
    bind(presentation, wp_presentation_interface);
    bind(direct, weston_direct_display_v1_interface);
    // Earlier versions discard the explicit linear modifier required by KMS.
    bind(dma, zwp_linux_dmabuf_v1_interface, ZWP_LINUX_DMABUF_V1_MODIFIER_SINCE_VERSION);
}
const wl_registry_listener registryListener{global, [](void*, wl_registry*, uint32_t){}};
const xdg_wm_base_listener pingListener{[](void*, xdg_wm_base* s, uint32_t serial){xdg_wm_base_pong(s, serial);}};
const xdg_surface_listener configureListener{[](void*, xdg_surface* s, uint32_t serial){
    xdg_surface_ack_configure(s, serial);
    configured = true;
}};
const xdg_toplevel_listener topListener{
    [](void*, xdg_toplevel*, int32_t w, int32_t h, wl_array*){ width = w; height = h; },
    [](void*, xdg_toplevel*){closed = true;}, nullptr, nullptr};
const wl_buffer_listener releaseListener{[](void* data, wl_buffer* buffer){
    ++released;
    wl_buffer_destroy(buffer);
    *static_cast<Slot*>(data) = {};
}};
const zwp_linux_buffer_params_v1_listener importListener{
    [](void* data, zwp_linux_buffer_params_v1*, wl_buffer* b){
        static_cast<Slot*>(data)->buffer = b;
        wl_buffer_add_listener(b, &releaseListener, data);
    }, [](void* data, zwp_linux_buffer_params_v1*){
        static_cast<Slot*>(data)->failed = true;
        std::fprintf(stderr, "Weston rejected NV15\n");
    }};
}

int main(int argc, char** argv) {
    if (argc != 2) { std::fprintf(stderr, "usage: nv15_weston main10.aus (29.97 fps)\n"); return 2; }
    std::ifstream input(argv[1], std::ios::binary);
    rk::Decoder decoder;
    if (!input || !decoder.open(rk::Codec::Hevc)) return 1;
    auto display = wl_display_connect(nullptr);
    if (!display) return 1;
    auto registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registryListener, nullptr);
    if (wl_display_roundtrip(display) < 0 || !compositor || !shell || !viewporter || !presentation || !direct || !dma) return 1;
    xdg_wm_base_add_listener(shell, &pingListener, nullptr);
    auto surface = wl_compositor_create_surface(compositor);
    auto viewport = wp_viewporter_get_viewport(viewporter, surface);
    auto role = xdg_wm_base_get_xdg_surface(shell, surface);
    xdg_surface_add_listener(role, &configureListener, nullptr);
    auto top = xdg_surface_get_toplevel(role);
    xdg_toplevel_add_listener(top, &topListener, nullptr);
    xdg_toplevel_set_title(top, "RK3588 NV15 test");
    xdg_toplevel_set_fullscreen(top, nullptr);
    wl_surface_commit(surface);
    if (!waitUntil(display, "configure", []{ return configured || closed; }) || closed) return 1;
    int64_t sent = 0, queued = 0;
    Clock::time_point start;
    auto show = [&](const rk::Nv15Frame& frame) {
        if (closed || width <= 0 || height <= 0) return false;
        Slot* slot = nullptr;
        // Wait for compositor backpressure instead of failing on a full queue.
        if (!waitUntil(display, "free buffer slot", [&]{
            for (auto& s : slots) if (!s.buffer) { slot = &s; break; }
            return slot || closed;
        }) || closed) return false;
        slot->frame = frame;
        auto params = zwp_linux_dmabuf_v1_create_params(dma);
        zwp_linux_buffer_params_v1_add_listener(params, &importListener, slot);
        weston_direct_display_v1_enable(direct, params);
        zwp_linux_buffer_params_v1_add(params, frame.fd, 0, 0, frame.stride, 0, 0);
        zwp_linux_buffer_params_v1_add(params, frame.fd, 1, frame.uvOffset, frame.stride, 0, 0);
        zwp_linux_buffer_params_v1_create(params, frame.width, frame.height, DRM_FORMAT_NV15, 0);
        const bool imported = waitUntil(display, "NV15 import", [&]{
            return slot->buffer || slot->failed || closed;
        });
        zwp_linux_buffer_params_v1_destroy(params);
        if (!imported || !slot->buffer || closed) return false;
        if (!queued) start = Clock::now();
        std::this_thread::sleep_until(start + std::chrono::microseconds(queued * 1001000 / 30));
        wp_viewport_set_destination(viewport, width, height);
        wl_surface_attach(surface, slot->buffer, 0, 0);
        wl_surface_damage(surface, 0, 0, width, height);
        auto feedback = wp_presentation_feedback(presentation, surface);
        wp_presentation_feedback_add_listener(feedback, &feedbackListener, nullptr);
        wl_surface_commit(surface);
        ++queued;
        return waitUntil(display, "presentation", [&]{
            return presented + discarded >= queued || closed;
        }) && !closed;
    };
    bool ok = true;
    while (ok && !closed && input.peek() != EOF) {
        uint8_t b[4];
        if (!input.read(reinterpret_cast<char*>(b), 4)) { ok = false; break; }
        uint32_t n = b[0] | (b[1] << 8) | (b[2] << 16) | (uint32_t(b[3]) << 24);
        if (!n || n > 64 * 1024 * 1024) { ok = false; break; }
        std::vector<uint8_t> au(n);
        ok = input.read(reinterpret_cast<char*>(au.data()), n) &&
             decoder.submitNv15(au.data(), n, sent++, false, show);
    }
    ok = ok && !closed && !input.bad() && sent && decoder.submitNv15(nullptr, 0, sent, true, show);
    if (ok) std::this_thread::sleep_until(start + std::chrono::microseconds(queued * 1001000 / 30));
    wl_surface_attach(surface, nullptr, 0, 0);
    wl_surface_commit(surface);
    xdg_toplevel_destroy(top);
    xdg_surface_destroy(role);
    wp_viewport_destroy(viewport);
    wl_surface_destroy(surface);
    // A sync roundtrip may finish before the last KMS page flip releases the buffer.
    const bool drained = waitUntil(display, "wl_buffer.release", [&]{ return released == queued; });
    wl_display_disconnect(display);
    for (auto& s : slots) s = {};
    if (!ok) decoder.flush();
    std::printf("sent=%lld queued=%lld destination=%dx%d\n", (long long)sent, (long long)queued, width, height);
    std::printf("presented=%u discarded=%u zero_copy=%u released=%u\n",
                presented, discarded, zeroCopy, released);
    return ok && drained && queued == sent && presented == sent && !discarded &&
           zeroCopy == presented && released == queued ? 0 : 1;
}
