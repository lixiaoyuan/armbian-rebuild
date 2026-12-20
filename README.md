# D-3588 Armbian 构建与 Android TV 安装

本项目以 Orange Pi 5 Plus 为构建基板，为 Liontron D-3588（RK3588）生成 Debian 13 Trixie ARM64 镜像。两版共用 Rockchip 6.1 BSP、Panthor、Mesa 和 Weston，每次构建一个版本。**可以直接构建 ATV，无需先生成 Server 镜像。**

- **Server** 适合运行 Linux 服务或自行配置图形应用。预装 Mesa 和 Weston，默认进入命令行。
- **ATV** 在相同配置上增加 Waydroid、LXC、音频服务和 `atv` 管理工具。刷机后还需[导入 Android TV 镜像](#刷机后安装-android-tv)。

[项目路线图](ROADMAP.md) · [旧版迁移](#从旧镜像切换) · [构建镜像](#构建镜像) · [构建流程](#构建流程) · [构建插件](#构建插件) · [关键文件](#关键文件) · [版本对照](#版本对照) · [刷机后安装 Android TV](#刷机后安装-android-tv)

## 迁移与后续计划

**蓝牙遥控器（2026-12-19）。** Server 和 ATV 构建已加入 AIC8800 SDIO U03 蓝牙补丁 `8eba65e` 和 CMCC 确认键规则。现有 eMMC 实测能回连并打开电视应用。新镜像仍需独立验收。见[配对、固件校验、按键与回滚](docs/BLUETOOTH.md)。

**P3.1 进行中。** [12 月 18 日板端复查](docs/HARDWARE.md#2026-12-18-实机初检)已验证蓝牙扫描、Wayland EGL、PanVK 绘制和 Android 16 的 G610 渲染。Linux 在 eMMC 临时测试中通过了 H.264 硬解和 RGA 缩放，Android 播放器硬解仍待验证。Server 和 ATV 的共用安装脚本已补齐 `bluez`、`rfkill`。两版都需重建并记录摘要，[旧镜像摘要](CHANGELOG.md)仅适用于原构建。

先用独立 SD 卡验证引导、救援和基础硬件，再测图形、Linux MPP/RGA 和 Waydroid。[P4 Android 硬解实验](docs/P4-ANDROID-MPP.md)已开始，原版 MediaCodec 默认仍用 FFmpeg 软解 H.264。详见 **[项目路线图与阶段进度](ROADMAP.md)**。

### 从旧镜像切换

1. 备份系统和应用数据，保留可启动的旧卡或完整旧镜像。按下文构建或下载目标版本。复用旧工作区时先看[本地迁移说明](docs/local-build.md#新机器或迁移)，不要续跑旧内核任务。
2. 校验镜像，在独立 SD 卡上写入完整镜像。先保留 eMMC 和 SPI 原状，按[刷机与救援步骤](docs/HARDWARE.md)确认实际引导来源、根盘和恢复方式。
3. 首次启动核对 `uname -r` 为 `6.1.x-vendor-rk35xx`，`/boot/armbianEnv.txt` 里应有 `fdtfile=rockchip/rk3588-lz-d3588-bsp61.dtb`。记录 `/boot/d3588-kernel-commit`。需要回退时换回旧卡或恢复完整旧镜像。仅改 `fdtfile` 或运行构建机的 `rollback` 都无法跨内核回退。

## 构建镜像

Server 和 ATV 都需要[预编译 Weston 运行包](packages/README.md)。如果图形扩展里还没有运行包及校验文件，请先在 Linux 构建机执行 `make -C packages release-linux`，将两份文件一起提交。之后构建镜像直接复用。

### Linux 本地构建

在 Linux x86_64 主机上，用有 sudo 权限的普通用户进入仓库根目录。以下两条构建命令任选一条，省略参数时默认构建 `server`。不要用 sudo 运行整个脚本。

```bash
bash build-local.sh server
bash build-local.sh atv
```

两个版本共用工作区和缓存，需串行执行。成功后进入 `dist/server-<任务号>/` 或 `dist/atv-<任务号>/`，执行 `sha256sum -c *.sha256` 校验镜像。文件名按北京时间的打包日期生成，例如 `D3588-Trixie-ATV-6.1.172-20261216.img.xz`。

构建中断时，先运行 `bash build-local.sh status` 查看任务，再用 `bash build-local.sh resume` 继续。若已修改项目配置且想重新准备，先用 `bash build-local.sh cancel` 放弃中断任务记录，再发起新构建。`cancel` 保留缓存和文件，不能停止正在运行的进程。代理、预取、更新与回退见 [本地构建命令速查](docs/local-build.md)。

### GitHub Actions 构建

进入 **Actions → D3588 Armbian → Run workflow**，在 `variant` 中选择 `server` 或 `atv`。工作流检出上游仓库，运行与本地共用的自检、扩展选择和打包脚本。构建产物保留 14 天，发布任务会复核 SHA256，再将镜像和校验文件发布到 GitHub Releases。同日多次构建通过 Release 标签中的提交短哈希、运行 ID 和尝试次数区分。本地构建只写入 `dist/`。

## 构建流程

本地入口 [build-local.sh](build-local.sh) 切换到项目根目录，再调用 [build.py](tools/local/build.py)。从 `main()` → `dispatch()` → `LocalBuild.start()` → `LocalBuild.build()` 可以追踪一次新构建。

```mermaid
flowchart TD
    A["本地构建或 GitHub Actions"] --> B["准备 armbian/build 和 armbian/os"]
    B --> C["运行自检，合并上游和项目 userpatches"]
    C --> D{"prepare.sh 选择版本"}
    D -->|server| E["八个公共扩展"]
    D -->|atv| F["八个公共扩展 + rkx-atv"]
    E --> G["compile.sh build opi5plus"]
    F --> G
    G --> H["构建或复用组件，执行扩展钩子，生成镜像"]
    H --> I["package.sh 校验、重命名并生成 SHA256"]
    I --> J["本地 dist 目录"]
    I --> K["Actions 产物和 GitHub Releases"]
```

本地和 CI 共用[固定的构建框架](docs/BUILD.md)。本地 `update` 更新 `armbian/os`。内核跟随 `rk-6.1-rkr7.2`，实际补丁号可能变化，镜像内的 `/boot/d3588-kernel-commit` 记录源码提交。

| 本地阶段 | 主要操作 | 中断后如何继续 |
| --- | --- | --- |
| `prepare_build()` | 按需安装构建依赖，运行自检。先复制 `armbian/os` 的 `userpatches/`，再用本项目的同名文件覆盖，最后替换框架配置并隔离旧镜像。 | 重新准备配置和扩展列表。 |
| `compile_image()` | 检查 U-Boot 下载缓存，调用 Armbian 框架。两版都使用 `BOARD=orangepi5-plus`、`BRANCH=vendor`、`RELEASE=trixie`、`BUILD_DESKTOP=no`、`BUILD_MINIMAL=no`，仅 `ENABLE_EXTENSIONS` 不同。 | 用已保存的扩展列表重新调用框架。由框架判断能否复用内核、DEB 和根文件系统缓存。 |
| `package_image()` | 要求输出目录中恰好有一个 `.img.xz`，检查文件名中的内核版本，执行 `xz -t`，移动并重命名镜像，生成和验证 SHA256。 | 若唯一镜像已移入目标目录，检查压缩包并补全缺失的校验文件。 |

默认工作区中，`build/armbian/` 保存编译框架，`build/os/` 保存上游配置，`build/local/state.json` 记录固定版本和未完成阶段。**修改配置请编辑仓库根目录下的 [userpatches](userpatches/)**，新构建会替换 `build/armbian/userpatches/` 中的内容。

## 构建插件

Armbian 把构建插件称为扩展（extension）。[prepare.sh](tools/ci/prepare.sh) 生成 `ENABLE_EXTENSIONS` 列表，框架在相应阶段调用扩展中的钩子函数。本仓库的扩展统一使用 `rkx-` 前缀。板上命令、服务名和安装路径保持兼容。

| 扩展 | 启用版本 | 作用与源码入口 |
| --- | --- | --- |
| `radxa-aic8800` | 两版 | Armbian 上游扩展，按[板级配置](userpatches/config-opi5plus.conf)安装 AIC8800 SDIO 驱动并配置蓝牙。 |
| `rkx-uboot` | 两版 | [构建钩子](userpatches/extensions/rkx-uboot/rkx-uboot.sh)选择厂商 U-Boot，配置 Loader 和按键。 |
| `rkx-kernel` | 两版 | [构建钩子](userpatches/extensions/rkx-kernel/rkx-kernel.sh)配置并校验内核、Panthor 固件和源码版本，提供目标内核 ABI 查询。 |
| `rkx-dtb` | 两版 | [构建钩子](userpatches/extensions/rkx-dtb/rkx-dtb.sh)安装 BSP 设备树，设置并校验启动参数和 DTB 摘要。 |
| `rkx-rtc` | 两版 | [构建钩子](userpatches/extensions/rkx-rtc/rkx-rtc.sh)安装并启用 HYM8563 重新绑定服务。 |
| `rkx-aic8800` | 两版 | [构建钩子](userpatches/extensions/rkx-aic8800/rkx-aic8800.sh)调整 SDIO 时序，使用 rkx-kernel 的 ABI 重建 DKMS 模块，校验并安装蓝牙补丁。 |
| `rkx-remote` | 两版 | [构建钩子](userpatches/extensions/rkx-remote/rkx-remote.sh)安装 CMCC 按键映射，仅 ATV 安装并启用自动配对服务。 |
| `rkx-graphics` | 两版 | [图形钩子](userpatches/extensions/rkx-graphics/rkx-graphics.sh)在目标根文件系统中运行[安装脚本](userpatches/extensions/rkx-graphics/install-graphics.sh)，部署 [Weston 启动器](userpatches/extensions/rkx-graphics/d3588-weston)和[全屏配置](userpatches/extensions/rkx-graphics/weston-waydroid.ini)。见[上板验收步骤](userpatches/extensions/rkx-graphics/README.md)。 |
| `rkx-atv` | 仅 ATV | [ATV 钩子](userpatches/extensions/rkx-atv/rkx-atv.sh)复制管理工具和配置，在目标系统内运行[依赖安装脚本](userpatches/extensions/rkx-atv/install-atv.sh)。默认关闭自启，刷机后再初始化 Android。 |

### 按构建阶段定位钩子

- **配置引导程序**。`post_family_config` 选择厂商 U-Boot，`post_config_uboot_target` 调整按键、USB 和 Loader 选项。此处使用 `rk3588-evb` 作为 U-Boot 自身的设备树。
- **安装内核包后**。`post_install_kernel_debs` 阶段安装图形环境、按版本安装 ATV 依赖，并将 AIC8800 SDIO 时钟和相位改为 25 MHz、0，针对目标内核重编 DKMS 模块。
- **写入启动环境**。`image_specific_armbian_env_ready` 将 Linux 的 `fdtfile` 指向 BSP 专用 DTB，回退须刷回完整旧镜像。此阶段还会安装 HYM8563 RTC 重新绑定服务。

## 关键文件

| 要做的事 | 从哪里看起 |
| --- | --- |
| 调整本地构建、下载或恢复策略 | [本地调度](tools/local/build.py)管理版本、任务和缓存。[gitball.py](tools/local/gitball.py)负责预取 U-Boot 或内核 Git 包。 |
| 修改内核、固件或蓝牙串口 | [config-opi5plus.conf](userpatches/config-opi5plus.conf)指定 `vendor`、完整固件、内核头文件和蓝牙 UART `/dev/ttyS4`。升级内核时同步检查[打包脚本](tools/ci/package.sh)、[测试样例](tools/ci/test.sh)和[发布工作流](.github/workflows/build-armbian.yml)中的版本限制。 |
| 新增插件或改变版本组合 | 在 [extensions](userpatches/extensions/) 中放置扩展，由 [prepare.sh](tools/ci/prepare.sh) 选择启用版本，并在[离线自检](tools/ci/test.sh)中覆盖两个变体。 |
| 更新设备树 | 按 [BSP 编译说明](dts/README.md)同步更新 DTS、DTB 和 [STABLE.sha256](dts/STABLE.sha256)。构建直接安装仓库中的二进制。 |
| 排查 Android 导入 | [manifest.json](userpatches/extensions/rkx-atv/manifest.json)记录两个 ZIP 的文件名、哈希和解压后大小。[import.py](userpatches/extensions/rkx-atv/import.py)校验并导入镜像，初始化 Waydroid，安装[解码器配置](userpatches/extensions/rkx-atv/media_codecs.xml)。 |
| 排查 ATV 启停 | [systemd 服务](userpatches/extensions/rkx-atv/d3588-atv.service)调用 [atv](userpatches/extensions/rkx-atv/atv) 的 `_up` 和 `_down`，管理 HDMI 音频、容器、tty8、Weston 和 Android 会话，停止时恢复宿主机状态。 |

在装有 `dtc`、`rsync`、`xz` 和 Python 3 的 Linux 环境中，可从仓库根目录运行 `bash tools/ci/test.sh`。它用临时目录测试两版配置、设备树、部分安装钩子、[ZIP 导入校验](tools/ci/test-import.py)和打包规则。完整镜像构建、启动和硬件验收仍需单独进行。

## 版本对照

下表说明构建脚本做了什么，不代表每项都已通过实机测试。

| 功能 | `server` | `atv` |
| --- | --- | --- |
| 基础系统 | Debian 13 Trixie ARM64 命令行，无完整桌面；使用 Linux `6.1.x-vendor-rk35xx`，安装内核头文件 | 同 Server |
| 启动与设备树 | Vendor U-Boot 2017.09、RockUSB Loader 支持；默认加载 `rk3588-lz-d3588-bsp61.dtb` | 同 Server |
| Wi-Fi 与蓝牙 | AIC8800 SDIO 驱动，时钟改为 25 MHz、Phase 改为 0 后重编 DKMS；蓝牙 UART9m0 通过串口别名映射到 `/dev/ttyS4` | 同 Server |
| HYM8563 RTC | 启动时若缺少 `/dev/rtc0`，服务尝试重新绑定 RTC | 同 Server |
| GPU 驱动与检测 | 内核 Panthor，Mesa Backports（26.1.6 起）提供 Panfrost / PanVK，预装 `mesa-utils` 和 `vulkan-tools` | 同 Server |
| Weston Kiosk 全屏 | `d3588-weston` 动态识别 DRM 显示控制器，手动启动 | `atv start` 会启动 Weston，自动选择已连接的 HDMI，优先 HDMI-A-1 |
| Waydroid、LXC | 不预装 | 构建时预装，刷机后无需再用 `apt` 安装 |
| PipeWire、WirePlumber 与 HDMI 音频 | 不配置 ATV 音频 | 预装音频组件；启动 ATV 时按已连接端口选择 HDMI 音频，不可用时保留原输出 |
| Android TV 16 离线初始化 | 不提供导入工具 | 手动上传两个 ZIP；`atv import` 校验、解压并初始化 Waydroid |
| H.264 / H.265 解码器注册 | 不适用 | 导入时写入 `media_codecs.xml`，注册 FFmpeg 解码器；不等于已启用 RK3588 硬解 |
| `atv` 命令与 `d3588-atv.service` | 不安装 | 支持启停、重启、状态和日志；导入后开机自动进入 Android，无需本地登录；`sudo atv disable` 可关闭自启 |

### 刷机前后核对

上游 vendor 默认还启用了厂商 Mali 驱动。项目要求 `CONFIG_DRM_PANTHOR=m`，关闭 Midgard、Bifrost、Valhall 和 Mali400，并检查成品内核、模块和根文件系统，禁止 `mali_kbase` 和 `libmali`。G610 仍需要 CSF 微控制器固件。CLI 镜像直接使用板级 Panthor 节点，无需桌面 overlay。

运行[硬件验收步骤](docs/HARDWARE.md)中的脚本前，将包含[板端工具和样片](tools/linux/)的仓库复制到板上。

## 刷机后安装 Android TV

以下步骤仅适用于已刷入 **ATV 镜像** 的设备。Waydroid 和管理工具已预装，可直接导入两个 ZIP，无需手动执行 `waydroid init`。

### 1. 在板子上准备接收目录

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

### 2. 在 Windows PowerShell 上传两个 ZIP

把示例中的 `armbian` 和 `192.168.5.132` 换成上一步的用户名和 IP。保留两个 ZIP 的原文件名，**不要解压**。

```powershell
Set-Location 'D:\Github\armbian-rebuild'
$board = 'armbian@192.168.5.132'
scp .\lineage-23.2-20260313-MAINLINE-waydroid_tv_arm64-vendor.zip .\lineage-23.2-20260315-GAPPS-waydroid_tv_arm64-system.zip "${board}:atv/"
```

按提示输入板子用户的密码。等两个文件都传完，再回到板子终端。无需开启 root SSH。

### 3. 在板子上导入并启动

用刚才接收文件的同一用户执行：

```bash
sudo atv import "$HOME/atv"
sudo atv status
```

导入前接好 HDMI。`atv import` 校验并解压两个 ZIP、初始化 Waydroid、启用开机自启并立即启动 Android，随后离线安装 Aerial 和当贝市场，设置默认桌面并禁用配对页和 Google Play 商店。如果电视显示首次设置向导，按提示完成一次。

ATV 启动后自动在所有 IPv4 网卡上转发 ADB（TCP 5555）。首次连接需在电视上确认电脑指纹，详见[局域网 ADB 指南](docs/WAYDROID.md#局域网-adb)。

以后开机自动进入 Android，无需在电视上登录 Linux。通过 SSH 运行 `sudo atv status` 或 `sudo atv log` 检查服务。旧板补装和恢复方法见[ATV 应用配置](docs/WAYDROID.md#安装-aerial-桌面和当贝市场)。
