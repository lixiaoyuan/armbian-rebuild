#!/usr/bin/env bash
# ==============================================================================
# D-3588 CI 构建准备脚本
#
# 用途：
#   1. 校验构建目录及稳定版设备树（DTB）的 SHA256
#   2. 根据镜像变体（variant）决定启用的 Armbian 扩展和目标 DTB
#   3. 将本仓库的 userpatches/ 同步到隔离的 Armbian 构建目录中
#   4. 通过 GITHUB_OUTPUT 向后续 CI 步骤输出 extensions 和 dtb 两个变量
#
# 用法（需在仓库根目录运行）：
#   bash tools/ci/prepare.sh <variant> <armbian_build_dir>
#
# 参数：
#   variant           镜像版本：server | atv
#   armbian_build_dir 临时检出的 armbian/build 目录路径
# ==============================================================================
set -euo pipefail

# --- 1. 参数解析与安全校验 ----------------------------------------------------
variant=${1:?缺少参数: variant}
build_dir=$(realpath "${2:?缺少参数: armbian_build_dir}")

# 确认目标是干净的 armbian/build 检出目录，避免误改当前仓库或软链接目标
if [[ ! -e "$build_dir/compile.sh" || "$build_dir" == "$PWD" || -L "$build_dir/userpatches" ]]; then
    echo "Invalid Armbian build directory: $build_dir" >&2
    exit 1
fi

# 校验稳定版设备树文件完整性
sha256sum -c dts/STABLE.sha256

# --- 2. 根据 variant 确定启用的扩展与目标 DTB ----------------------------------
# 基础扩展列表：
#   - radxa-aic8800  : Armbian 上游自带，安装 AIC8800 Wi-Fi/蓝牙驱动
#   - custom-lz-dtb  : 安装 D-3588 设备树、配置 Vendor U-Boot、修复 RTC 与 SDIO 时钟
#   - d3588-graphics : 安装 Mesa Backports GPU 加速与 Weston 全屏环境
extensions="radxa-aic8800,custom-lz-dtb,d3588-graphics"
dtb_file="rk3588-lz-d3588-bsp61.dtb"

case "$variant" in
    server)
        # 标准 Server 版：使用默认扩展列表和 BSP DTB
        ;;
    atv)
        # Android TV 版：额外启用 Waydroid / ATV 容器扩展
        extensions+=",d3588-atv"
        ;;
    *)
        echo "Unknown variant: $variant" >&2
        exit 2
        ;;
esac

# --- 3. 同步 userpatches 到构建目录 -------------------------------------------
mkdir -p "$build_dir/userpatches"
rsync -a --exclude=/extensions/custom-lz-dtb/rk3588-lz-d3588.dtb \
    --exclude=/extensions/custom-lz-dtb/rk3588-lz-d3588-R1.dtb userpatches/ "$build_dir/userpatches/"

# --- 4. 输出校验信息与 GitHub Actions 步骤变量 ---------------------------------
custom_dtb_dir="$build_dir/userpatches/extensions/custom-lz-dtb"
cmp "userpatches/extensions/custom-lz-dtb/$dtb_file" "$custom_dtb_dir/$dtb_file"

{
    echo "extensions=$extensions"
    echo "dtb=$dtb_file"
} >> "${GITHUB_OUTPUT:?GITHUB_OUTPUT 未设置}"
