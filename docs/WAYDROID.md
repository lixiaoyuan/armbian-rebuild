# Android TV 16 离线导入

ATV 版预装的是运行环境，不含 Android 或 GApps。使用 [manifest.json](../userpatches/extensions/d3588-atv/manifest.json) 中两个 ARM64 ZIP 的原始文件名。来源为社区 WayDroid-ATV，摘要来自本项目先前实测副本，并非发布方签名。仅使用可信、已获授权的镜像。不需把它们加入 Git，也不要在 GitHub Release 中再次分发。构建时 APT 需要网络；导入这两个镜像本身不需要联网。

首次开机先完成 Armbian 用户初始化，确认 `getent passwd 1000` 是预期的普通用户，`id 用户名` 含 `video`、`render`、`audio`，需要时加入组后重新登录。管理器使用 UID 1000 而非固定用户名，不要把其他人的账户用作电视会话。请接 HDMI-A-1，预留至少 4 GiB 导入空间及额外 Android 数据空间，空出 tty8 和 wayland-0。将两个 ZIP 放在板上同一个目录，例如 `/srv/atv`，不要解压。

```bash
sudo atv import /srv/atv
sudo atv start
sudo atv status
```

只想在电脑验证现有 ZIP 时，从仓库根目录执行 `python3 -I userpatches/extensions/d3588-atv/import.py --verify .`。临时目录需能存下最大 ZIP。实际导入只接受固定摘要、精确文件名、单成员 ZIP、正确大小和 CRC。导入器先在私有目录准备两份 IMG，再移到 `/etc/waydroid-extra/images`，运行 `waydroid init -i /etc/waydroid-extra/images -s GAPPS`。仅在初始化后安装 H.264/HEVC 注册覆盖层 `/var/lib/waydroid/overlay/vendor/etc/media_codecs.xml`。原来的 Android 镜像不改写。失败时不覆盖已有系统；仅在有本工具创建的 `.d3588-pending` 标记、故障已排除且容器服务停止时用 `sudo atv import --resume`。已经在用的旧板子不需要重新初始化。

`sudo atv stop` 关闭电视并尝试恢复原终端、节点模式位和 IPv4 转发。`restart` 重启会话，`log` 读取日志。手动验证后才考虑 `sudo atv enable`；`sudo atv disable` 只取消下次自动启动，不停止当前会话。新镜像未实测开机自启。启动时由 WirePlumber/PipeWire 选择 HDMI0；未找到时检查 `pactl list short sinks`。音频用户服务可能保留在登录会话中。Waydroid 运行时会放宽部分设备权限，不建议不可信多用户使用。

宿主机 Mesa Panfrost、Android GLES 与媒体解码是三条不同验证路径。该配置仅恢复已有 FFmpeg 解码器的注册，不提供 RK3588 VPU、Widevine 或商业流媒体认证保证。Android 首次设置、账户和遥控器配对由用户完成。
