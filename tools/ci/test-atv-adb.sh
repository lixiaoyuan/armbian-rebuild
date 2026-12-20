#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
src=userpatches/extensions/rkx-atv
grep -Fxq 'Wants=d3588-adb.service' "$src/d3588-atv.service"
grep -Fxq 'PartOf=d3588-atv.service' "$src/d3588-adb.service"
grep -Fq 'TCP4-LISTEN:5555,bind=0.0.0.0,reuseaddr,fork' "$src/adb.sh"
source "$src/adb.sh"
android() {
    echo "$*" >> "$t/log"
    case "$*" in
        'getprop ro.adb.secure') echo "$secure" ;;
        'getprop sys.boot_completed') echo 1 ;;
        'getprop service.adb.tcp.port') cat "$t/port" ;;
        'setprop service.adb.tcp.port 5555') echo 5555 > "$t/port" ;;
        'settings get global adb_enabled') cat "$t/enabled" ;;
        'settings put global adb_enabled 1') echo 1 > "$t/enabled" ;;
        'ip -4 -o addr show eth0') echo "2: eth0 inet $guest/24 scope global eth0" ;;
        *) return 1 ;;
    esac
}
for bad in 0.0.0.0 127.0.0.1 192.168.1.256 192.168.1.2,fork 8.8.8.8 172.32.0.1; do
    if adb_lan_ip "$bad"; then exit 1; fi
done
for good in 192.168.5.132 10.0.0.2 172.31.0.1; do adb_lan_ip "$good"; done
secure=0
if adb_prepare; then exit 1; fi
if grep -Eq 'setprop|settings put' "$t/log"; then exit 1; fi
secure=1
: > "$t/port"
echo 0 > "$t/enabled"
adb_prepare
adb_prepare
[[ $(grep -c '^setprop ' "$t/log") == 1 && $(grep -c '^settings put ' "$t/log") == 1 ]]
[[ $(cat "$t/port") == 5555 && $(cat "$t/enabled") == 1 ]]
for guest in 192.168.240.112 192.168.240.17; do [[ $(adb_guest_ip) == "$guest" ]]; done
guest=''
if adb_guest_ip; then exit 1; fi
echo 6666 > "$t/port"
if adb_prepare; then exit 1; fi
[[ $(cat "$t/port") == 6666 ]]
echo 'ATV ADB checks passed'
