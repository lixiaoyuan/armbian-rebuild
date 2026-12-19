# D-3588 刷机与分项验收

[首页](../README.md) · [Android TV 16](WAYDROID.md) · [故障排查](TROUBLESHOOTING.md)

Server 和 ATV 共用 Debian 13、Rockchip 6.1 vendor 内核和 BSP 设备树。下表和命令给出预期结果，真机测试后再填写通过、失败或未验证。记录镜像 SHA-256、板号、启动介质、串口日志和每项结果。除特别说明外，命令在板端执行。脚本要求把仓库复制到板上，从仓库根目录运行。`ethtool`、`iw`、`bluez`、`alsa-utils` 等诊断包缺失时先补齐，缺少设备或工具时不要勾选通过。

## 2026-12-19 蓝牙复测

同一块 eMMC 上切换 AIC8800 U03 补丁后，保留原绑定重启即注册蓝牙 HID。CMCC 的确认键经 `c0041 → ENTER` 映射后成功从 Aerial 打开云视听小电视。详见[原始症状、固件对照、验收与回退](BLUETOOTH.md)。下表保留初检时的状态，新构建仍须验证断电冷启动。

## 2026-12-18 实机初检

通过 SSH 检查已运行 Waydroid 的 Liontron D-3588（RK3588 DXB LP4 V10）。系统为 Trixie，根分区为 eMMC `/dev/mmcblk0p1`（ext4），内核 `6.1.172-vendor-rk35xx`，板端记录的提交为 `bf021b9e67d98bf32ce6fd8f1f1e9d99d732b161`，`fdtfile=rockchip/rk3588-lz-d3588-bsp61.dtb`。镜像 SHA-256、板卡个体编号和 U-Boot 来源未核实。未做串口、重启、断电和救援测试。

| 项目 | 实测结果 | 仍需验证 |
| --- | --- | --- |
| 蓝牙 | 初检缺 `bluez`。安装后启动 `aic-bluetooth.service`，该服务与 `bluetooth.service` 均为 enabled、active。UART9 对应 `ttyS4`，`hci0` 已上电，6 秒扫描收到设备广播 | 遥控器配对、冷启动后自动连接 |
| CPU、内存、eMMC | 8 核在线，温度约 34–36°C，256 MiB 跨核校验通过。eMMC 为 HS400 ES，读取 256 MiB 完成，根分区 ext4 错误计数为 0 | 持续负载、供电、TF 和 USB 存储 |
| 网络、RTC | `end0` 协商 1 Gbps，收发错误为 0，接收丢弃累计 276。PCIe RTL8111 已枚举，第二网口未连接。`wlan0` 已启用。HYM8563 绑定到 `6-0051` | 双口独立传输、Wi-Fi 重连、RTC 断电保持 |
| 图形 | `renderD128` 为 rockchip-drm，`renderD129` 为 Panthor。Wayland EGL 显示 Mali-G610 MC4 (Panfrost)，指定 PanVK ICD 运行 `vkcube --wsi wayland --c 30`，选中 G610 且退出码为 0 | 目视确认流畅度，逐口及双屏显示 |
| 音频 | 仅 HDMI-A-1 报告 connected。PipeWire 枚举两路 HDMI 和模拟输出，默认输出为 HDMI0 | 逐口听测、录音、耳机切换 |
| Linux 视频 | eMMC 临时测试通过。MPP 输出与参考 MD5 一致，RKVDEC 两核中断各增加 12 次。RGA 缩放像素校验通过，RGA3 中断增加 1 次 | 在独立 SD 镜像上按第 5 节复测 |
| Android TV | Android 16，`sys.boot_completed=1`，六个 Binder 设备链接齐全。SurfaceFlinger 报告 `Mali-G610 MC4 (Panfrost)`。容器到宿主网桥 ping 2/2 成功 | 新镜像离线导入、启停、全屏交互、声音和重启恢复 |

**P3.3 临时测试记录。** 暂停 ATV、Waydroid 和 Weston，在 tmpfs 解包 Jellyfin FFmpeg 7.1.4-3-trixie arm64。已核对仓库签名、索引和软件包 SHA-256。以普通用户分别执行 `mpp --temporary-emmc` 和 `rga --temporary-emmc`。两个测试窗口均无新增内核故障。结束后清理临时工具，三个服务均恢复 active，Android 启动完成且 GLES 仍为 Mali-G610。

| 负载 | 输出 | 输出 SHA-256 |
| --- | --- | --- |
| `h264_rkmpp` 解码 `libx264.mp4` | I420，8,294,400 字节 | `b69ddb96467f17ddd6566b50e2336e048abc77f8e739bcb65b19c556f0e8b096` |
| `scale_rkrga` 缩放 640×360 → 320×180 | NV12，86,400 字节 | `85495fde24d96ebc0a37d3f18fcc0d9f5813bf513e0a1017ac800794c25ec604` |

**旧镜像补装蓝牙。** 确认 `ttyS4` 未被其他程序占用后执行。板级服务会解除无线设备的软阻止，初始化需要数秒。若已有控制器，跳过安装与启动，直接验证扫描。

```bash
sudo apt-get install --no-remove --no-install-recommends bluez rfkill
sudo systemctl start aic-bluetooth.service
systemctl is-active bluetooth.service aic-bluetooth.service
bluetoothctl show
bluetoothctl --timeout 6 scan on
```

**范围和日志。** SATA 和 NPU 不纳入本轮验收。初检记录的两次 SATA 链路重置仍未处理。本次启动 ID 为 `29cb27731f81470db7772cb895f16263`，可用 `journalctl -b 29cb27731f81470db7772cb895f16263 -u aic-bluetooth -u bluetooth` 查看服务日志。仓库仅保存摘要。

## 1. 写卡、串口和救援

1. 备份现有系统和数据，保留能启动的旧卡和完整旧镜像。在下载目录对照发布页，Linux 主机执行 `sha256sum -c *.img.xz.sha256` 和 `xz -t *.img.xz`。Windows 可用 `Get-FileHash -Algorithm SHA256` 对照校验文件中的值。校验失败立即停止。
2. 先用读卡器和支持 XZ 的写盘工具将所选镜像写到可恢复的独立 TF 卡。核对容量、序列号和目标盘，写入会覆盖整盘。启用写后校验，安全弹出。首轮不要覆盖 eMMC、SPI 或生产盘。
3. 断电接板上调试串口，按板卡资料确认电平和针序，交叉 TX/RX、共地、不接电源脚。主机设 **1500000、8N1、无流控**，插卡上电。记录实际 U-Boot 版本、启动介质、DTB、内核和登录提示。检查 USB 键盘能输入，首次登录完成用户创建。
4. 单独做救援演练。按板卡说明连接 USB0 OTG 数据线并按住 Recovery 上电，从串口确认进入厂商 U-Boot 的 RockUSB 下载模式。Linux 主机执行 `lsusb -d 2207:350a` 和 `rkdeveloptool ld`，应看到 **Loader**。仅有 Maskrom 或只有 VID/PID 不能算通过。不要擦除或写入，断电松键，恢复正常冷启动。Linux 启动后 USB0 应回到主机模式。

若启动失败，保存串口最后输出，断电换回旧卡或恢复完整匹配镜像。不要将旧主线基础 DTB、R1 或 GPU overlay 混入 BSP。即便根分区在卡上，U-Boot 也可能来自 eMMC 或 SPI。

## 2. 基础系统、供电和存储

先保持 ATV、Waydroid 停止。没有仓库也可运行前六行。最后一行只读设备和驱动状态，不执行解码、不改权限。

```bash
cat /proc/device-tree/model; echo; uname -r; cat /etc/os-release
cat /boot/d3588-kernel-commit
grep -E '^(fdtfile|overlays|user_overlays)=' /boot/armbianEnv.txt
findmnt -no SOURCE,FSTYPE /; lsblk -o NAME,SIZE,MODEL,TYPE,MOUNTPOINTS
systemctl --failed --no-pager
sudo journalctl -b -k -p warning --no-pager
bash tools/linux/check-hardware.sh
```

| 项目 | 操作和通过条件 |
|---|---|
| 引导 | Liontron D-3588、Trixie、`6.1.x-vendor-rk35xx`，`fdtfile=rockchip/rk3588-lz-d3588-bsp61.dtb`，无 GPU overlay。记录 40 位内核提交，与构建日志核对。DTB 编译基线不一定等于镜像内核提交。确认串口与实际根盘一致，无异常失败服务。 |
| 电源、CPU | `lscpu` 显示 8 核在线。查看 `/sys/class/thermal/thermal_zone*/temp`，负载变化时温度合理。若已开放 debugfs，读 `sudo cat /sys/kernel/debug/regulator/regulator_summary` 核对 RK806、大核和 GPU 供电。冷启动、重启、正常关机检查电源保持、按键和 LED。检查 `ls /sys/class/{watchdog,iio}/` 和 ADC 键事件，不触发看门狗复位。 |
| TF、eMMC、SDIO | `sudo journalctl -b -k | grep -Ei 'mmc|sdio'`，核对设备类型、TF 检测、SDR104、eMMC HS400 ES 和 SDIO。高速模式要用支持的介质，必要时读 `sudo cat /sys/kernel/debug/mmc*/ios`。禁止拔出运行中的根盘。 |
| USB | 分别接已知正常的 USB2 和 USB3 存储，`lsusb -t` 核对主机和速度，`lsblk -f` 查文件系统。在各测试盘已有挂载点用 `findmnt -T` 确认来源，再复制测试文件、`sync`、重读并用 `sha256sum` 对照原件。检查无 I/O 错误或掉盘。 |
| PCIe、工控 | `lspci -nnk` 查 RTL8111。装有 Mini PCIe 4G 模块时检查供电、复位后 USB/PCIe 枚举和拨号。`i2cdetect -l` 查 I²C1/5/6/7，不盲扫总线。按电平接回环测试 UART0/3/7/8，保留 UART2 控制台和 UART9 蓝牙。`sudo evtest` 选择红外和按键逐个核对输入。CAN1 默认关闭。 |

## 3. 网络、蓝牙和 RTC

- **两个网口分开测。** `ip -br link` 查实际接口，`ethtool -i 接口名` 区分 GMAC1 和 PCIe RTL8111。逐口接千兆交换机，检查 `ethtool 接口名` 的速度和双工，取得地址后执行 `ping -I 接口名 -c 10 网关地址`。拔插后应重新协商，有条件用同网段 `iperf3` 双向传输，检查 `ip -s link` 无持续丢包。
- **AIC8800 Wi-Fi。** `dkms status` 核对运行内核，`lsmod | grep -i aic`、`iw dev`、`nmcli device wifi list` 查 SDIO 驱动、固件和扫描。确认构建使用 25 MHz、phase 0，连接测试热点后用无线接口单独 ping，重启验证重连。检查日志无 SDIO 超时。
- **蓝牙。** `readlink -f /sys/class/tty/ttyS4/device/of_node` 应指向 UART9 的 `serial@febc0000`。运行 `rfkill list`、`bluetoothctl show` 和 `bluetoothctl --timeout 15 scan on`，与已知遥控器配对，实际测试方向键和重连。只出现串口无法证明 RTS/CTS 和 HCI 通信正常。
- **RTC。** `readlink -f /sys/class/rtc/rtc0/device` 应落在 `6-0051`，`cat /sys/class/rtc/rtc0/name` 对应 HYM8563，`sudo hwclock -r -f /dev/rtc0` 可读。查看 `journalctl -b -u rtc-hym8563-rebind`，直接绑定时允许跳过服务。装好电池后断网断电几分钟，冷启动后在联网对时前核对 RTC 时间增量。检查唤醒配置，具备本地恢复条件时再单测休眠唤醒。

## 4. 双 HDMI、模拟音频和图形

逐次只接一个 HDMI 输出，再双接。执行 `grep . /sys/class/drm/*HDMI*/status`、`aplay -l` 和 `cat /proc/asound/cards`。单接应对应正确的 connected 端口，双接时 kiosk 优先 HDMI-A-1。分别以低音量执行 `speaker-test -D plughw:CARD=实际卡名,DEV=实际设备号 -c 2 -t wav -l 1`，核对两路 HDMI 的左右声道。另测 I²C7 `7-0011` 的 ES8388、扬声器、耳机插拔切换和录放音，记录串音或爆音。

普通用户从活动 TTY 启动，先查后台渲染，再查 Weston 日志。`id` 应有 `video`、`render` 权限。

```bash
bash tools/linux/check-gpu.sh gbm
d3588-weston
```

保持 Weston 运行，用相同用户从 SSH 执行以下命令。全屏动画用 Ctrl+C 结束后再测 Vulkan，完成后回本地退出 Weston，换 HDMI 口复测。

```bash
export XDG_RUNTIME_DIR=/run/user/$(id -u) WAYLAND_DISPLAY=wayland-0
bash tools/linux/check-gpu.sh wayland
weston-simple-egl -f
icd=$(find /usr/share/vulkan/icd.d -name 'panfrost_icd*.json' -print -quit)
test -n "$icd" && VK_DRIVER_FILES="$icd" vkcube-wayland
```

检查 `journalctl -b -k | grep -Ei 'panthor|csf|firmware|gpu fault'`，应由 Panthor 绑定，CSF 固件加载无错误，无 kbase、`/dev/mali*` 或 libmali。Weston 的 `GL renderer` 和 EGL ES 都要显示 Mali-G610 / Panfrost，Vulkan 同一 GPU 要配对 `panvk`。确认目标屏出图且动画持续流畅。仅列出另一个软件 ICD 可以接受，实际选择 llvmpipe、softpipe、Pixman 或 SwiftShader 均不通过。若仅有 `vkcube`，按 `vkcube --help` 指定 Wayland 后端；没有可用客户端则记录 Vulkan 枚举通过、实际绘制未验证。

## 5. Linux MPP 和 RGA 实测

**正式验收使用独立、可恢复的 SD 根盘。** 在 eMMC 上做临时诊断时，须明确接受驱动挂死风险，确认 `/tmp` 为 tmpfs，先保存应用状态并停止 ATV。将下方两条负载命令的 `--isolated-lab` 改为 `--temporary-emmc`。逐项核对输出、中断与内核日志，遇到异常立即停止，结束后恢复原会话。临时结果单独记录，不计入 SD 镜像验收。

退出 Weston，停止 ATV、Waydroid 及其他视频负载，保留串口日志。`bash tools/linux/preflight.sh` 可直接检查驱动、MMU、`/dev/mpp_service`、`/dev/rga` 和 DMA heaps。预检通过只代表已枚举绑定。

实际任务需要 Python 3 和含 Rockchip 支持的 Linux FFmpeg。可按 [Jellyfin Debian 官方安装说明](https://jellyfin.org/docs/general/installation/linux/) 只配置签名 APT 仓库，确认发行版为 trixie、架构 arm64，再执行下面命令。无需安装媒体服务器。先检查模拟安装结果，若要求引入 libmali、替换 Mesa 或内核则停止。也可使用已有的 [ffmpeg-rockchip](https://github.com/nyanmisaka/ffmpeg-rockchip)，把 `FFMPEG` 改成相应可执行文件的绝对路径。

```bash
apt-cache policy jellyfin-ffmpeg7
apt-get -s install --no-install-recommends python3 jellyfin-ffmpeg7
sudo apt-get install --no-install-recommends python3 jellyfin-ffmpeg7
export FFMPEG=/usr/lib/jellyfin-ffmpeg/ffmpeg
"$FFMPEG" -hide_banner -decoders | grep h264_rkmpp
"$FFMPEG" -hide_banner -filters | grep scale_rkrga
ls -l /dev/{mpp_service,rga,dma_heap/system,dma_heap/system-uncached}
bash tools/linux/check-video.sh mpp --isolated-lab
bash tools/linux/check-video.sh rga --isolated-lab
sudo journalctl -b -k | grep -Ei 'rkvdec|mpp|rga|iommu|timeout|fault'
```

普通用户需要相应设备的读写权限，不要用 root 跑任务或全局放宽权限。缺少工具、权限、匹配 IRQ 时记未验证。脚本核对样片 SHA-256，单次 FFmpeg 限时 25 秒。不自动回退软件解码或缩放。

- **MPP** 指定 `h264_rkmpp` 解码仓库 H.264 样片，核对 I420 输出 8,294,400 字节和参考 MD5，要求 RKVDEC 中断增长。该样片不能证明 HEVC、VP9、AV1 或双核并行性能。
- **RGA** 用 `scale_rkrga` 将 640×360 NV12 灰条缩至 320×180，回读 86,400 字节，核对明暗分布和色度，仅容许交界处插值，要求 RGA 中断增长。
- 两项都要确认没有新增 IOMMU fault、超时、复位或挂死。保留日志，异常时停止后续负载。旧 R1/R2/A1 主线实验不适用于此镜像。

## 6. ATV 离线导入、启停和重启

Server 跳过此项。ATV 先确认 UID 1000、音频和图形组权限、可用空间和 HDMI。按[导入指南](WAYDROID.md)把 Android 16 system 和 vendor 两个原名 ZIP 放在板上 `~/atv`。仅首次初始化执行导入。

```bash
sudo atv import --verify "$HOME/atv"
sudo atv import "$HOME/atv"
sudo atv start
sudo atv status
sudo atv log
findmnt -t binder,cgroup2
ip -br link
sudo atv stop
sudo atv status
```

核对两包校验、容器 `RUNNING`、Binder 设备、网桥和网络、Android 版本、SurfaceFlinger GLES、全屏操作及实际 HDMI 声音。停止后容器应退出、恢复原终端及设备权限。再启动确认应用数据保留。默认重启后应能手动启动且无需再次导入。要测自启，在可中断时 `sudo atv enable` 后重启，检查 `sudo atv status`、画面、声音和网络，再用 `sudo atv disable`、`sudo atv stop` 恢复默认行为。Linux 验收不能证明 Android 硬解，本阶段不验收 Android Codec2 或 rkmpp。
