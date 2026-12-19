# D-3588 项目路线图

[首页](README.md) · [构建与发布](docs/BUILD.md) · [硬件验收](docs/HARDWARE.md) · [Android TV](docs/WAYDROID.md) · [变更记录](CHANGELOG.md)

**2026-12-19 更新 · P3 独立 SD 验收待完成 · P4 4K 10-bit (NV15) 硬解直通已打通并接入构建脚本**

目标是在同一套 D-3588 板级配置上维护两个可独立构建、可恢复的版本。Server 提供稳定的 Debian 服务环境和按需启动的图形会话。ATV 增加 Waydroid Android TV 16，长期目标是让普通播放器稳定使用硬件解码，并保留软件回退。

## 接下来做什么

[12 月 18 日实机初检](docs/HARDWARE.md#2026-12-18-实机初检)来自正在运行的 ATV eMMC 系统。镜像 SHA-256 未核实，不能将结果直接归给 [12 月 17 日的构建](CHANGELOG.md)或认定已包含 `b9f676e`。

1. **完成 P3.1。** 重新构建含蓝牙依赖的 ATV，记录镜像 SHA-256，按[迁移步骤](README.md#从旧镜像切换)写入独立 SD 卡，保留 eMMC 和 SPI。先不启动 ATV，核实串口、引导来源、冷启动、重启、救援和蓝牙遥控器配对重连。SATA 和 NPU 不纳入本轮验收。
2. **补测音频并复核视频。** 逐口验证 HDMI、模拟音频和实际出声。在独立 SD 系统上准备支持 Rockchip 的 FFmpeg，按[硬件验收第 5 节](docs/HARDWARE.md)分别核对 MPP 解码、RGA 缩放结果及中断增量。
3. **复核 ATV 并记录 Server 构建。** 验证 `b9f676e` 的渲染节点选择、启动时限和重启恢复。Server 单独构建并验收 P3.1–P3.3。P3.3 和 P3.4 通过后再接入 Android 硬解。

## P3 · BSP 迁移和验收

| 阶段 | Server | ATV | 完成条件 |
| --- | --- | --- | --- |
| P3.0 构建与打包 | 配置已切换，产物待记录 | 6.1.172 已核对摘要 | 每版分别留存构建日志、镜像名和 SHA-256，核对 `vendor` 6.1.x 与 BSP DTB |
| P3.1 引导与外设 | 待上板 | [eMMC 蓝牙配对、重启回连和确认键通过](docs/BLUETOOTH.md)，独立 SD 冷启动、引导与救援待测 | 冷启动、重启和救援可复现，供电、存储、USB、以太网、Wi-Fi、蓝牙及 RTC 按清单逐项记录 |
| P3.2 图形与音频 | 待上板 | EGL 和 Vulkan 绘制通过，逐口显示和声音待测 | Panthor 绑定且固件正常，Weston 和 EGL 使用 G610，验证 Vulkan 实际绘制、双 HDMI 逐口显示和音频、模拟音频 |
| P3.3 Linux 视频 | 待上板 | [eMMC 临时实测通过](docs/HARDWARE.md#2026-12-18-实机初检)，独立 SD 待复测 | 在独立 SD 根盘上分别验证 MPP 解码和 RGA 缩放，输出校验正确、对应中断增长，内核日志无新增故障 |
| P3.4 Android TV | 不适用 | Android 16 已引导，G610 和网桥已验证 | 两包离线导入成功，检查容器启停、实际 GLES 渲染器、全屏交互、网络、声音、数据保留和重启恢复 |

P3.2–P3.4 的命令和预期结果见[硬件验收第 4–6 节](docs/HARDWARE.md)。P3.3 的 MPP 测试只覆盖 H.264 短片，RGA 测试只覆盖 NV12 缩放。P3.4 通过也不能据此判定 Android 视频已硬解。

## 为什么切换到 BSP

2026-12-16，提交 `ec2eb20` 将 Server 和 ATV 从 `current` 主线 6.18.67 切到 Rockchip `vendor` 6.1.x。保留 Debian 13 Trixie、厂商 U-Boot 和 Waydroid Android TV 16 的两份 ZIP。Android vendor 文件名中的 `MAINLINE` 不决定宿主内核版本。

| 项目 | 迁移前 | BSP 6.1 |
| --- | --- | --- |
| 内核来源 | 固定 `tag:v6.18.67` | 固定 [Armbian 构建框架](docs/BUILD.md)，内核跟随 `armbian/linux-rockchip` 的 `rk-6.1-rkr7.2` 分支 |
| Linux 设备树 | 默认 R1，可在同一旧镜像内切回原树 | 安装仓库预编译的 [BSP 专用 DTB](dts/README.md)，直接启用 Panthor，不加载旧 GPU overlay |
| Linux 视频 | [R1 短片实测](docs/archive/P2-R1.md)使用 V4L2 Stateless Request | 用 MPP 测 H.264 解码，用 RGA 测图像缩放，两项分别验收 |
| Android 视频 | [旧环境实测](docs/archive/P2.3-ANDROID16.md)中 AVC、HEVC 走 FFmpeg 软解 | 保留原组件和注册配置，尚未接入 Android 硬解后端 |

主线 R1 已证明 Linux 可以用 RKVDEC 解码短片。难点在 Android 侧，原 Waydroid vendor 缺少可直接使用的 Request 后端，还需处理设备映射、配套库和 Codec2 帧传递。改用 BSP 后，可以先通过 `/dev/mpp_service` 和 `/dev/rga` 分别验证 Rockchip 的解码与图像处理能力，再评估 Android 接入成本。

图形继续使用内核 Panthor 和用户态 Mesa，沿用现有 Weston、EGL 和 Vulkan 测试。构建时排除 `mali_kbase` 和 `libmali`，保留 G610 所需的 CSF 固件。MPP 与 RGA 的验证不要求更换这套图形栈。宿主和容器的渲染器仍需分别核对。

## P4–P6 · 后续计划

已在现有 eMMC 上提前开展 [P4 探索实验](docs/P4-ANDROID-MPP.md)。正式镜像仍需完成 P3 验收。

### P4 · Android 硬解可行性与接入

- [x] **确认 eMMC 基线。** 同一 H.264 样片三次均由 `c2.ffmpeg.h264.decoder` 输出 24 帧并收到 EOS，RKVDEC 中断无增量。已记录耗时、设备和服务身份。P3.3、P3.4 正式通过后在 SD 系统复测。
- [x] **验证独立解码。** eMMC 临时挂载下，Android ARM64 MPP 的 24 帧 NV12 与软件参考逐字节一致，RKVDEC 中断 +24，内核无新增故障。原 vendor 未改，恢复配置后默认软解复测通过。
- [x] **实现原生 10-bit（NV15）硬解与直通显示。** 详见 [P4 原生 10-bit 硬解记录](docs/P4-NATIVE-10BIT-NV15.md)：打通 `RKVDEC → Codec2 RKMPP (0x7F420015) → 64/32 位 minigbm (NV15) → Waydroid HWC (direct-display + wl_buffer.release sw_sync) → Weston 14 NV15 → VOP2 Esmart2-win0 → HDMI 10-bit` 全链路。
- [x] **实机验证并接入构建脚本。** 当贝播放器（32 位）实测 4K 120 Mbps HEVC 10-bit 与 4K 140 Mbps H.264 均正常流畅播放、无闪烁/黑屏、进度条透明叠加正常；已将 `/opt/weston-nv15` 自动构建、`vendor-nv15-overlay.tgz` 离线部署和 `/dev/mpp_service` 挂载接入 `d3588-graphics` / `d3588-atv` 扩展。后续重编镜像后在独立 SD 卡复验。

### P5 · 播放性能与稳定性

在 P4 已验证的格式上逐项测试 1080p60、4K30/60、IPTV 换台和 HDMI 音画同步。记录样片摘要、码率、位深、丢帧、温度、降频和内核异常。补做至少两小时长播和多次断电冷启动。缺少对应样片或设备时保留“未验证”，不以短片帧率代替持续播放结果。

### P6 · 稳定版发布

按版本复核构建、刷机、恢复和回归结果。发布说明列出镜像摘要、内核提交、已验证能力、已知限制与对应日志。Server 可独立发布；ATV 只标注实测通过的编码格式和播放规格。

## P0–P2 · 历史进度

| 阶段 | 已有依据 | 可复用内容与限制 |
| --- | --- | --- |
| P0 基础系统 | 已建立本地和 CI 构建流程 | 复用[构建入口](docs/local-build.md)和打包规则，BSP 镜像另行验收 |
| P1 图形 | `5c7e29d` 集成 Mesa 和 Weston | 复用[图形检查方法](userpatches/extensions/d3588-graphics/README.md)，未据此判定 BSP 通过 |
| P2 ATV 集成 | `b66e204` 集成 Waydroid、LXC、音频与离线导入 | 保留原 ZIP 和管理工具 |
| P2.1 Linux R1 | [旧环境短片记录](docs/archive/P2-R1.md)涵盖 H.264、HEVC、VP9 共 216 帧 | 可复用样片和校验思路，旧 DTB 与 Request 命令仅供历史复现 |
| P2.2 组件注册 | [导入配置](userpatches/extensions/d3588-atv/media_codecs.xml)声明 AVC、HEVC 组件 | 注册只说明组件选择范围 |
| P2.3 Android 实测 | [旧环境测试](docs/archive/P2.3-ANDROID16.md)观察到 FFmpeg 软解，RKVDEC 中断为零 | 保留软件对照方法，在 BSP 上重测 |
| P2.4 Request 移植 | [原计划](docs/archive/2026-12-15-p2.4-rkvdec.md)已归档，独立测试包已交叉编译，未完成板端验证 | 复用 [vendor 依赖分析](docs/archive/P2.4-VENDOR.md)，原 P2.5 性能测试目标纳入 P5 |

## 如何更新进度

每次验收后更新对应版本的状态，附日期、镜像 SHA-256、板号、启动介质、内核提交、测试项、结果和日志位置。部分通过时写明失败或未测项。阶段变化时同步更新本页顶部和 [README](README.md) 的下一步，版本变更写入[改动记录](CHANGELOG.md)。
