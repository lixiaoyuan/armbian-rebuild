#!/bin/bash
# 构建时在 Trixie 镜像内执行，首次启动无需联网安装图形栈。
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
[[ $(dpkg --print-architecture) == arm64 ]] || exit 1

apt-get -o Acquire::Retries=3 update

# 部分缓存到首次启动才启用 Backports，构建时按需临时添加签名源。
if ! apt-cache madison mesa-libgallium | grep 'trixie-backports/' >/dev/null; then
    source_file=$(mktemp /etc/apt/sources.list.d/d3588-XXXXXX.list)
    trap 'rm -f -- "$source_file"' EXIT
    printf '%s\n' 'deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] https://deb.debian.org/debian trixie-backports main' > "$source_file"
    apt-get -o Acquire::Retries=3 update
fi

# 仅为 Mesa 组件指定 Backports，其他包沿用镜像的 APT 优先级。
mesa=(mesa-libgallium libglx-mesa0 libgl1-mesa-dri libegl-mesa0 libgbm1 mesa-vulkan-drivers)
targets=()
for pkg in "${mesa[@]}"; do
    targets+=("$pkg/trixie-backports")
done
apt-get -y --no-install-recommends --no-remove -o Acquire::Retries=3 install \
    weston mesa-utils vulkan-tools libgles2 bluez rfkill "${targets[@]}"

# 两版共用 AIC8800 UART 蓝牙，板级服务依赖 BlueZ 和 rfkill。
test -f /usr/lib/systemd/system/bluetooth.service
for cmd in hciattach bluetoothctl rfkill; do
    command -v "$cmd" >/dev/null || { echo "Missing Bluetooth tool: $cmd" >&2; exit 1; }
done

# 以 Gallium 为版本基准，拒绝过旧或不同版本混装的 Mesa 组件。
version=$(dpkg-query -W -f='${Version}' mesa-libgallium)
dpkg --compare-versions "$version" ge '26.1.6~' || {
    echo "Unsupported Mesa: $version" >&2
    exit 1
}
for pkg in "${mesa[@]}"; do
    [[ $(dpkg-query -W -f='${Version}' "$pkg") == "$version" ]] || {
        echo "Mesa version mismatch: $pkg" >&2
        exit 1
    }
done
dpkg-query -W weston "${mesa[@]}"

# 确认全屏外壳、Vulkan 驱动描述和板上验收工具均已安装。
test -f /usr/lib/aarch64-linux-gnu/weston/kiosk-shell.so
# Debian 多架构构建也可能在 ICD 文件名中带架构后缀。
test -f /usr/lib/aarch64-linux-gnu/libvulkan_panfrost.so
test -f /usr/share/vulkan/icd.d/panfrost_icd.json ||
    test -f /usr/share/vulkan/icd.d/panfrost_icd.aarch64.json
test -x /usr/bin/weston-simple-egl
