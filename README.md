# Liontron D-3588 · Armbian 重构

面向 RK3588 DXB LP4 V10，采用 `orangepi5-plus` 构建基板、Debian 13 Trixie ARM64 和厂商 U-Boot。构建目标为 Linux 6.18.67，无 GNOME、无图形登录管理器。这里的“稳定”指选用已知板级 DTB，不表示新生成的镜像已经完成整机测试。

## 选哪个版本

| Actions 输入 | 构建内容 | 使用边界 |
|---|---|---|
| `server`（默认） | CLI + Mesa、Weston、GPU 工具 | 原始 DTB，不安装 ATV 扩展 |
| `atv` | Server + 音频、LXC、Waydroid、ATV 管理器 | 原始 DTB，先自行导入 Android，默认手动启动 |
| `both` | 分别生成 Server 和 ATV 两个镜像 | 不含实验版 |
| `experimental-R1` | Server + RKVDEC 双节点及 IOMMU，使用 RAM | 仅独立可恢复测试介质 |
| `experimental-R2` | R1 再加两块 SRAM 池 | R1 稳定后单独测 |
| `experimental-A1` | Server 原树单独补 AV1 IOMMU | 不含 R1/R2；AV1 超时根因尚未确认 |

在 GitHub → Actions → **D3588 Armbian** → Run workflow 选择版本。实验版是独立的预发布，**不可刷入唯一 eMMC，也不要运行时热插拔解码器 Overlay**。此前在 IOMMU 热卸载时出现过内核 Oops，AV1 测试后也出现过超时与失联。日志采集项目 D3588-P0 不在本仓库的构建、发布和安装流程中。

## 如何使用

[构建与产物](docs/BUILD.md) 说明命名、校验及扩展选择。[Android TV 安装](docs/WAYDROID.md) 说明如何离线导入 System 和 Vendor。[硬件验收](docs/HARDWARE.md) 与 [故障处理](docs/TROUBLESHOOTING.md) 记录已知限制及验收步骤。[改动记录](CHANGELOG.md) 区分已集成的配置和未确认的功能。

板级参数由 [opi5plus 配置](userpatches/config-opi5plus.conf) 和 [custom-lz-dtb](userpatches/extensions/custom-lz-dtb/custom-lz-dtb.sh) 提供。构建使用预编译 DTB；[板级 DTS](dts/rk3588-lz-d3588.dts) 是源码参考，修改它不会自动替换稳定二进制。实验源码、原树保护、离线复现与故障记录见 [P2.1 实验说明](dts/D3588-P21-offline/README.md)。
