#!/bin/bash
# Runs inside a new ARM64 rootfs only; never initialize Binder/LXC on the runner.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
[[ $(dpkg --print-architecture) == arm64 ]]
. /etc/os-release
[[ ${VERSION_CODENAME:-} == trixie ]]
source_file=$(mktemp /etc/apt/sources.list.d/d3588-atv-XXXXXX.list)
trap 'rm -f -- "$source_file"' EXIT
apt-get -o Acquire::Retries=3 update
if ! apt-cache madison waydroid | grep 'trixie-backports/' >/dev/null; then
  echo 'deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] https://deb.debian.org/debian trixie-backports main' > "$source_file"
  apt-get -o Acquire::Retries=3 update
fi
apt-get -y --no-remove --no-install-recommends -o Acquire::Retries=3 install \
  waydroid/trixie-backports lxc dnsmasq-base pipewire-audio wireplumber \
  pulseaudio-utils alsa-utils dbus-user-session libpam-systemd kbd procps python3
# systemctl --root operates offline. Leave login sessions and existing non-ATV services alone.
for unit in lxc-monitord lxc-net lxc waydroid-container d3588-atv; do
  if [[ -f /usr/lib/systemd/system/$unit.service || -f /etc/systemd/system/$unit.service ]]; then
    systemctl --root=/ disable "$unit.service"
  fi
done
for unit in filter-chain.service pipewire-pulse.service pipewire.service wireplumber.service pipewire-pulse.socket pipewire.socket; do
  if [[ -f /usr/lib/systemd/user/$unit ]]; then systemctl --root=/ --global disable "$unit"; fi
done
for cmd in waydroid lxc-attach lxc-info runuser fgconsole chvt pactl systemd-run; do command -v "$cmd"; done
dpkg-query -W waydroid lxc pipewire wireplumber
