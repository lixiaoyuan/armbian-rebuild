# D-3588 · RKVDEC / AV1 独立冷启动候选

**仅离线实验，未刷入，三份完整 DTB 都未冷启动验证。不要写入唯一的 eMMC，不要在 ConfigFS 热加载或热卸载。** 这版内核热卸载曾在 `rk_iommu_release_device → __device_link_del` 发生 Oops。Netconsole 能记录部分现场，不能提供启动回退。

## 本次选择

| 文件（在 candidates 下） | 对照与改动 | 要回答的问题 |
|---|---|---|
| rk3588-lz-d3588-R1.dtb | 原树 + 两个 RKVDEC 及各自 IOMMU，RCB 存 RAM。与 P21 旧离线候选相同 | 先验证完整树冷启动是否复现此前运行时 H.264/HEVC/VP9 硬解。只预期一个实例实际工作。 |
| rk3588-lz-d3588-R2.dtb | R1 + 两个 SRAM 子池及绑定，分别占用偏移 0 至 0x77fff、0x78000 至 0xeefff | 仅当 R1 稳定后评估是否可使用 SRAM。共占满该段，不能假定性能改善或没有其他固件使用。 |
| rk3588-lz-d3588-A1.dtb | 单独从原树增加 fdca0000 AV1 IOMMU，并把 fdc70000 关联到它；没有 RKVDEC 改动 | 核实 VSI IOMMU 能否正确绑定，以及超时是否消失。不是已证实的修复。 |

R1、R2 不修改 AV1；测试它们时跳过 AV1。A1 与原树比较，不与 R1 或 R2 叠用。同版参考来自板上 `/boot/dtb/rockchip/rk3588-orangepi-5-plus.dtb`，只取同 SoC 资源作对照，不用其他板的整树启动。运行内核启用了 `CONFIG_ROCKCHIP_IOMMU=y` 和 `CONFIG_VSI_IOMMU=y`。旧 AV1 在同一原树下既有成功也有超时，不能由一次成功判断稳定。

## 从仓库复现

项目的 `dts/rk3588-lz-d3588.dts` 引用外部 `rk3588.dtsi`，而 `custom-lz-dtb.sh` 直接复制现有二进制。本包针对这份二进制；没有把节点再写入板级 DTS，以免在已经定义它们的内核源码树上重复。`src` 中是离线合并片段，不是在线操作入口。使用 Linux、Python 3 和 device-tree-compiler。在项目根目录执行以下命令。第二个 DTB 参数是从上述内核包取出的只读参考文件路径；最后的目录必须尚不存在。

```sh
python3 -I dts/D3588-P21-offline/build.py \
  userpatches/extensions/custom-lz-dtb/rk3588-lz-d3588.dtb \
  /path/to/rk3588-orangepi-5-plus.dtb ./p21-rebuild
```

`validation.txt` 记录两个输入哈希和复测结果。脚本核对原属性、保留内存、符号链接、时钟、复位、中断、电源域、IOMMU 和 SRAM。比较的是 phandle 解析后的节点路径而不是引用数字。只对固定输入生效，不对其他主板或内核版本作兼容承诺。`sha256sum -c SHA256SUMS` 在本目录复核交付文件。此处没有进行完整内核 dt-schema 检查。

## 现场边界与下一步

本次仅执行了 `bash preflight.sh base`。它读取当前内核树和绑定状态，不开视频设备，不加载驱动，不停服务。P0 Windows 接收日志已出现 seq=300；网络日志可能丢包，每次重启须重连确认。生产机维持原树，不要用之前的 AV1 样片探测稳定性。

等有能独立启动且能拔卡回退的测试介质、串口和备份后，先验证它不依赖原 eMMC，再分轮冷启动。每轮只使用一个候选，先保持 Android TV 停止，在板上运行 `bash preflight.sh R1`、`R2` 或 `A1` 对应命令。检查实际根分区、启动日志及设备绑定。脚本不是启动来源证明，也不是解码测试。先保存不播放时的基线，再从最短片开始，检查对应 IRQ、输出帧数及参考校验值。遇到 watchdog、IOMMU fault、无中断或 SSH 异常立即结束该轮，不做第二次重试。当前样片和独立 SD 版测试脚本见 [tools/linux](../../tools/linux/)，不需要旧 ZIP。不要用设备号代替按驱动和 media 拓扑发现设备。

Android 仍为原 Codec2 路径。设备树不负责接入 Android Stateless Request 后端；本轮未修改容器、访问权限或 Android 镜像。此前容器 UID 可分配 Request，实际解码没有对应中断。应先通过 Linux 冷启动验证，再对 Android 后端做对照。
