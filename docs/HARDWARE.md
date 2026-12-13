# 硬件验收：先检查基础系统，再看 GPU

[返回首页](../README.md) · [Android TV 使用与导入](WAYDROID.md) · [故障排查](TROUBLESHOOTING.md)

## 新板先做这一步

以下命令在板子的终端运行，不要求已下载仓库，也不会启动 Android TV。

```bash
cat /proc/device-tree/model; echo
uname -r
systemctl --failed --no-pager
lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS
ip -br link
ls -l /dev/dri/by-path/
cat /proc/asound/cards
```

| 看哪里 | 参考结果 |
|---|---|
| 板型和内核 | `Liontron D-3588`，当前项目目标 `6.18.67-current-rockchip64` |
| 系统和存储 | 没有失败服务，根分区位于预期介质。发现磁盘不代表已挂载。 |
| 网络 | 正在用的网口应为 UP；其他未接线网口或 Wi-Fi 为 DOWN 不一定是故障。 |
| 显示和音频 | 可见 GPU 渲染节点、显示控制器和对应 HDMI 声卡。枚举成功不等于能实际出图或发声。 |

如果是 Server 版且不使用图形界面，可以先停在这里。若新装的是 ATV 版，确认基础系统正常后可直接去 [首次导入](WAYDROID.md)。

## 需要进一步检查时

下面的脚本需要**在板子上有仓库副本**，从仓库根目录执行，不是 Windows 命令。原始 DTB 且 ATV 已停止时执行 `bash tools/linux/check-hardware.sh base`。它要求对应内核，检查设备绑定，不播放视频。

用普通用户执行 `bash tools/linux/check-gpu.sh gbm`。如果 Weston 已在运行，用同一用户执行 `bash tools/linux/check-gpu.sh wayland`。参考渲染器为 `Mali-G610 MC4 (Panfrost)`，Vulkan 驱动为 `panvk`。需要手动测试全屏动画时看 [Weston 说明](../userpatches/extensions/d3588-graphics/README.md)。

## 只给驱动维护者

项目保留厂商 U-Boot 和 RockUSB、RTC HYM8563 重绑定、AIC8800 SDIO 25 MHz / phase 0 以及蓝牙 UART 配置。板级 DTS 旧注释里的 AP6212 不是当前构建选择，具体以驱动绑定为准。无线、蓝牙、遥控器和实际听音要分别验收。

**只有一块 eMMC 时，不要运行视频硬解实验。** 先看 [独立介质与历史故障](../dts/D3588-P21-offline/README.md)。`tools/linux/check-video.sh` 需要独立 SD 根分区、明确的实验模式及 `--isolated-lab`；根分区在 SD 不代表启动固件也在 SD。需要 GStreamer 1.26 tools、base、good、bad 及 v4l2codecs。R1/R2 仅测 AVC、HEVC、VP9；A1 仅测 AV1。脚本核对合成样片、输出字节数及 MD5，硬件中断增量仍需人工核对。`request-probe.c` 只探测 Android ARM64 接口。
