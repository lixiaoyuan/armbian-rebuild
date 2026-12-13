# Liontron D-3588｜Armbian 与 Android TV

**从这里开始，不必按目录顺序读。** 如果这块板子已经能进入 Armbian，而且装过 Android TV，就从 [日常使用](docs/WAYDROID.md) 开始。先用 `sudo atv status` 看状态，不用重新编译、刷机或导入 Android。

如果板子刚从卡死中恢复，先看 [失联后的检查](docs/TROUBLESHOOTING.md)，暂时不要启动 Android TV 或测试视频解码。

## 今天要做什么？

| 你的目标 | 先看这里 | 看完能做什么 |
|---|---|---|
| 已装好，想开关 Android TV | [日常使用与首次导入](docs/WAYDROID.md) | 查状态、启停、看日志 |
| 想重新编译或下载 Armbian | [选版本、构建和校验](docs/BUILD.md) | 找到正确的 `.img.xz`，核对校验值 |
| 刚装好 Armbian，想确认硬件正常 | [硬件与 GPU 检查](docs/HARDWARE.md) | 检查网卡、存储、显示和 GPU，不触发视频硬解 |
| 黑屏、没声音、卡顿或 SSH 失联 | [按症状排查](docs/TROUBLESHOOTING.md) | 先查哪条日志、何时停止测试 |

**从零装电视版的顺序：** [构建时选 `atv`](docs/BUILD.md) → 用适合这块板子的方式写入并启动 Armbian → [检查基础硬件](docs/HARDWARE.md) → [首次导入两个 Android ZIP](docs/WAYDROID.md)。已经有可用系统就跳过这一整条流程。

## 哪些文件要留？

| 文件 | 用途 |
|---|---|
| `D3588-Trixie-…img.xz` 和 `.sha256` | GitHub 构建的 Armbian 系统镜像与校验文件。 |
| `lineage-…-system.zip`、`lineage-…-vendor.zip` | **请保留原文件名，不解压。** 新装 ATV 时需要这两个包，Git 不带它们。 |
| `archive/local/D3588-*.zip` | 仅本机的三个旧备份，不参与构建和导入。旧版实验记录只在部分备份里有。 |
| `D3588-P0/` | 本机的独立日志工具，使用时看该目录的 `README.md`。不打进镜像。 |

## 仅在维护项目时阅读

本项目针对 RK3588 DXB LP4 V10，使用 `orangepi5-plus` 构建基板、厂商 U-Boot 和 Debian 13 Trixie ARM64，内核目标 6.18.67。Server 与 ATV 使用同一份原始 DTB，不带 GNOME。想了解项目变化看 [更新记录](CHANGELOG.md)，排查显示看 [Weston 说明](userpatches/extensions/d3588-graphics/README.md)。

修改设备树前先读 [板级源码说明](dts/README.md) 和 [RKVDEC / AV1 实验记录](dts/D3588-P21-offline/README.md)。**仅有一块 eMMC 时不要刷实验版，也不要热插拔解码器 Overlay。** Android 图形加速不代表视频硬解已经完成。
