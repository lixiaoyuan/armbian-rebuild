# 已知问题

**无法启动或失联**：不要把实验 DTB 写入唯一 eMMC。保持独立的可启动介质；一旦出现 watchdog、IOMMU fault、无中断或 SSH 失联，停止本轮，不反复触发。热卸载曾触发 `rk_iommu_release_device` 崩溃，另一次 AV1 超时后发生失联，根因未证实。禁止用 ConfigFS 反复加载卸载。恢复后先保留 CLI，检查 `journalctl -k -b -1` 和 `/sys/fs/pstore`，断电时可能没有记录。

**ATV 黑屏**：先 `sudo atv status`、`sudo atv log`。确认 HDMI-A-1 已连接、UID 1000 用户和用户 D-Bus 存在、tty8 和 wayland-0 未被其他程序占用。Weston kiosk 无客户端时本来就是空白。HDMI 正常但缺声时以会话用户查 `pactl get-default-sink`。原系统首启曾出现一次合成服务退出，需区分一次恢复与持续崩溃。

**视频卡顿**：不要把 GLES、DRM PRIME 或 Android `hw-accelerated` 标志当硬解证明。临时设备映射下 Android 能申请 Request，但 AVC、HEVC 的 RKVDEC IRQ 没有增加。继续适配需要匹配 ARM64 镜像的 Stateless Request 后端。不要扩大媒体节点权限来替代驱动适配。
