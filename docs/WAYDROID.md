# Waydroid / Android TV 16

仅 ATV 镜像预装 Waydroid、LXC、PipeWire 和 `atv`。先按[首页](../README.md#刷机后安装-android-tv)完成首次设置和文件传输。确认第一位普通用户 UID 为 1000，加入 `video`、`render` 和 `audio` 组。上传后为 `/etc` 所在分区保留至少 4 GiB 空间，另为 Android 数据留出空间。

## 首次离线导入

[清单](../userpatches/extensions/d3588-atv/manifest.json)固定了下载地址、SHA-256 和解压后大小。请保留两个 ZIP 的原名和内容。`MAINLINE` 是 Android vendor 文件名的一部分，宿主仍使用 Rockchip BSP 6.1。

- `lineage-23.2-20260315-GAPPS-waydroid_tv_arm64-system.zip`
- `lineage-23.2-20260313-MAINLINE-waydroid_tv_arm64-vendor.zip`

```bash
sudo atv status
# 仅校验时可单独运行下一行。正式导入也会校验。
sudo atv import --verify "$HOME/atv"
sudo atv import "$HOME/atv"
```

导入核对两个 ZIP 的 SHA-256、唯一 IMG、大小和 CRC，随后在板端运行 Waydroid 初始化并保留现有媒体配置覆盖。若两份 IMG 已落盘且存在 `/etc/waydroid-extra/.d3588-pending`，排除初始化错误、停掉 ATV 和 Waydroid 容器后可用 `sudo atv import --resume`。若提示拒绝覆盖，先核对已有系统和备份。已初始化的系统直接启动。

## 启动和验收

插好 HDMI，再运行以下命令。启动时会占用 tty8 和 `wayland-0`，请先退出手动启动的 Weston。

```bash
sudo atv start
sudo atv status
sudo atv log
```

启动时 `atv` 按 `panthor` 驱动选择渲染节点。若 Waydroid 的 `drm_device`、容器挂载或 GBM 属性与当前节点不一致，脚本会在启动容器前通过 `waydroid upgrade -o` 离线刷新配置。节点编号可能随启动变化。用 `sudo atv status` 确认 `GLES:` 显示 `Mali-G610` 和 `Panfrost`。

每次启动最多等待 Android 引导 300 秒，检测到 `sys.boot_completed=1` 即进入全屏。systemd 总启动时限为 420 秒，包括设备探测、配置刷新和界面启动。

- 查看 Weston 日志里的 DRM 卡、HDMI 输出、Panthor 节点和 `GL renderer`。双屏同时接入时优先 HDMI-A-1，单接 HDMI-A-2 时选第二口。换线后执行 `sudo atv restart`。分别测试两口画面和声音。
- 容器应为 `RUNNING`，能完成首次设置并操作全屏界面。检查 `atv status` 中的 Android 版本和 SurfaceFlinger `GLES:`。宿主与容器的渲染器需分别确认，`llvmpipe`、`softpipe` 和 `SwiftShader` 均不能作为硬件加速通过的证据。缺少渲染器信息时记为未验证。
- 执行 `sudo atv stop`，确认恢复原终端且容器停止，再重复启动。默认不开机自启。需要时执行 `sudo atv enable` 并重启核对画面、声音和状态。`sudo atv disable` 取消下次开机启动，当前会话仍需单独停止。

宿主 Mesa 和 Android vendor 的图形栈各自独立。ZIP 校验通过无法证明 Android 16 已适配该内核。此阶段保留原媒体覆盖，不改 Android Codec2、FFmpeg 或编译 Android rkmpp。Linux MPP/RGA 验收和 Android 视频硬解分开记录。参见[硬件检查](HARDWARE.md)和[故障排查](TROUBLESHOOTING.md)。
