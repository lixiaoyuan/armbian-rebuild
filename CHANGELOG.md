# 改动记录

## 2026-12-19 · P4 原生 10-bit (NV15) 硬解直通与构建集成

- 打通 RK3588 Waydroid Android TV 原生 10-bit（NV15）硬解与直通显示全链路，不做 10-bit→8-bit 降采样，详见 [P4 原生 10-bit 硬解记录](docs/P4-NATIVE-10BIT-NV15.md)：
  - **Codec2 RKMPP**：支持 `HEVC Main 10`（`HAL_PIXEL_FORMAT_RK_NV15 = 0x7F420015`）与最高 240 Mbps 码率，保留 8-bit NV12 路径。
  - **Waydroid Gralloc / HWC**：新增 `minigbm-nv15.patch`（64 位 + 32 位 `libminigbm_gralloc_gbm_mesa.so`）与 `waydroid-hwc-nv15.patch`（`weston_direct_display_v1`、`wl_buffer.release → /dev/sw_sync` 释放围栏、subsurface 状态重置）。
  - **宿主 Weston 14**：新增 `weston-14-nv15.patch`（线性 NV15 直通扫描与 `d3588_nv15_scanout_v1` 能力声明），通过 `d3588-weston` 自动设置 HDMI `color_depth=10`。
- 接入镜像构建与启停流程：`d3588-graphics` 构建时自动编装 `/opt/weston-nv15`，`d3588-atv` 打包预编译 `vendor-nv15-overlay.tgz` 并在 `atv import` / `atv start` 时自动部署 overlay 与 `/dev/mpp_service` 挂载；通过 `test-graphics.sh` 与 `test-import.py` 校验。

## 2026-12-17 · 本地 ATV 打包记录

已核对 `D3588-Trixie-ATV-6.1.172-20261217.img.xz` 与随包校验文件，SHA-256 为 `bcd39672cbf780358c20ab31bd2e50c74540427f827c7d9aae39815c198c76b7`。该摘要仅对应这一次本地打包。Server 构建结果和两版真机验收均需单独记录。

## 2026-12-16 · 迁移到 Rockchip BSP 6.1

- `ec2eb20` 将两版从 `current` 6.18.67 改为 `vendor` 6.1.x，保留 Trixie 和 Waydroid ATV 16。构建校验内核配置、Panthor 模块、CSF 固件和 BSP DTB，并记录内核源码提交。
- 两版改用 `rk3588-lz-d3588-bsp61.dtb`。跨版本切换和回退使用完整镜像，见[迁移与后续计划](README.md#迁移与后续计划)。
- Linux 视频检查改为 MPP 解码和 RGA 缩放。Android 保留原 FFmpeg 组件和 AVC/HEVC 注册覆盖，未接入 MPP。

## 迁移前 · 主线 6.18.67

早期 R1/R2/A1 为实验候选，后续默认使用 R1。旧版的 [Linux 短片](docs/archive/P2-R1.md)和 [Android 软解](docs/archive/P2.3-ANDROID16.md)结果仅适用于当时环境。P2.4 已交叉编译 Request 独立测试包，未完成板端验证。
