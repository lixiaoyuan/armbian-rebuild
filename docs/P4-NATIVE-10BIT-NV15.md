# P4 · RK3588 Android TV 原生 10-bit（NV15）硬解与直通显示

[路线图](../ROADMAP.md) · [Android MPP 实验](P4-ANDROID-MPP.md) · [Waydroid](WAYDROID.md)

2026-12-19，Liontron D-3588（RK3588），Debian 13，内核 `6.1.172-vendor-rk35xx`，Waydroid Android TV 16 arm64（`LineageOS 23.2`）。

## 目标与端到端链路

实现 4K HEVC Main 10（10-bit，如 `jellyfish-120-mbps-4k-uhd-hevc-10bit.mkv`，3840×2160，~120 Mbps，29.97 fps）在 Waydroid Android TV（当贝播放器等）中**不做 10-bit→8-bit 降采样**，全程 10-bit 精度直通输出至 HDMI 10-bit：

```
HEVC Main 10 码流
  → Rockchip MPP / RKVDEC (MPP_FMT_YUV420SP_10BIT, 线性 NV15, stride=4864, rows=2160)
  → Codec2 (libcodec2_rkmpp.so, 输出私有格式 HAL_PIXEL_FORMAT_RK_NV15 = 0x7F420015)
  → Waydroid Gralloc (libminigbm_gralloc_gbm_mesa.so, /dev/dma_heap/system-uncached, DRM_FORMAT_NV15)
  → SurfaceFlinger (composition=DEVICE / HWC_OVERLAY)
  → Waydroid HWC (hwcomposer.waydroid.so, weston_direct_display_v1 + wl_buffer.release sw_sync)
  → Weston 14 (weston-14-nv15.patch, 绕过 GBM 直接 drmModeAddFB2(DRM_FORMAT_NV15))
  → RK3588 VOP2 (Esmart2-win0: NV15, Video Port0: YUV10_1X30)
  → HDMI (YUV444 / 10-bit, color_depth=10)
```

## 固化到仓库的 4 处改动

| 层级 | 仓库文件 | 上游基准 | 关键改动 |
| --- | --- | --- | --- |
| Android Codec2 | [Component.cpp](../tools/android/rkmpp/Component.cpp)、[Nv15Copy.h](../tools/android/rkmpp/Nv15Copy.h)、[Decoder.h](../tools/android/rkmpp/Decoder.h)、[Decoder.cpp](../tools/android/rkmpp/Decoder.cpp)、[media_codecs_rkmpp.xml](../tools/android/rkmpp/media_codecs_rkmpp.xml) | 项目内 `rkmpp` | 保留 MPP 内部缓冲池，按源和目标各自的行距及 UV 起点逐行复制可见数据。检查 CROS 元数据、两平面共用的 DMA-BUF 和读写同步。HEVC 输出延迟为 28，其他为 20。AVC 和 HEVC 码率上限为 160 Mbps，VP9 和 AV1 为 120 Mbps。 |
| Waydroid Gralloc | [minigbm-nv15.patch](../tools/android/minigbm-nv15.patch) | `WayDroid-ATV/android_external_minigbm` (`lineage-23.2`) | 使用 `system-uncached`，按 `pitch=ALIGN(w/4*5,256)`、`Y=pitch*ALIGN(h,16)`、`total=ALIGN(Y+Y/2,4096)` 分配。宽度按 4 个采样补齐，Codec2 保留可见裁剪。额外强制线性布局仅用于 ABGR8888 扫描输出。 |
| Waydroid HWC | [waydroid-hwc-nv15.patch](../tools/android/waydroid-hwc-nv15.patch) | `waydroid/android_hardware_waydroid` (`ce61fbc895d1`) | 每次提交独立创建 `wl_buffer` 和 `sw_sync` 时间线。显示端按代理保留在途对象，收到对应的 `wl_buffer.release` 后推进围栏。视频与 OSD 子表面随父表面一起提交。 |
| 宿主 Weston 与启动器 | [weston-14-nv15.patch](../tools/linux/weston-14-nv15.patch)、[d3588-weston](../userpatches/extensions/d3588-graphics/d3588-weston) | Debian 13 Weston 14.0.2 | 使用独立 DRM fd 导入线性 NV15，显式记录 fd 所有权。启动前检查私有 Weston 和模块，失败则使用系统 Weston。按已选 DRM 设备和唯一已接入的 HDMI 连接器请求 10 bpc。 |

## 本次修订的构建与验收边界

- 三份补丁分别应用到表中干净的上游源码。已应用旧版时先还原旧补丁。同步 Codec2 源码时带上新增的 [Nv15Copy.h](../tools/android/rkmpp/Nv15Copy.h)。该实现依赖上述 minigbm 的 144 字节 CROS payload。NV15 仅供视频直通，Codec2 直接映射 DMA-BUF 写入，通用 Gralloc `lock` 和 GLES 采样均不支持。
- HWC 和 Weston 需配套更新。HWC 要求 `weston_direct_display_v1` 和 `d3588_nv15_scanout_v1` 同时存在。后者只标识补丁，具体帧能否直通仍取决于 KMS 平面、缩放、带宽和 OSD 组合。当前支持单个不旋转、全局不透明的视频层，需要启用背景子表面。缺少能力时拒绝提交，不自动降到 8-bit。
- 启动器仅在启动前检查失败时回退。执行 Weston 后发生的 DRM/EGL 初始化错误仍由服务管理器处理。`color_depth` 写入失败会记录日志并继续启动，最终色深需要在 modeset 后核对。
- [nv15_copy_test.cpp](../tools/android/rkmpp/nv15_copy_test.cpp) 可独立运行。宿主 [nv15_test.cpp](../tools/android/rkmpp/nv15_test.cpp) 的可选第三个参数为参考首帧，可用 `ffmpeg -i input.mkv -map 0:v:0 -frames:v 1 -pix_fmt yuv420p10le -f rawvideo first.yuv` 生成。不提供参考帧时只检查解码和导入。[nv15_weston.cpp](../tools/android/rkmpp/nv15_weston.cpp) 检查呈现反馈、`ZERO_COPY` 和释放计数，事件等待设有超时。仍需结合 VOP2 和 HDMI 实际状态判断输出位深。
- 本次修订尚未整机验收。重点复测连续复用同一缓冲区、暂停后退桌面、分辨率切换、弹窗与进度条、返回纯 UI 和 8-bit 播放，并观察每帧导入往返的耗时、fd 数和内存占用。

## 早期版本排障与根因记录

1. **画面抽搐 / 偶发绿块**：
   - 早期尝试通过 `MPP_BUFFER_TYPE_EXT_DMA` 将 Gralloc DMA-BUF 直接作为外部缓冲池喂给 MPP 时，出现偶发解码块异常；A/B 切换回 MPP 内部缓冲池（与 `nv15_test` 逐像素 `diff=0` 相同的解码路径）后抽搐与绿块完全消失，且 4K 10-bit 解码仍保持 ~30 fps 满速。
2. **画面下半部分闪烁（扫描线撕裂）**：
   - 原版 `hwcomposer.waydroid.so` 对所有图层固定返回 `releaseFenceFd = -1` 且忽略 `wl_buffer.release` 事件，导致 `SurfaceFlinger` 在 `wl_display_flush()` 后立即回收仍在 VOP2 扫描中的缓冲区，写入线程从上到下覆盖时在下半屏追上扫描线。
   - 改为每个 NV15 `wl_buffer` 绑定独立 `/dev/sw_sync` timeline，在 `wl_buffer.release` 回调（表示合成器不再使用该缓冲区）时推进 timeline 并作为 `hwc_layer->releaseFenceFd` 返回后，闪烁完全消除。
3. **起播前 5 秒黑屏（进度条消失后才出画）**：
   - 通过 Weston `--logger-scopes=drm-backend` 抓取场景图发现：起播瞬间 Android Activity 过渡动画将 NV15 放到 `layers[1]`，动画结束后 NV15 回到 `layers[0]`、`AB24` 进度条层换到 `layers[1]`，Weston 在该 subsurface 上残留了 NV15 的 `[fully opaque]` 属性，导致下层 NV15 被判 `occluded on our output` 裁掉，直到 5 秒后进度条自动隐藏触发 `neutralize_remaining_subsurfaces` detach 才恢复。
   - 在 `apply_hwc_layer_to_surface_context` 中跟踪 `surface_context.last_was_nv15`，切换时先 `wl_surface_attach(nullptr) + commit` 重置状态，并对非 NV15 层显式设置空 `opaque_region` 后，起播第 1 秒起 `Cluster0-win0 (AB24, zpos 11)` 与 `Esmart2-win0 (NV15, zpos 10)` 全程同时活跃。

## 早期版本实机验收结果（D-3588）

以下数据来自本次修订前的版本，保留作板测对照。

- **4K HEVC 10-bit**（`jellyfish-120-mbps-4k-uhd-hevc-10bit.mkv`）：
  - 宿主 `nv15_test`：900/900 帧全部成功 `drmModeAddFB2(DRM_FORMAT_NV15)`，首帧 12,441,600 个 10-bit 采样与 FFmpeg `yuv420p10le` 逐样本完全一致（`diff=0`）。
  - Waydroid 当贝播放器：起播第 1 秒即出画，无黑屏、无闪烁、无绿块，进度条透明叠加正常；`VOP2` 为 `Esmart2-win0: NV15` + `Video Port0: YUV10_1X30`，HDMI 状态为 `YUV444 / 10 bit`。
- **4K H.264 8-bit 回归**（`jellyfish-140-mbps-4k-uhd-h264.mkv`）：正常播放无回归。

## 最终版实机复测与镜像构建集成

- **多架构关键补齐**：当贝播放器（`com.dangbei.lerad.videoposter`）为 32 位 `armeabi-v7a` 应用，其进程内 `GraphicBufferMapper::importBuffer` 加载 `/vendor/lib/libminigbm_gralloc_gbm_mesa.so`；同步编译并部署 **64 位 + 32 位** `libminigbm_gralloc_gbm_mesa.so` 后，经 Code Review 修订的全套 4 层组件在 D-3588 实机上确认 4K HEVC 10-bit 与 4K H.264 均正常流畅播放（`Cluster0-win0: AB24 zpos 11` + `Esmart2-win0: NV15 zpos 10`，HDMI `YUV444 / 10 bit`）。
- **已接入自动构建与初始化脚本**（下次编译刷写镜像即可开箱生效）：
  1. **宿主 Weston 14 NV15**：[d3588-graphics.sh](../userpatches/extensions/d3588-graphics/d3588-graphics.sh) 在构建 Trixie 镜像时自动执行 [install-weston-nv15.sh](../userpatches/extensions/d3588-graphics/install-weston-nv15.sh)，应用 [weston-14-nv15.patch](../userpatches/extensions/d3588-graphics/weston-14-nv15.patch) 编译安装 `/opt/weston-nv15` 与 `modetest`（所有 `-dev` 依赖仅解压于临时目录），由 [d3588-weston](../userpatches/extensions/d3588-graphics/d3588-weston) 自动设置 HDMI `color_depth=10` 并启动。
  2. **Waydroid Vendor Overlay**：[d3588-atv.sh](../userpatches/extensions/d3588-atv/d3588-atv.sh) 将已验收的 `vendor-nv15-overlay.tgz`（SHA-256 `28b6b58da3392eb1a24ae5bf9782dbf4552abac1c270cf54197ed4a6549020d5`，包含 `c2-rkmpp` 服务与库、64/32 位 `libminigbm_gralloc_gbm_mesa.so`、`hwcomposer.waydroid.so` 与 `media_codecs_rkmpp.xml`）及启用 `rkmpp` 优先级的 [media_codecs.xml](../userpatches/extensions/d3588-atv/media_codecs.xml) 打入 `/usr/local/lib/d3588-atv/`；首次运行 `sudo atv import <DIR>` 时由 [import.py](../userpatches/extensions/d3588-atv/import.py) 自动安全校验并解压至 `/var/lib/waydroid/overlay/`。
  3. **LXC `/dev/mpp_service` 挂载**：[startup.sh](../userpatches/extensions/d3588-atv/startup.sh) 新增 `configure_mpp`，由 [atv](../userpatches/extensions/d3588-atv/atv) 在每次 `configure_gpu` 后幂等写入 `lxc.mount.entry = /dev/mpp_service dev/mpp_service none bind,create=file,optional 0 0`。
