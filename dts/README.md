# Liontron D-3588 — Linux 6.18.67 (LTS) 设备树与 `make` 编译指南

`rk3588-lz-d3588.dts` 是 **Linux 6.18.67 LTS** 的板级源码，已合入 R1 的双 RKVDEC 和两个 IOMMU 节点。两个 IOMMU 共用中断 96，RCB 使用系统内存。

镜像默认安装并启用实测的 `rk3588-lz-d3588-R1.dtb`，同时保留 `rk3588-lz-d3588.dtb` 供回退。两份二进制和板级源码的校验值见 `dts/STABLE.sha256`。下文编译出的同名 `rk3588-lz-d3588.dtb` 已包含 R1，请勿覆盖回退文件。

`bash tools/ci/test.sh` 使用 `device-tree-compiler` 中的 `dtc` 和 `fdtoverlay`，将源码中的 `&{/}` 块应用到回退 DTB，再与实测 R1 比较排序后的设备树。该离线检查只覆盖 R1 增量，完整编译需要以下内核源码。

## 相对 7.3.6 版本的 6.18.67 适配要点

1. **独立定义 `wifi_32k` 固定时钟（32.768 kHz）**：在板级节点中自带 `wifi_32k: clock-32k`，供 `sdio_pwrseq` 与 `uart9/bluetooth`（AP6212）使用，避免不同 6.18 源码树中 `rk3588-base.dtsi` 缺少 `xin32k` 标签导致编译报错。
2. **完整主线 6.18 绑定**：
   - 双 HDMI 显示与音频：`&vop`、`&vp0`/`&vp1`、`&hdptxphy0`/`&hdptxphy1`、`&hdmi0`/`&hdmi1`、`&hdmi0_sound`/`&hdmi1_sound`、`&i2s5_8ch`/`&i2s6_8ch`，以及 `vcc5v0_hdmi0`（`GPIO4_A1`）供电。
   - GPU：`&gpu`（Panthor Mali-G610）。
   - 存储与总线：eMMC HS400、TF 卡 SDR104、SATA 3.0（`combphy0_ps`）、USB 3.0/2.0 全主机模式。
   - 网络与无线：GMAC1 RGMII + PCIe 2.0 x1 RTL8111 + AP6212 Wi-Fi/BT + Mini-PCIe 4G 供电与复位释放。
   - 音频与工控：ES8388（`simple-audio-card`）、单颗 RK806 PMIC、PCF8563 RTC、UART0/2/3/7/8/9、I2C5、GPIO-IR、Power-Hold（`GPIO0_C6`）。
   - `&can1` 默认注释：如所用 6.18.67 源码中的 `rk3588-base.dtsi` 包含 `can1` 节点，可取消注释启用。

---

## 一、下载 Linux 6.18.67 源码

在 Linux 主机或 Windows WSL2（Ubuntu/Debian）中执行：

### 方式 1：下载官方源码压缩包（推荐，最快）

```bash
# 官方 kernel.org 源
wget https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.18.67.tar.xz

# 国内推荐清华镜像（速度更快，二选一即可）
# wget https://mirrors.tuna.tsinghua.edu.cn/kernel/v6.x/linux-6.18.67.tar.xz

tar -xf linux-6.18.67.tar.xz
cd linux-6.18.67
```

### 方式 2：通过 Git 浅克隆指定标签

```bash
git clone --depth 1 --branch v6.18.67 \
    https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git \
    linux-6.18.67
cd linux-6.18.67
```

---

## 二、安装编译依赖

```bash
sudo apt update
sudo apt install -y build-essential bc bison flex libssl-dev \
    device-tree-compiler gcc-aarch64-linux-gnu wget xz-utils
```

> 如果直接在 ARM64 开发板上本地编译，可省略 `gcc-aarch64-linux-gnu`。

---

## 三、通过 `make` 命令编译 `rk3588-lz-d3588.dtb`

### 1. 复制 `.dts` 并加入 Rockchip `Makefile`

```bash
# 假设当前已在 linux-6.18.67 源码根目录
# 若在 WSL2 中，Windows 路径 D:\D3588分享\dts\linux-6.18.67 对应 /mnt/d/D3588分享/dts/linux-6.18.67
cp /mnt/d/D3588分享/dts/linux-6.18.67/rk3588-lz-d3588.dts arch/arm64/boot/dts/rockchip/

# 将目标 dtb 注册到 Makefile（只执行一次，避免重复追加）
grep -q 'rk3588-lz-d3588.dtb' arch/arm64/boot/dts/rockchip/Makefile || \
    echo 'dtb-$(CONFIG_ARCH_ROCKCHIP) += rk3588-lz-d3588.dtb' >> arch/arm64/boot/dts/rockchip/Makefile
```

### 2. 生成默认配置并单独编译该 `.dtb`

**在 x86_64 电脑 / WSL2 上交叉编译：**

```bash
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- defconfig
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- DTC_FLAGS="-@" rockchip/rk3588-lz-d3588.dtb
```

**在 ARM64 开发板本机编译：**

```bash
make defconfig
make DTC_FLAGS="-@" rockchip/rk3588-lz-d3588.dtb
```

> 说明：`DTC_FLAGS="-@"` 会在 `.dtb` 中保留符号表（`__symbols__`），方便 Armbian 等系统加载 `.dtbo` 设备树覆盖层；若不需要 overlay，可去掉该参数。

### 3. 获取编译产物

编译成功后，生成的 `.dtb` 位于：

```text
arch/arm64/boot/dts/rockchip/rk3588-lz-d3588.dtb
```

---

## 四、常见编译排错提示

- **`Reference to non-existent node or label "hdmi0_sound"` / `"hdmi1_sound"`**：说明当前源码的 `rk3588-base.dtsi` / `rk3588-extra.dtsi` 未预定义对应音频节点，直接注释掉 `&hdmi0_sound` / `&hdmi1_sound` 即可通过编译（不影响 HDMI 显示输出）。
- **`Reference to non-existent node or label "hdptxphy0"`**：说明源码使用旧标签名，将 `&hdptxphy0`/`&hdptxphy1` 改为 `&hdptxphy_hdmi0`/`&hdptxphy_hdmi1`（Linux 6.18 主线默认已为 `hdptxphy0`/`hdptxphy1`）。
