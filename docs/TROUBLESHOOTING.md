# 按症状排查

[返回首页](../README.md) · [电视启停与导入](WAYDROID.md) · [基础硬件检查](HARDWARE.md)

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

此前热卸载 RKVDEC 时在 `rk_iommu_release_device` 出现过内核 Oops；另一次 AV1 超时后整机失联，根因未确认。不要在唯一 eMMC 刷实验 DTB，也不要用 ConfigFS 反复加载卸载。出现 watchdog、IOMMU fault、无硬件中断或 SSH 失联就结束本轮，详见 [实验记录](../dts/D3588-P21-offline/README.md)。

## `atv` 找不到或无法导入

运行 `command -v atv`。Server 默认不含 ATV；旧板上的管理脚本可能没有 `import`。已初始化的板子不需要重导。查看 [两个正确的文件名和恢复条件](WAYDROID.md)，不要把旧备份当成 Android 镜像。

## HDMI 黑屏、电视没声音

先查 `sudo atv status` 和 `sudo atv log`。确认 HDMI-A-1 已连接、UID 1000 用户和 D-Bus 会话存在、tty8 和 wayland-0 没有被其他程序占用。Weston kiosk 没有客户端时本来就是空白。原系统首启曾发生一次合成服务退出，需区分一次恢复和反复崩溃。

若有画面没声音，以电视会话用户运行 `pactl get-default-sink` 和 `pactl list short sinks`，确认是否选中 HDMI0。设备显示 SUSPENDED 可能只是暂时没有音频流。

## 画面流畅但视频卡顿

GLES 加速、DRM PRIME 和 Android 的 `hw-accelerated` 标志都不能单独证明视频硬解已启用。此前 Android 容器能申请 Request，但 AVC、HEVC 播放时 RKVDEC 中断没有增加。当前仍需适配 Stateless Request 后端，不要靠扩大设备权限来替代驱动适配。
