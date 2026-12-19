# 按症状排查

[返回首页](../README.md) · [电视启停与导入](WAYDROID.md) · [基础硬件检查](HARDWARE.md) · [蓝牙已连但无输入、确认键无响应](BLUETOOTH.md)

## 卡死、SSH 失联或刚重新上电

**先留在 Linux 控制台，不启动 ATV，不重跑故障视频。** 如果还能进入终端，先保留本轮日志。重新上电后用 `--list-boots` 确认故障是哪一次启动，下面的 `-1` 指上一次，`0` 指本次。

```bash
journalctl --list-boots --no-pager
sudo journalctl -k -b -1 -o short-monotonic --no-pager | tail -100
sudo journalctl -k -b 0 -p err --no-pager
sudo ls -la /sys/fs/pstore /var/lib/systemd/pstore
systemctl --failed --no-pager
```

断电可能丢失最后几秒或更长时间的日志，空记录不能证明没有故障。本地若有单独的 `D3588-P0` 工具，可按其 README 核对相应时间段的接收日志；新构建的镜像不自动安装它。

旧主线 R1 实验中热卸载 RKVDEC 时在 `rk_iommu_release_device` 出现过内核 Oops；另一次 AV1 超时后整机失联，根因未确认。不要在唯一 eMMC 刷实验 DTB，也不要用 ConfigFS 反复加载卸载。出现 watchdog、IOMMU fault、无硬件中断或 SSH 失联就结束本轮。

## `atv` 找不到或无法导入

运行 `command -v atv`。Server 默认不含 ATV；旧板上的管理脚本可能没有 `import`。已初始化的板子不需要重导。查看 [两个正确的文件名和恢复条件](WAYDROID.md)，不要把旧备份当成 Android 镜像。

## HDMI 黑屏、电视没声音

先查 `sudo atv status` 和 `sudo atv log`。确认 UID 1000 的 D-Bus 会话可用、tty8 和 wayland-0 没有被占用。Weston kiosk 没有客户端时会显示空白背景。Server 手动运行 `d3588-weston` 时直接查看终端输出。

```bash
grep -H '^DRIVER=' /sys/class/drm/card[0-9]*/device/uevent /sys/class/drm/renderD*/device/uevent
grep -H . /sys/class/drm/card*-HDMI-A-*/status
sudo journalctl -b -u d3588-weston --no-pager | grep -Ei 'Using card|renderer|failed|error'
aplay -l
```

应能找到 `rockchip-drm`、`panthor` 和已连接的 HDMI 输出。两个接口均连接时仅使用 HDMI-A-1。逐口拔插并重启 ATV，核对编号与物理端口。如果缺少 Panthor，检查运行内核、BSP DTB 和固件加载日志。出现软件渲染时保留完整日志，不安装 `libmali`，不要叠加旧主线 overlay。

用 UID 1000 用户运行 `pactl get-default-sink`、`pactl list short sinks` 和 `pactl list sinks`。默认按 HDMI-A-1 → HDMI0、HDMI-A-2 → HDMI1 匹配实际输出名称或声卡属性。找不到时保留原输出。核对 `alsa.card_name` 和 `device.bus_path`，必要时用 `pactl set-default-sink` 指定实际名称。未播放时 SUSPENDED 属于正常情况。

## Waydroid 容器未启动

```bash
sudo atv log
sudo lxc-checkconfig
ls -l /dev/*binder* /dev/binderfs/
grep -w binder /proc/filesystems
findmnt -t cgroup2
ip link show waydroid0
```

检查内核的 Binder IPC、binderfs、命名空间、cgroups、memfd、网桥、veth 和 OverlayFS。驱动内建时 `lsmod` 可能没有记录。BSP 可预建 `binder`、`hwbinder`、`vndbinder` 及 `anbox-` 前缀节点，需结合容器日志判断实际选择。未挂载 binderfs 或停止后网桥消失都不能单独判定故障。不要手工放宽所有设备权限。

## 画面流畅但视频卡顿

GLES 加速、DRM PRIME 和 Android 的 `hw-accelerated` 标志不能单独证明视频硬解。旧主线 R1 的 Stateless Request 实验结论只适用于原内核。BSP 6.1 先在 Linux 上分别跑 MPP 解码和 RGA 图像处理并核对输出。当前未移植 Android 解码后端，Android 视频硬解不在本轮验收范围内。
