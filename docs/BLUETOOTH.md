# D-3588 蓝牙遥控器故障记录与验收

[首页](../README.md) · [硬件验收](HARDWARE.md) · [构建扩展](../userpatches/extensions/custom-lz-dtb/custom-lz-dtb.sh) · [补丁和按键规则](../userpatches/extensions/custom-lz-dtb/bluetooth/)

## 2026-12-19 实机结论

Liontron D-3588，RK3588，eMMC，Debian 13，`6.1.172-vendor-rk35xx`，BlueZ 5.82，AIC8800 SDIO U03，UART9 对应 `/dev/ttyS4`，1500000、硬件流控。遥控器为 `CMCC_Voice_Remote`，BLE HID，`0005:0416:0300`，版本 `0110`。未在别的芯片或遥控器上推断适用性。

| 现象 | 判据与处理 |
| --- | --- |
| 扫描报 `InProgress`，但 `Discovering: no` | 当时 HCI 设置随机地址和扩展扫描参数返回 `Command Disallowed (0x0c)`，管理层报 Busy。确认没有其他蓝牙设备在用后，`bluetoothctl power off` 再 `bluetoothctl power on` 恢复扫描。若确实在扫描，复用当前扫描会话。 |
| 配对报 `AuthenticationCanceled` | 一次连接约 152 ms 就以 `Remote User Terminated Connection (0x13)` 结束，尚未进入 SMP/ATT。重复触发配对可能中断连接，未证实。先开启扫描，再按一次配对组合键。 |
| 已绑定、信任、连接，但 `evtest` 无遥控器 | 发现 `1812` HID 服务，读取 `2a4b` Report Map 时断链。换用下述 U03 补丁对后重启，沿用原绑定自动回连并出现 `CMCC_Voice_Remote Keyboard`。 |
| 方向、菜单、音量可用，确认无响应 | Linux 收到 `MSC_SCAN c0041`、`KEY_SELECT 353`。Waydroid 的 `wayland_keyboard` 加载 `/product/usr/keylayout/Generic.kl`，其中已有 `353 DPAD_CENTER`。未定位到具体丢键层。仅对此型号和版本将该扫描码映射到 `KEY_ENTER 28`，实测按下、松开，Aerial 随即打开云视听小电视，用户确认有效。 |
| 电视黑屏且遥控器看似无效 | 单独检查 HDMI、Weston、SurfaceFlinger。曾出现应用处于前台但合成器超时、截屏为零字节，`sudo atv restart` 后恢复。不能据此归因蓝牙。 |

### 为什么只换蓝牙补丁对

旧环境的源码目录为 `linux-5.10.198`，发布目录有 `config-5.10.209`，实际运行的小版本未知。旧 Debian 11 根镜像含 BlueZ 5.55。旧包来自虚拟机 `Liontron-D3588/dwork/resource/firmware.tar.gz` 中的 `firmware/aic8800/`，与 `linaro-11-rootfs.img` 内 `/lib/firmware/aic8800/` 的三份 U03 文件逐一匹配。固件为厂商二进制，归原权利人所有，公开分发前应核实授权。

| 文件 | 2025-07-23 `83c2573` | 2023-12-11 `8eba65e` |
| --- | ---: | ---: |
| `fw_patch_u03.bin` | 65136 B | 65212 B |
| `fw_patch_table_u03.bin` | 1392 B | 1368 B |
| `fw_adid_u03.bin` | 1208 B | 相同，不替换 |

新补丁下，抓包显示客户端 MTU 517、服务端 28，短读取成功。单独读取本机发现的句柄 `0x002a`，约 151 ms 后控制器报告 `Connection Terminated due to MIC Failure (0x3d)`，期间没有收到相应的 ATT Error Response。BlueZ 随后报 `0x0e`，不能把回调错误当成遥控器发回的拒绝。句柄可能随固件变化。仅替换补丁和配套表，保留内核、BlueZ、Wi-Fi `fmacfw.bin`、ADID 和绑定，重启后 HID 注册成功。证据支持这套硬件的固件兼容性问题，未定位到固件内部代码。

不强制 `ExchangeMTU=23`，实测引发 `L2CAP_OPTIONS` 参数错误且适配器无法注册。清理 GATT 缓存、强制 `UserspaceHID=true` 和 `JustWorksRepairing=always` 都没有解决描述符读取问题。后者放宽重新配对策略，已撤销。镜像不包含绑定数据库、密钥、个人 MAC 或原始抓包。

## 配对与分层验收

在板端执行。若已有绑定，先短按方向键唤醒并检查 `info`，必要时只执行 `connect`。不要重复 `pair` 或删除可用绑定。新设备用同一交互会话，先等 `Discovery started`，再让遥控器进入约 10 秒的配对窗口，快闪即松手。发现设备后立即配对。下列 `MAC` 替换为实际地址。

```console
$ bluetoothctl --agent NoInputNoOutput
[bluetooth]# scan le
[bluetooth]# pair MAC
[bluetooth]# trust MAC
[bluetooth]# scan off
[bluetooth]# connect MAC
[bluetooth]# info MAC
```

```bash
systemctl is-active bluetooth aic-bluetooth
bluetoothctl show
sudo journalctl -k -b | grep -Ei 'bt patch version|CMCC|0416:0300'
sudo journalctl -b -u bluetooth | grep -iE 'hog-lib|report map|error'
grep -A 7 'Bus=0005 Vendor=0416 Product=0300' /proc/bus/input/devices
```

核对日志含 `8eba65e`，`Paired/Bonded/Trusted/Connected` 均为 yes，且存在 HID 输入节点。按上面 `Handlers` 的现值替换 `eventX`，设备编号会变。必要时安装 `evtest`。只监听遥控器，勿对外分享含密钥的原始 `btmon` 记录。

```bash
e=eventX
udevadm info -q property -n /dev/input/$e | grep KEYBOARD_KEY_c0041
sudo evtest /dev/input/$e
```

期望 `KEYBOARD_KEY_c0041=enter`，确认键产生 `KEY_ENTER` 值 1 和 0。方向键能移动焦点，确认能打开应用。最后分别验证重新连接、系统重启和断电冷启动。现有 eMMC 已验证补丁切换后的系统重启，独立 SD 新镜像、断电冷启动、长时间稳定性和语音未验收。

## 重启 BlueZ 后遥控器失联

恢复 BlueZ 默认配置并热重启 `bluetooth.service` 后，绑定和信任仍在，但 `Connected: no`，主动连接报 `le-connection-abort-by-local`，扫描 150 秒未发现遥控器。内核反复报告 `ACL packet for unknown connection handle 6`。这提示内核无法识别收到的数据包所属连接，单凭句柄无法确认设备或根因。此前切换固件后的整机重启能自动回连，两次操作应分开看待。

先用 `bluetoothctl devices Connected` 确认没有其他正在使用的蓝牙设备。关开控制器会中断所有蓝牙连接。在同一个 `bluetoothctl` 会话中执行 `power off`、`power on`、`scan le`，等 `Discovery started` 后短按普通方向键。看到目标广播后，若尚未连接，执行 `connect MAC`（替换为遥控器地址），再执行 `scan off` 和 `info MAC`。无需删除绑定或重新配对。

本次按此流程恢复，`Connected` 和 `ServicesResolved` 均为 yes。重新注册的输入设备上，udev 属性为 `KEYBOARD_KEY_c0041=enter`，通过 `EVIOCGKEYCODE` 读取扫描码 `0xc0041` 得到 28，证明规则在重连后自动生效。用户确认遥控器恢复可用。此次为主动连接，未验证热重启后无人干预自动恢复。

## 构建、更新与回滚

Server、ATV 共用 `custom-lz-dtb`。在安装 AIC8800 模块后校验[补丁摘要](../userpatches/extensions/custom-lz-dtb/bluetooth/SHA256SUMS)，覆盖 SDIO `aic8800` 目录的两份 U03 补丁，安装[按键规则](../userpatches/extensions/custom-lz-dtb/bluetooth/90-d3588-cmcc.hwdb)并更新目标 hwdb。规则匹配所有同型号同版本设备。未改 DC、D80、USB 或 Wi-Fi 固件。运行 `bash tools/ci/test-bluetooth.sh` 验证安装和损坏拒绝，`bash tools/ci/test.sh` 执行离线套件。

已有系统可在仓库根目录执行下列步骤。先确认芯片、目录及原文件与本记录相符。若系统将补丁打入 initramfs，需按该系统的引导流程同步更新。实测板未内置。驱动包升级可能覆盖补丁，升级后复核摘要和启动日志。

```bash
set -e
src=$PWD/userpatches/extensions/custom-lz-dtb/bluetooth
fw=/usr/lib/firmware/aic8800_fw/SDIO/aic8800
rule=/etc/udev/hwdb.d/90-d3588-cmcc.hwdb
(cd "$src" && sha256sum -c SHA256SUMS)
backup=$(sudo mktemp -d /var/backups/d3588-bt.XXXXXXXX)
echo "$backup"
sudo cp -a "$fw/fw_patch_u03.bin" "$fw/fw_patch_table_u03.bin" "$backup/"
if sudo test -f "$rule"; then sudo cp -a "$rule" "$backup/"; fi
sudo install -m644 "$src/fw_patch_u03.bin" "$src/fw_patch_table_u03.bin" "$fw/"
(cd "$fw" && sha256sum -c "$src/SHA256SUMS")
sudo install -Dm644 "$src/90-d3588-cmcc.hwdb" "$rule"
sudo systemd-hwdb update
```

保存备份目录名，安排重启加载新补丁。仅更新键位时，执行 `sudo udevadm control --reload` 后重新连接遥控器。回退时在同一环境中将 `backup` 设为实际备份目录，核实备份再执行下列命令。移除映射要让 HID 设备重新注册，单纯删除规则不会重置现有键码。

```bash
sudo cp -a "${backup:?}/fw_patch_u03.bin" "$backup/fw_patch_table_u03.bin" "${fw:?}/"
if sudo test -f "$backup/90-d3588-cmcc.hwdb"; then
  sudo cp -a "$backup/90-d3588-cmcc.hwdb" "${rule:?}"
else
  sudo rm -f -- "${rule:?}"
fi
sudo systemd-hwdb update
sudo reboot
```
