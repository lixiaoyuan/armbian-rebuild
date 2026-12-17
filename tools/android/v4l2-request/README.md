# P2.4 · Android ARM64 FFmpeg V4L2 Request 独立测试包（主线 6.18.67 归档）

> 仅适用于暴露 V4L2 Stateless Request 的主线 R1 环境。此包未集成进 ATV 镜像，也不测试 `/dev/mpp_service`。当前路线见 [BSP 6.1 迁移与后续计划](../../../README.md#迁移与后续计划)。

用于离线交叉编译 FFmpeg 7.0.3 + Kwiboo V4L2 Request（去除 `libudev` 强依赖）以及独立硬件解码测试程序 `v4l2req_decode`，原计划在 Waydroid Android 16 容器内验证 H.264 / HEVC / VP9 硬解。

## 目录结构

- `patches/0001-v4l2-request-optional-libudev.patch`：在 `n7.0.3 + Kwiboo v4l2-request-n7.0` 基础上将 `libudev` 改为可选；未启用 `libudev` 时通过 POSIX 扫描 `/dev/media*` 与 `/dev/video*` 并按 `stat().st_rdev` 核对主次设备号，支持环境变量 `FFMPEG_V4L2_REQUEST_MEDIA` / `FFMPEG_V4L2_REQUEST_VIDEO` 显式指定节点。
- `v4l2req_decode.c`：独立解码验证程序。默认 `--hw` 模式严格要求 `AV_HWDEVICE_TYPE_DRM` + `AV_PIX_FMT_DRM_PRIME`，禁止静默回退到软件解码；`--sw` 模式提供软件参考。两者均输出统一的平面 I420 字节数与 FNV-1a 校验值，支持 `--dump` 导出裸帧比对。
- `build-android.sh`：在 Linux x86_64 宿主机自动准备 Android NDK（默认 `r27c`，目标 API 34）、最小 `libdrm`、编译配套 `libavutil.so` / `libavcodec.so` / `libavformat.so` 及 `v4l2req_decode`，并校验 AArch64 ELF 与导出符号。

## 在 Linux x86_64 上构建

```bash
bash tools/android/v4l2-request/build-android.sh
```

可选环境变量：`ANDROID_NDK_HOME`、`API_LEVEL`（默认 34）、`WORKDIR`、`OUTDIR`、`JOBS`。产物默认位于 `.build-android-v4l2req/dist/`（不纳入 Git 追踪）。

## 旧主线环境运行方法

将 `.build-android-v4l2req/dist/` 下的 `bin/`、`lib/`、`clips/` 和 `run-on-android.sh` 复制到 Waydroid 容器 `/data/local/tmp/v4l2req/`，确认容器已按 media 拓扑映射对应 `/dev/media*` 和 `/dev/video*` 后执行：

```sh
# 1. 软件参考
sh /data/local/tmp/v4l2req/run-on-android.sh --sw /data/local/tmp/v4l2req/clips/libx264.mp4

# 2. V4L2 Request 硬件解码（严格不回退）
sh /data/local/tmp/v4l2req/run-on-android.sh --hw --verbose /data/local/tmp/v4l2req/clips/libx264.mp4
```

验收时对照宿主机 `/proc/interrupts` 的 RKVDEC 中断增量、`--hw` 与 `--sw` 的 `frames` / `i420_bytes` / `fnv1a` 校验值以及内核日志。
