# D-3588 硬件验收

原板为 RK3588 DXB LP4 V10。保留厂商 U-Boot 和 RockUSB、专用稳定 DTB、RTC HYM8563 重绑定、AIC8800 SDIO 25 MHz / phase 0 以及蓝牙 UART 配置。板级 DTS 的旧注释提到 AP6212，不代表当前构建改用了此模块；以配置、实际枚举和驱动为准。无线、蓝牙、HDMI 实际发声与遥控器需分别验收。

在板上仓库根目录、ATV 已停时执行 `bash tools/linux/check-hardware.sh base`，检查温度、网卡、存储、DRM 与基础树。此脚本针对固定内核。普通用户运行 `bash tools/linux/check-gpu.sh gbm`；已启动 Weston 时用同一用户执行 `bash tools/linux/check-gpu.sh wayland`。参考渲染器为 Mali-G610 MC4 (Panfrost)，Vulkan 驱动为 panvk。见 [Weston 使用说明](../userpatches/extensions/d3588-graphics/README.md)。

硬解样片为本地生成的测试图，不打入任何系统镜像。`tools/linux/check-video.sh` 要求独立 SD 根分区、明确的实验模式和 `--isolated-lab` 确认；未通过时不打开解码器。需 GStreamer 1.26 的 tools、base、good、bad 和 v4l2codecs。R1/R2 只测 AVC、HEVC、VP9，A1 只测 AV1。脚本校验原片、解码帧字节数和参考 MD5，人工比对前后硬件 IRQ。只在具备可验证恢复方案、串口日志和独立实验卡时测试，不能以根分区在 SD 上为由推断启动固件也在 SD。`request-probe.c` 仅为 Android ARM64 接口探针记录，不是解码器或常规主机程序。
