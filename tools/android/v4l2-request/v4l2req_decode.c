/*
 * Standalone Android ARM64 V4L2 Stateless Request decode verifier.
 *
 * Strictly verifies FFmpeg V4L2 Request hwaccel (AV_HWDEVICE_TYPE_DRM +
 * AV_PIX_FMT_DRM_PRIME) with NO silent fallback to software decoding.
 * Also supports --sw mode to generate a reference I420 checksum/dump.
 */

#include <errno.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/avutil.h>
#include <libavutil/hwcontext.h>
#include <libavutil/log.h>
#include <libavutil/pixdesc.h>

typedef struct DecodeState {
    int hw_mode;
    int hw_format_selected;
    int max_frames;
    int frames;
    uint64_t total_bytes;
    uint64_t fnv1a;
    FILE *dump_fp;
    AVFrame *sw_frame;
    uint8_t *u_row;
    uint8_t *v_row;
    int uv_row_cap;
    enum AVPixelFormat last_hw_fmt;
    enum AVPixelFormat last_sw_fmt;
    int last_w;
    int last_h;
} DecodeState;

static double now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec / 1e6;
}

static uint64_t fnv1a_update(uint64_t h, const uint8_t *data, size_t len)
{
    for (size_t i = 0; i < len; i++) {
        h ^= (uint64_t)data[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static int emit_bytes(DecodeState *st, const uint8_t *data, size_t len)
{
    st->fnv1a = fnv1a_update(st->fnv1a, data, len);
    st->total_bytes += len;
    if (st->dump_fp && fwrite(data, 1, len, st->dump_fp) != len) {
        fprintf(stderr, "error: failed writing dump file: %s\n", strerror(errno));
        return AVERROR(errno);
    }
    return 0;
}

static enum AVPixelFormat get_hw_format(AVCodecContext *ctx, const enum AVPixelFormat *pix_fmts)
{
    DecodeState *st = (DecodeState *)ctx->opaque;
    for (const enum AVPixelFormat *p = pix_fmts; *p != AV_PIX_FMT_NONE; p++) {
        if (*p == AV_PIX_FMT_DRM_PRIME) {
            st->hw_format_selected = 1;
            return *p;
        }
    }
    fprintf(stderr, "error: AV_PIX_FMT_DRM_PRIME not offered by decoder; offered:");
    for (const enum AVPixelFormat *p = pix_fmts; *p != AV_PIX_FMT_NONE; p++) {
        const char *name = av_get_pix_fmt_name(*p);
        fprintf(stderr, " %s", name ? name : "unknown");
    }
    fprintf(stderr, "\n");
    return AV_PIX_FMT_NONE;
}

static int normalize_and_account_frame(DecodeState *st, const AVFrame *f)
{
    int w = f->width;
    int h = f->height;
    int cw = (w + 1) / 2;
    int ch = (h + 1) / 2;
    int ret;

    st->last_sw_fmt = (enum AVPixelFormat)f->format;
    st->last_w = w;
    st->last_h = h;

    if (f->format == AV_PIX_FMT_YUV420P) {
        for (int y = 0; y < h; y++) {
            if ((ret = emit_bytes(st, f->data[0] + y * f->linesize[0], (size_t)w)) < 0)
                return ret;
        }
        for (int y = 0; y < ch; y++) {
            if ((ret = emit_bytes(st, f->data[1] + y * f->linesize[1], (size_t)cw)) < 0)
                return ret;
        }
        for (int y = 0; y < ch; y++) {
            if ((ret = emit_bytes(st, f->data[2] + y * f->linesize[2], (size_t)cw)) < 0)
                return ret;
        }
        return 0;
    }

    if (f->format == AV_PIX_FMT_NV12) {
        if (cw > st->uv_row_cap) {
            uint8_t *nu = realloc(st->u_row, (size_t)cw);
            uint8_t *nv = realloc(st->v_row, (size_t)cw);
            if (!nu || !nv) {
                free(nu);
                free(nv);
                return AVERROR(ENOMEM);
            }
            st->u_row = nu;
            st->v_row = nv;
            st->uv_row_cap = cw;
        }
        for (int y = 0; y < h; y++) {
            if ((ret = emit_bytes(st, f->data[0] + y * f->linesize[0], (size_t)w)) < 0)
                return ret;
        }
        /* Emit all U rows, then all V rows to match planar I420 layout. */
        for (int y = 0; y < ch; y++) {
            const uint8_t *uv = f->data[1] + y * f->linesize[1];
            for (int x = 0; x < cw; x++)
                st->u_row[x] = uv[2 * x];
            if ((ret = emit_bytes(st, st->u_row, (size_t)cw)) < 0)
                return ret;
        }
        for (int y = 0; y < ch; y++) {
            const uint8_t *uv = f->data[1] + y * f->linesize[1];
            for (int x = 0; x < cw; x++)
                st->v_row[x] = uv[2 * x + 1];
            if ((ret = emit_bytes(st, st->v_row, (size_t)cw)) < 0)
                return ret;
        }
        return 0;
    }

    fprintf(stderr, "error: unsupported transferred pixel format: %s (%d)\n",
            av_get_pix_fmt_name((enum AVPixelFormat)f->format), f->format);
    return AVERROR(ENOSYS);
}

static int drain_frames(AVCodecContext *dec_ctx, AVFrame *frame, DecodeState *st)
{
    int ret;
    while (1) {
        ret = avcodec_receive_frame(dec_ctx, frame);
        if (ret == AVERROR(EAGAIN) || ret == AVERROR_EOF)
            return 0;
        if (ret < 0) {
            char errbuf[128];
            av_strerror(ret, errbuf, sizeof(errbuf));
            fprintf(stderr, "error: avcodec_receive_frame failed: %s (%d)\n", errbuf, ret);
            return ret;
        }

        const AVFrame *out = frame;
        if (st->hw_mode) {
            if (frame->format != AV_PIX_FMT_DRM_PRIME) {
                fprintf(stderr, "error: expected AV_PIX_FMT_DRM_PRIME frame in --hw mode, got %s\n",
                        av_get_pix_fmt_name((enum AVPixelFormat)frame->format));
                av_frame_unref(frame);
                return AVERROR(EINVAL);
            }
            st->last_hw_fmt = (enum AVPixelFormat)frame->format;
            av_frame_unref(st->sw_frame);
            ret = av_hwframe_transfer_data(st->sw_frame, frame, 0);
            if (ret < 0) {
                char errbuf[128];
                av_strerror(ret, errbuf, sizeof(errbuf));
                fprintf(stderr, "error: av_hwframe_transfer_data failed: %s (%d)\n", errbuf, ret);
                av_frame_unref(frame);
                return ret;
            }
            out = st->sw_frame;
        }

        ret = normalize_and_account_frame(st, out);
        av_frame_unref(frame);
        if (ret < 0)
            return ret;

        st->frames++;
        if (st->max_frames > 0 && st->frames >= st->max_frames)
            return 1;
    }
}

static void usage(const char *prog)
{
    fprintf(stderr,
            "Usage: %s [--hw|--sw] [--dump <out.i420>] [--max-frames N] [--verbose] <input>\n"
            "  --hw            Require V4L2 Request (DRM_PRIME) hardware decode (default)\n"
            "  --sw            Software decode reference (outputs same I420 layout)\n"
            "  --dump PATH     Write planar I420 frames to PATH\n"
            "  --max-frames N  Stop after N decoded frames\n"
            "  --verbose       Enable FFmpeg AV_LOG_DEBUG logging\n"
            "Env overrides (when built without libudev):\n"
            "  FFMPEG_V4L2_REQUEST_MEDIA=/dev/mediaN\n"
            "  FFMPEG_V4L2_REQUEST_VIDEO=/dev/videoM\n",
            prog);
}

int main(int argc, char **argv)
{
    int hw_mode = 1;
    int max_frames = 0;
    int verbose = 0;
    const char *dump_path = NULL;
    const char *input_path = NULL;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--hw") == 0) {
            hw_mode = 1;
        } else if (strcmp(argv[i], "--sw") == 0) {
            hw_mode = 0;
        } else if (strcmp(argv[i], "--verbose") == 0 || strcmp(argv[i], "-v") == 0) {
            verbose = 1;
        } else if (strcmp(argv[i], "--dump") == 0 && i + 1 < argc) {
            dump_path = argv[++i];
        } else if (strcmp(argv[i], "--max-frames") == 0 && i + 1 < argc) {
            max_frames = atoi(argv[++i]);
        } else if (strcmp(argv[i], "--help") == 0 || strcmp(argv[i], "-h") == 0) {
            usage(argv[0]);
            return 0;
        } else if (argv[i][0] == '-') {
            fprintf(stderr, "error: unknown option: %s\n", argv[i]);
            usage(argv[0]);
            return 2;
        } else {
            input_path = argv[i];
        }
    }

    if (!input_path) {
        usage(argv[0]);
        return 2;
    }

    av_log_set_level(verbose ? AV_LOG_DEBUG : AV_LOG_INFO);
    printf("ffmpeg=%s libavcodec=%u.%u.%u mode=%s\n",
           av_version_info(),
           AV_VERSION_MAJOR(avcodec_version()),
           AV_VERSION_MINOR(avcodec_version()),
           AV_VERSION_MICRO(avcodec_version()),
           hw_mode ? "hw-v4l2request" : "sw");

    AVFormatContext *fmt_ctx = NULL;
    AVCodecContext *dec_ctx = NULL;
    AVBufferRef *hw_dev_ctx = NULL;
    AVPacket *pkt = NULL;
    AVFrame *frame = NULL;
    DecodeState st;
    memset(&st, 0, sizeof(st));
    st.hw_mode = hw_mode;
    st.max_frames = max_frames;
    st.fnv1a = 14695981039346656037ULL;
    st.last_hw_fmt = AV_PIX_FMT_NONE;
    st.last_sw_fmt = AV_PIX_FMT_NONE;

    int exit_code = 1;
    int ret = avformat_open_input(&fmt_ctx, input_path, NULL, NULL);
    if (ret < 0) {
        char errbuf[128];
        av_strerror(ret, errbuf, sizeof(errbuf));
        fprintf(stderr, "error: avformat_open_input(%s) failed: %s\n", input_path, errbuf);
        goto cleanup;
    }

    if ((ret = avformat_find_stream_info(fmt_ctx, NULL)) < 0) {
        fprintf(stderr, "error: avformat_find_stream_info failed: %d\n", ret);
        goto cleanup;
    }

    const AVCodec *dec = NULL;
    int stream_idx = av_find_best_stream(fmt_ctx, AVMEDIA_TYPE_VIDEO, -1, -1, &dec, 0);
    if (stream_idx < 0 || !dec) {
        fprintf(stderr, "error: no video stream/decoder found in %s\n", input_path);
        goto cleanup;
    }
    printf("stream=%d decoder=%s\n", stream_idx, dec->name);

    if (hw_mode) {
        int found_drm_prime = 0;
        for (int i = 0;; i++) {
            const AVCodecHWConfig *cfg = avcodec_get_hw_config(dec, i);
            if (!cfg)
                break;
            if ((cfg->methods & AV_CODEC_HW_CONFIG_METHOD_HW_DEVICE_CTX) &&
                cfg->device_type == AV_HWDEVICE_TYPE_DRM &&
                cfg->pix_fmt == AV_PIX_FMT_DRM_PRIME) {
                found_drm_prime = 1;
                break;
            }
        }
        if (!found_drm_prime) {
            fprintf(stderr, "error: decoder '%s' has no AV_HWDEVICE_TYPE_DRM / DRM_PRIME hwaccel config\n", dec->name);
            exit_code = 2;
            goto cleanup;
        }
    }

    dec_ctx = avcodec_alloc_context3(dec);
    if (!dec_ctx) {
        fprintf(stderr, "error: avcodec_alloc_context3 failed\n");
        goto cleanup;
    }

    if ((ret = avcodec_parameters_to_context(dec_ctx, fmt_ctx->streams[stream_idx]->codecpar)) < 0) {
        fprintf(stderr, "error: avcodec_parameters_to_context failed: %d\n", ret);
        goto cleanup;
    }

    dec_ctx->opaque = &st;
    if (hw_mode) {
        ret = av_hwdevice_ctx_create(&hw_dev_ctx, AV_HWDEVICE_TYPE_DRM, NULL, NULL, 0);
        if (ret < 0) {
            char errbuf[128];
            av_strerror(ret, errbuf, sizeof(errbuf));
            fprintf(stderr, "error: av_hwdevice_ctx_create(DRM, NULL) failed: %s (%d)\n", errbuf, ret);
            goto cleanup;
        }
        dec_ctx->hw_device_ctx = av_buffer_ref(hw_dev_ctx);
        dec_ctx->get_format = get_hw_format;
    }

    if ((ret = avcodec_open2(dec_ctx, dec, NULL)) < 0) {
        char errbuf[128];
        av_strerror(ret, errbuf, sizeof(errbuf));
        fprintf(stderr, "error: avcodec_open2 failed: %s (%d)\n", errbuf, ret);
        goto cleanup;
    }

    if (dump_path) {
        st.dump_fp = fopen(dump_path, "wb");
        if (!st.dump_fp) {
            fprintf(stderr, "error: cannot open dump path %s: %s\n", dump_path, strerror(errno));
            goto cleanup;
        }
    }

    pkt = av_packet_alloc();
    frame = av_frame_alloc();
    st.sw_frame = av_frame_alloc();
    if (!pkt || !frame || !st.sw_frame) {
        fprintf(stderr, "error: allocation failed\n");
        goto cleanup;
    }

    double t0 = now_ms();
    int stopped_early = 0;
    while (av_read_frame(fmt_ctx, pkt) >= 0) {
        if (pkt->stream_index != stream_idx) {
            av_packet_unref(pkt);
            continue;
        }
        ret = avcodec_send_packet(dec_ctx, pkt);
        av_packet_unref(pkt);
        if (ret < 0) {
            char errbuf[128];
            av_strerror(ret, errbuf, sizeof(errbuf));
            fprintf(stderr, "error: avcodec_send_packet failed: %s (%d)\n", errbuf, ret);
            goto cleanup;
        }
        ret = drain_frames(dec_ctx, frame, &st);
        if (ret < 0)
            goto cleanup;
        if (ret > 0) {
            stopped_early = 1;
            break;
        }
    }

    if (!stopped_early) {
        ret = avcodec_send_packet(dec_ctx, NULL);
        if (ret < 0 && ret != AVERROR_EOF) {
            fprintf(stderr, "error: flush avcodec_send_packet failed: %d\n", ret);
            goto cleanup;
        }
        ret = drain_frames(dec_ctx, frame, &st);
        if (ret < 0)
            goto cleanup;
    }

    double elapsed_ms = now_ms() - t0;
    if (hw_mode && !st.hw_format_selected) {
        fprintf(stderr, "error: DRM_PRIME hwaccel was never selected\n");
        goto cleanup;
    }
    if (st.frames <= 0) {
        fprintf(stderr, "error: decoded 0 frames\n");
        goto cleanup;
    }

    printf("RESULT mode=%s decoder=%s hw_fmt=%s sw_fmt=%s size=%dx%d frames=%d i420_bytes=%" PRIu64 " fnv1a=%016" PRIx64 " elapsed_ms=%.1f fps=%.2f\n",
           hw_mode ? "hw" : "sw",
           dec->name,
           st.last_hw_fmt != AV_PIX_FMT_NONE ? av_get_pix_fmt_name(st.last_hw_fmt) : "none",
           st.last_sw_fmt != AV_PIX_FMT_NONE ? av_get_pix_fmt_name(st.last_sw_fmt) : "none",
           st.last_w, st.last_h,
           st.frames,
           st.total_bytes,
           st.fnv1a,
           elapsed_ms,
           elapsed_ms > 0.0 ? (double)st.frames * 1000.0 / elapsed_ms : 0.0);
    exit_code = 0;

cleanup:
    if (st.dump_fp)
        fclose(st.dump_fp);
    free(st.u_row);
    free(st.v_row);
    av_frame_free(&st.sw_frame);
    av_frame_free(&frame);
    av_packet_free(&pkt);
    avcodec_free_context(&dec_ctx);
    av_buffer_unref(&hw_dev_ctx);
    avformat_close_input(&fmt_ctx);
    return exit_code;
}
