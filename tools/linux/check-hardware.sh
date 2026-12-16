#!/usr/bin/env bash
# Read-only inventory, run before starting Android TV.
set -euo pipefail
shopt -s nullglob
fail=0
bash "$(dirname "$0")/preflight.sh" "${1-bsp}" || fail=$?
if (( fail == 2 )); then exit 2; fi
bad(){ echo "FAIL: $*" >&2; fail=1; }
cat /etc/os-release /sys/devices/system/cpu/online
free -h
findmnt -no SOURCE,FSTYPE /
lsblk -o NAME,TYPE,SIZE,MOUNTPOINTS
for f in /sys/class/thermal/thermal_zone*/type; do paste "$f" "${f%type}temp"; done
ip -br link
for f in /sys/class/net/*/device/driver /sys/class/drm/{card*,renderD*}/device/driver \
         /sys/bus/sdio/devices/*/driver /sys/bus/i2c/devices/{6-0051,7-0011}/driver; do
    if [[ -L $f ]]; then echo "$f: $(readlink -f "$f")"; fi
done
for f in /sys/class/drm/*/status; do echo "$f: $(cat "$f")"; done
cat /proc/asound/cards
ls -l /dev/{mpp_service,rga,dma_heap/*,rtc*,ttyS*,i2c-*,input/event*} || bad 'device inventory incomplete'
[[ /sys/class/rtc/rtc0/device -ef /sys/bus/i2c/devices/6-0051 && -c /dev/rtc0 ]] || bad 'rtc0 must use I2C6 @51'
[[ /sys/class/tty/ttyS4/device/of_node -ef /sys/firmware/devicetree/base/serial@febc0000 && -c /dev/ttyS4 ]] || bad 'ttyS4 must use UART9'
sdio=(/sys/bus/sdio/devices/*/driver)
if (( ! ${#sdio[@]} )); then bad 'no SDIO driver'; fi
hci=(/sys/class/bluetooth/hci*)
if (( ! ${#hci[@]} )); then bad 'no Bluetooth HCI'; fi
systemctl --failed --no-pager
exit "$fail"
