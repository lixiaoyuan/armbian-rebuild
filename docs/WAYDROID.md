# Android TV：日常使用与首次导入

[返回首页](../README.md) · [选镜像](BUILD.md) · [故障排查](TROUBLESHOOTING.md)

## 已经装过 Android TV

在板子本地终端或 SSH 里先执行：

```bash
sudo atv status
```

`RUNNING` 表示会话正在运行；`STOPPED` 表示当前未运行，**不是要重装**。确认板子状态正常、HDMI 已接好后，需要看电视才执行 `sudo atv start`。若刚发生卡死，先看 [恢复检查](TROUBLESHOOTING.md)。

| 想做什么 | 在板上执行 |
|---|---|
| 启动电视全屏 | `sudo atv start` |
| 关掉电视会话，返回 Linux 控制台 | `sudo atv stop` |
| 只重启电视会话，不重启整机 | `sudo atv restart` |
| 查容器、GPU 和输出状态 | `sudo atv status` |
| 看最近日志 | `sudo atv log` |
| 启用或取消开机启动 | `sudo atv enable` 或 `sudo atv disable` |

默认手动启动。先验证手动启停和重启，再考虑开机自启；新镜像的开机自启尚未实机验证。`disable` 不会停止当前会话。正常停止时管理器尝试恢复原终端、设备模式位和 IPv4 转发，音频用户服务可能仍保留。

## 只有新装 ATV 镜像才需要导入

新版 `atv status` 显示 `Not initialized` 时才走下面的步骤。Server 镜像默认没有 `atv` 命令；旧板手动安装的管理器也可能没有 `import` 子命令。不要用历史 ZIP 覆盖新脚本。

### 在电脑上准备两个原始 ZIP

| 下载 | 文件名 |
|---|---|
| [System](https://sourceforge.net/projects/waydroid-atv/files/images/system/waydroid_tv_arm64/) | `lineage-23.2-20260315-GAPPS-waydroid_tv_arm64-system.zip` |
| [Vendor](https://sourceforge.net/projects/waydroid-atv/files/images/vendor/waydroid_tv_arm64/) | `lineage-23.2-20260313-MAINLINE-waydroid_tv_arm64-vendor.zip` |

电脑项目根目录已有这两个文件就不必重复下载。**不要改名或解压，不要用 `D3588-ATV-23.2.zip`。** 两个包来自社区 WayDroid-ATV；[清单](../userpatches/extensions/d3588-atv/manifest.json) 的 SHA-256 来自实测副本，不是发布方签名。仅使用可信且获授权的镜像，不加入 Git 或再次分发。

### 在新板上检查用户和空间

```bash
getent passwd 1000
id "$(id -nu 1000)"
df -h /etc
sudo mkdir -p /srv/atv
```

确认 UID 1000 是预期的普通用户，具有 `video`、`render`、`audio` 组权限。若调整用户组，重新登录后再继续。接好 HDMI-A-1，确保 tty8 和 wayland-0 空闲。除了 ZIP 本身，至少留出 4 GiB 给导入过程，另留 Android 用户数据空间。

### 从电脑上传，再在板子上导入

把两个 ZIP 用 SFTP 或 SCP 传到板上的 `/srv/atv/`。如果已允许 root SSH，可在电脑项目根目录的 PowerShell 中运行，按实际地址替换示例 IP：

```powershell
scp .\lineage-23.2-20260315-GAPPS-waydroid_tv_arm64-system.zip .\lineage-23.2-20260313-MAINLINE-waydroid_tv_arm64-vendor.zip root@192.168.5.132:/srv/atv/
```

回到板子终端：

```bash
sudo atv import /srv/atv
sudo atv start
sudo atv status
```

导入无需在线下载 Android。成功后在电视上完成首次设置与配对。默认选择 HDMI0。看到 `Mali-G610 … Panfrost` 代表图形加速，不代表 Android 视频硬解、Widevine 或商业流媒体认证已通过。

## 导入失败时

如需单独验证电脑上的两个 ZIP，在项目根目录运行 `python -I userpatches/extensions/d3588-atv/import.py --verify .`，临时目录需能放下最大 ZIP。导入器核对摘要、单成员文件名、大小和 CRC，拒绝覆盖。它将两份 IMG 放到 `/etc/waydroid-extra/images`，离线初始化并写入 H.264/HEVC 注册覆盖层，不改原 IMG。

只有本工具留下 `/etc/waydroid-extra/.d3588-pending`、已排除故障且容器停止时，才执行 `sudo atv import --resume`。不要为了重试而删除已有 Android 数据。Waydroid 运行期间会放宽部分设备权限，不适合不可信多用户环境。
