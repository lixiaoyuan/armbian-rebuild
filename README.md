# D3588｜ATV 刷机后安装 Android TV

本地编译请看 [Linux 本地构建与命令速查](docs/local-build.md)，或运行 `bash build-local.sh help`。

GitHub Actions 只提供 `server` 和 `atv`。以下步骤适用于刚刷好的 **`atv` 镜像**。它已预装 Waydroid 和 `atv` 管理工具，只缺 Android TV 的 system 和 vendor 镜像。无需再用 `apt` 安装，也不用手动执行 `waydroid init`。

## 1. 在板子上准备接收目录

接好 HDMI，完成 Armbian 首次设置，用第一个普通用户登录。运行：

```bash
id
hostname -I
df -h "$HOME" /etc
mkdir -p "$HOME/atv"
sudo atv status
```

记下用户名和局域网 IP。确认 `id` 显示 UID 为 `1000`，用户属于 `video`、`render` 和 `audio` 组。两个 ZIP 共约 1 GiB，上传后 `/etc` 所在分区还需至少 4 GiB 空闲空间，另留空间给 Android 数据。

看到 `Not initialized` 就继续。已初始化的板子不用重新上传或导入，直接启动即可。

## 2. 在 Windows PowerShell 上传两个 ZIP

把示例中的 `armbian` 和 `192.168.5.132` 换成上一步的用户名和 IP。保留两个 ZIP 的原文件名，**不要解压**。

```powershell
Set-Location 'D:\Github\armbian-rebuild'
$board = 'armbian@192.168.5.132'
scp .\lineage-23.2-20260313-MAINLINE-waydroid_tv_arm64-vendor.zip .\lineage-23.2-20260315-GAPPS-waydroid_tv_arm64-system.zip "${board}:atv/"
```

按提示输入板子用户的密码。等两个文件都传完，再回到板子终端。无需开启 root SSH。

## 3. 在板子上导入并启动

用刚才接收文件的同一用户执行：

```bash
sudo atv import "$HOME/atv" && sudo atv start
sudo atv status
```

`atv import` 会校验两个 ZIP、解压镜像并离线初始化 Waydroid。看到 `Container: RUNNING` 后，在电视上完成 Android TV 首次设置。

默认手动启动。以后重启板子只需执行 `sudo atv start`，无需再次导入。若启动失败，用 `sudo atv log` 查看日志。

## 4. GitHub Actions：Server 和 ATV 分别包含什么？

只用 Linux 或自己搭建图形环境，选 **`server`**。要运行 Android TV，选 **`atv`**，刷机后按上面第 1～3 步导入并启动。`atv` 包含 `server` 的全部板级修复和图形环境，额外预装 Waydroid、音频和管理工具，**不内置 Android TV 16 的 system、vendor 镜像**。

手动运行 `D3588 Armbian` 时，`variant` 默认是 `server`，每次只构建所选版本。构建成功后，工作流上传 `.img.xz` 和 SHA256 校验文件，并发布到 GitHub Releases。镜像按北京时间的打包日期命名，例如 `D3588-Trixie-ATV-6.18.67-20261214.img.xz`，校验文件在镜像名后加 `.sha256`。同一天的不同构建通过 Release Tag 区分。

下表说明构建脚本做了什么，不代表每项都已通过实机测试。

| 功能 | `server` | `atv` |
| --- | --- | --- |
| 基础系统 | Debian 13 Trixie ARM64 命令行，无完整桌面；指定 Linux `v6.18.67`，安装内核头文件 | 同 Server |
| 启动与设备树 | Vendor U-Boot 2017.09、RockUSB Loader 支持；默认加载 `rk3588-lz-d3588-R1.dtb`，保留原树回退 | 同 Server |
| Wi-Fi 与蓝牙 | AIC8800 SDIO 驱动，时钟改为 25 MHz、Phase 改为 0 后重编 DKMS；蓝牙 UART 配置为 `/dev/ttyS4` | 同 Server |
| HYM8563 RTC | 启动时若缺少 `/dev/rtc0`，服务尝试重新绑定 RTC | 同 Server |
| GPU 驱动与检测 | Mesa Backports（26.1.6 起）、Panfrost / PanVK，预装 `mesa-utils` 和 `vulkan-tools` | 同 Server |
| Weston Kiosk 全屏 | `d3588-weston` 动态识别 DRM 显示控制器，手动启动 | `atv start` 会启动 Weston，需连接 HDMI-A-1 |
| Waydroid、LXC | 不预装 | 构建时预装，刷机后无需再用 `apt` 安装 |
| PipeWire、WirePlumber 与 HDMI 音频 | 不配置 ATV 音频 | 预装音频组件；启动 ATV 时尝试将 HDMI0 设为默认输出，不可用时保留原输出 |
| Android TV 16 离线初始化 | 不提供导入工具 | 手动上传两个 ZIP；`atv import` 校验、解压并初始化 Waydroid |
| H.264 / H.265 解码器注册 | 不适用 | 导入时写入 `media_codecs.xml`，注册 FFmpeg 解码器；不等于已启用 RK3588 硬解 |
| `atv` 命令与 `d3588-atv.service` | 不安装 | 支持启停、重启、状态和日志；默认不自启，初始化后可用 `sudo atv enable` 开启、`sudo atv disable` 关闭开机自启 |

### 两个版本的设备树和可选工具

| 项目 | 当前状态 |
| --- | --- |
| P0 Journal 持久化、Netconsole | 两版均未接入 P0 持久化配置和板端发送程序；Windows 接收程序在电脑端运行。`atv log` 能查看日志，不代表已开启跨重启持久化。 |
| D-3588 DTS 源码 | [完整 R1 DTS](dts/rk3588-lz-d3588-R1.dts) 与 [实测 DTB](userpatches/extensions/custom-lz-dtb/rk3588-lz-d3588-R1.dtb) 配套，构建使用固定二进制。 |
| RKVDEC R1/R2、AV1 IOMMU A1 | server、atv 默认 R1；R2 和 A1 仍仅供实验。Linux 短片硬解已通过；现有 Android 16 仍为软件解码，见 [Android 实测](docs/P2.3-ANDROID16.md)。 |
| 专用检测脚本和视频样片 | [tools/linux](tools/linux/) 已收录 `check-gpu.sh`、`check-hardware.sh`、`check-video.sh`、探测源码和样片，未自动复制到镜像。 |

核对入口：[Actions 工作流](.github/workflows/build-armbian.yml) · [版本选择](tools/ci/prepare.sh) · [内核与蓝牙配置](userpatches/config-opi5plus.conf) · [板级修复](userpatches/extensions/custom-lz-dtb/) · [图形环境](userpatches/extensions/d3588-graphics/) · [ATV 安装与管理](userpatches/extensions/d3588-atv/)
