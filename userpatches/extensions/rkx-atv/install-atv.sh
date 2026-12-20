#!/bin/bash
# 仅在目标 ARM64 根文件系统中安装依赖，构建机无需初始化 Binder 或 LXC。
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
[[ $(dpkg --print-architecture) == arm64 ]]
. /etc/os-release
[[ ${VERSION_CODENAME:-} == trixie ]]

# 现有源找不到 Waydroid 时才临时启用 Backports，退出时删除临时源。
source_file=$(mktemp /etc/apt/sources.list.d/d3588-atv-XXXXXX.list)
trap 'rm -f -- "$source_file"' EXIT
apt-get -o Acquire::Retries=3 update
if ! apt-cache madison waydroid | grep 'trixie-backports/' >/dev/null; then
  echo 'deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] https://deb.debian.org/debian trixie-backports main' > "$source_file"
  apt-get -o Acquire::Retries=3 update
fi

apt-get -y --no-remove --no-install-recommends -o Acquire::Retries=3 install \
  waydroid/trixie-backports lxc socat dnsmasq-base iproute2 iptables pipewire-audio wireplumber \
  pulseaudio-utils alsa-utils dbus-user-session libpam-systemd kbd procps python3 python3-dbus python3-gi gir1.2-glib-2.0 python3-pygame fonts-dejavu-core

# 配对独立于 Android 初始化和桌面自启。
/usr/bin/python3 -I -c 'import dbus.service, dbus.mainloop.glib; from gi.repository import GLib'

# 离线禁用自启，容器和音频服务由 atv start 按需启动。
for unit in lxc-monitord lxc-net lxc waydroid-container d3588-atv; do
  if [[ -f /usr/lib/systemd/system/$unit.service || -f /etc/systemd/system/$unit.service ]]; then
    systemctl --root=/ disable "$unit.service"
  fi
done

# 用户级服务和套接字需单独设置，避免套接字自动拉起音频服务。
for unit in filter-chain.service pipewire-pulse.service pipewire.service wireplumber.service pipewire-pulse.socket pipewire.socket; do
  if [[ -f /usr/lib/systemd/user/$unit ]]; then
    systemctl --root=/ --global disable "$unit"
  fi
done

# 构建时检查板上启停流程依赖的命令。
for cmd in waydroid lxc-attach lxc-info runuser fgconsole chvt pactl systemd-run ip iptables dnsmasq socat; do
  command -v "$cmd"
done
dpkg-query -W waydroid lxc pipewire wireplumber
