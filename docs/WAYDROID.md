# Waydroid / Android TV 16

仅 ATV 镜像预装 Waydroid、LXC、PipeWire 和 `atv`。先按[首页](../README.md#刷机后安装-android-tv)完成首次设置和文件传输。确认第一位普通用户 UID 为 1000，加入 `video`、`render` 和 `audio` 组。上传后为 `/etc` 所在分区保留至少 4 GiB 空间，另为 Android 数据留出空间。

## 首次离线导入

先接好 HDMI。正式导入和 `--resume` 完成初始化后会立即启动 ATV、开启开机自启并安装内置应用。`--verify` 仅校验 ZIP。

[清单](../userpatches/extensions/rkx-atv/manifest.json)固定了下载地址、SHA-256 和解压后大小。请保留两个 ZIP 的原名和内容。`MAINLINE` 是 Android vendor 文件名的一部分，宿主仍使用 Rockchip BSP 6.1。

- `lineage-23.2-20260315-GAPPS-waydroid_tv_arm64-system.zip`
- `lineage-23.2-20260313-MAINLINE-waydroid_tv_arm64-vendor.zip`

```bash
sudo atv status
# 仅校验时可单独运行下一行。正式导入也会校验。
sudo atv import --verify "$HOME/atv"
sudo atv import "$HOME/atv"
```

导入核对两个 ZIP 的 SHA-256、唯一 IMG、大小和 CRC，随后在板端运行 Waydroid 初始化并保留现有媒体配置覆盖。若两份 IMG 已落盘且存在 `/etc/waydroid-extra/.d3588-pending`，排除初始化错误、停掉 ATV 和 Waydroid 容器后可用 `sudo atv import --resume`。若提示拒绝覆盖，先核对已有系统和备份。已初始化的系统直接启动。

## 局域网 ADB

ATV 启动后，systemd 自动查询 Waydroid 的 `eth0` 地址并将板子的 `0.0.0.0:5555` 转发到 Android 的 TCP 5555。ATV 停止时转发随之关闭，重启时重新查询地址。网线和 Wi-Fi 可以同时使用，新增网卡或板端 IP 变化无需重新配置。

> [!WARNING]
> 所有可达的 IPv4 接口都能收到调试请求，包括公网和 VPN 接口。保留 RSA 授权，仅确认自己电脑的指纹。在不可信网络上请用防火墙限制 TCP 5555 的来源。

在 Windows PowerShell 里选择一个可达的板端地址。以下以有线地址 `192.168.5.132` 为例，使用 Wi-Fi 时请换成对应地址。首次连接在电视上确认指纹，等 `adb devices` 显示 `device` 后安装 APK。

```powershell
adb connect 192.168.5.132:5555
adb devices
adb -s 192.168.5.132:5555 install -r "D:\Downloads\test.apk"
```

若连接失败，运行 `sudo journalctl -b -u d3588-adb -n 40`。如果之前手动启动了 `socat`，请先停止占用 5555 的旧进程。转发失败会自动重试，不影响电视桌面启动。

### 授权弹窗为什么会消失

本项目的 Waydroid 镜像能在 `adb_enabled=0` 时单独启动 `adbd`，此时 Android 调试管理器不会处理授权。开启调试后，如果 `service.adb.tcp.port` 仍为空，LineageOS 23.2 的 [TvUsbDebuggingActivity](https://github.com/LineageOS/android_packages_apps_TvSystemUI/blob/lineage-23.2/src/com/android/systemui/tv/usb/TvUsbDebuggingActivity.java) 会监听 USB 断开事件，导致容器内的授权框立即关闭。日志依次出现 `USB disconnected` 和 `Denying adb confirmation`。

转发服务检查 `ro.adb.secure=1`，声明实际 TCP 端口 `5555` 并开启 `adb_enabled`，仍需本人在电视上授权。遇到其他自定义端口时会拒绝启动。可用 `sudo waydroid shell -- dumpsys adb` 核对 `connected_to_adb=true`，该值仅表示调试管理器已连接，电脑是否获准以 `adb devices` 为准。

### 旧板升级

在板上从本仓库根目录执行以下命令。若本地改过 `atv`，请先备份。无需重新导入 Android 镜像。

```bash
src=userpatches/extensions/rkx-atv
sudo apt-get install socat
sudo install -m755 "$src/atv" /usr/local/bin/atv
sudo install -Dm644 "$src/adb.sh" /usr/local/lib/d3588-atv/adb.sh
sudo install -Dm644 -t /etc/systemd/system "$src/d3588-atv.service" "$src/d3588-adb.service"
sudo systemctl daemon-reload
# 如果 ATV 已在运行，立即启动转发，无需重启电视
sudo systemctl is-active --quiet d3588-atv && sudo systemctl restart d3588-adb
```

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
- 执行 `sudo atv stop`，确认恢复原终端且容器停止，再重复启动。通过 SSH 重启板子，无需本地登录，核对画面、声音和 `sudo atv status` 的 `Boot: enabled`。`sudo atv disable` 取消下次开机启动，当前会话仍需单独停止。

宿主 Mesa 和 Android vendor 的图形栈各自独立。ZIP 校验通过无法证明 Android 16 已适配该内核。此阶段保留原媒体覆盖，不改 Android Codec2、FFmpeg 或编译 Android rkmpp。Linux MPP/RGA 验收和 Android 视频硬解分开记录。参见[硬件检查](HARDWARE.md)和[故障排查](TROUBLESHOOTING.md)。

## Android TV 启动画面

Weston 就绪后，[启动动画](../userpatches/extensions/rkx-atv/splash.py)在黑色背景上居中显示白色 Android TV 字样，每 3.2 秒完成一次亮度循环。Android 请求全屏后利用原有的 2 秒启动检查窗口退出，不等待动画播完。启动失败或停止 ATV 时也会清理动画。HDMI 建立连接及 Weston 启动前仍可能短暂黑屏。动画异常时用 `sudo atv log` 查看日志。

旧板仅更新动画时，在板端仓库根目录通过 SSH 执行以下命令。重启 ATV 会中断当前播放，无需重新导入镜像。

```bash
src=userpatches/extensions/rkx-atv
sudo apt-get install --no-install-recommends python3-pygame fonts-dejavu-core
sudo install -Dm644 "$src/splash.py" /usr/local/lib/d3588-atv/splash.py
sudo install -Dm755 "$src/atv" /usr/local/bin/atv
sudo atv restart
```

## 安装 Aerial 桌面和当贝市场

新镜像从 [apks](../userpatches/extensions/rkx-atv/apks/) 打包两个 APK，首次导入自动配置，日常开机不重装。`atv apps` 供补装或重试。

| 内置应用 | 包名 | 来源 |
|---|---|---|
| Aerial TV 2.33 标准版 | `app.orchard.tv` | 本地已有的 `dist/aerial-standard.apk` |
| 当贝市场 6.0.5 | `com.dangbeimarket` | [当贝更新服务器](https://apps.dangbei.net/update/dbmarket.apk) |

更新应用时在 `apks` 目录执行 `sha256sum aerial-standard.apk dangbei.apk > SHA256SUMS`，一并提交 APK 和校验清单。构建时自动核对摘要。

旧板已初始化时无需再次导入，在板端仓库根目录通过 SSH 执行以下命令。

```bash
src=userpatches/extensions/rkx-atv
(cd "$src/apks" && sha256sum -c SHA256SUMS) || exit 1
sudo install -Dm644 "$src/apps.sh" /usr/local/lib/d3588-atv/apps.sh
sudo install -Dm644 -t /usr/local/lib/d3588-atv/apks "$src"/apks/*.apk
sudo install -Dm755 "$src/atv" /usr/local/bin/atv
sudo atv enable && sudo atv start && sudo atv apps
```

如需指定可信的外部 APK 目录，用 `sudo atv apps DIR`，文件名为 `aerial-standard.apk` 和 `dangbei.apk`。缺少文件时复用对应的已安装应用，有文件时覆盖安装并保留数据，不强制降级。仅操作 Android 用户 0。脚本设定并核对 HOME 后打开 Aerial，再禁用电视设置的添加配件界面和 Google Play 商店。原桌面和 Google Play 服务保留。Android 设置内手动添加配件也会受影响，宿主机仍可用 [BlueZ 配对遥控器](BLUETOOTH.md)。失败时已完成的步骤不会自动撤销，排除错误后可重新运行。

重启 ATV 后检查配对页是否消失、主页键是否进入 Aerial、当贝市场能否打开。当前 GAPPS 镜像可按需逐项恢复。

```bash
sudo waydroid shell -- pm enable --user 0 com.android.tv.settings/.accessories.AddAccessoryActivity
sudo waydroid shell -- pm enable --user 0 com.android.vending
sudo waydroid shell -- cmd package set-home-activity --user 0 com.google.android.tvlauncher
```
