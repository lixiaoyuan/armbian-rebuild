# D-3588 Rockchip 6.1 BSP 设备树

Server 和 ATV 直接安装 [BSP DTB](../userpatches/extensions/custom-lz-dtb/rk3588-lz-d3588-bsp61.dtb)。[板级源码](rk3588-lz-d3588-bsp61.dts) 以 [linux-rockchip 6.1.172](https://github.com/armbian/linux-rockchip/tree/ca8deded5f725d8079cbb1520d50a8765c49f7ab/arch/arm64/boot/dts/rockchip) 为编译基线，参考同目录的 `rk3588-orangepi-5-plus.dts`。镜像内核跟随 `rk-6.1-rkr7.2`，升级后需对照 `/boot/d3588-kernel-commit` 复核绑定。旧主线 DTS、基础 DTB 和 R1 仅用于历史对照。回退请恢复完整旧镜像。

## 关键差异

- Vendor U-Boot 自用 `rk3588-evb`，保留 RockUSB。Linux 禁用 FIQ 调试器，移除 BSP 固定根分区参数，由启动脚本指定根盘和 `ttyS2`，两个 USB DRD 控制器使用 host 模式。
- 引入 BSP 的 RK806 单 PMIC、电源和显示定义。GMAC1 在 MAC 节点用 `snps,reset-gpio` 指定低有效 GPIO3_B7。SDIO 限制 25 MHz，驱动相位由 DKMS 补丁设置。按原板 UART9m0 接线交换串口别名 4/9，让蓝牙服务使用 `/dev/ttyS4`。I²C6 的 HYM8563 地址为 `6-0051`。
- 直接关闭 `gpu`，启用 `gpu_panthor`，同时调整供电和温控引用。不要叠加 GPU overlay。HDMI0/1 分别使用 VP0/1 和 I2S5/6。
- 使用 BSP 的 MPP、RKVDEC、AV1、RGA 和配套 MMU。CMA 预留 128 MiB。系统 DMA heap 由内核配置提供，实际设备和访问权限按[板端步骤](../docs/HARDWARE.md)验收。

## 重新生成

在项目根目录执行。`kernel` 指向已检出上述提交的完整 Linux 源码目录，需保留头文件符号链接。当前文件使用 GCC 16.2 的预处理器与 dtc 1.8.1 生成。不同工具版本可能改变二进制布局。

```bash
set -eu
kernel=/path/to/linux-rockchip
test "$(git -C "$kernel" rev-parse HEAD)" = ca8deded5f725d8079cbb1520d50a8765c49f7ab
src=dts/rk3588-lz-d3588-bsp61.dts
dst=userpatches/extensions/custom-lz-dtb/rk3588-lz-d3588-bsp61.dtb
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
    -I "$kernel/include" -I "$kernel/arch/arm64/boot/dts/rockchip" "$src" -o "$work/tree.dts"
dtc -@ -I dts -O dtb -o "$work/tree.dtb" "$work/tree.dts"
bash tools/ci/test-bsp.sh "$work/tree.dtb"
cmp "$work/tree.dtb" "$dst" || echo "请检查 DTB 差异"
```

若有意更新，先检查预处理结果、编译警告与反编译差异。在同一 shell 中确认变更后执行以下命令。只做复现时无需覆盖文件。

```bash
install -m 0644 "$work/tree.dtb" "$dst"
sha256sum "$src" "$dst" > dts/STABLE.sha256
bash tools/ci/test.sh
```

BSP 包含地址相同的互斥 GPU 节点，因此 dtc 会报告重复单元地址。自检直接解析实际 DTB，检查两个节点的状态和供电、散热、音频、MMU 等引用。新警告仍需逐项核查。
