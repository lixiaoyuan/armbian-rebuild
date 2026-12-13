#!/usr/bin/env bash
# No driver loading, mounts, register access, or Android startup.
set -eu
printf 'Board: '; tr -d '\0' </proc/device-tree/model; echo
uname -r
cat /sys/devices/system/cpu/online
free -h
lsblk -o NAME,TYPE,SIZE,MOUNTPOINTS
for f in /sys/class/thermal/thermal_zone*/type; do paste "$f" "${f%type}temp"; done
for f in /sys/class/net/*/device/driver /sys/class/drm/{card?,renderD*}/device/driver; do
    if [[ -L $f ]];then echo "$f: $(basename "$(readlink -f "$f")")";fi
done
for f in /sys/class/drm/*/status; do echo "$f: $(cat "$f")"; done
cat /proc/asound/cards
systemctl --failed --no-pager
bash "$(dirname "$0")/../../dts/D3588-P21-offline/preflight.sh" "${1:-base}"
