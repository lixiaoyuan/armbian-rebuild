#!/usr/bin/env bash
# Read-only. No driver loading, DT changes, or opening media devices.
set -euo pipefail
case ${1-bsp} in bsp|base) ;; *) echo 'Usage: bash preflight.sh [bsp]' >&2; exit 2;; esac
source "$(dirname "$0")/checks.sh"
shopt -s nullglob
root=/sys/firmware/devicetree/base
fail=0
bad(){ echo "FAIL: $*" >&2; fail=1; }
property(){ tr -d '\0' <"$1"; }
echo "kernel=$(uname -r) model=$(property "$root/model")"
vendor_kernel "$(uname -r)" || bad 'expected 6.1.x-vendor-rk35xx'
grep -azFxq 'liontron,rk3588-d3588' "$root/compatible" || bad 'wrong board'
[[ -z $(ls -A /sys/kernel/config/device-tree/overlays 2>/dev/null || :) ]] || bad 'runtime overlay present'
# Neither unit exists on Server. A systemd query error must still stop workloads.
active=$(systemctl list-units --plain --no-legend --no-pager --state=active,activating,deactivating,reloading,failed \
    d3588-atv.service waydroid-container.service)
[[ -z $active ]] || bad "need an isolated baseline: $active"

gpu_tree_ok "$root" || bad 'expected disabled vendor GPU and enabled CSF Panthor with mali-supply'
panthor_bound || bad 'Panthor not bound'
for path in /dev/mali* /sys/module/mali* /usr/lib/{,aarch64-linux-gnu/}lib[Mm]ali*.so*; do
    [[ $path == /sys/module/mali_dp ]] && continue
    bad "vendor Mali: $path"
done
packages=$(dpkg-query -W -f='${db:Status-Status} ${Package}\n')
if grep -Ei '^installed .*libmali' <<<"$packages"; then bad 'libmali installed'; fi

for dev in mpp_service rga dma_heap/system dma_heap/system-uncached; do
    [[ -c /dev/$dev ]] || bad "missing /dev/$dev"
done
for addr in fdc30000 fdc38100 fdc48100 fdc70000 fdb50400 fdb60000 fdb70000 fdb80000 \
            fdc38700 fdc48700 fdca0000 fdb50800 fdb60f00 fdb70f00; do
    drivers=(/sys/bus/platform/devices/"$addr".*/driver)
    if ((${#drivers[@]})); then readlink -f "${drivers[@]}"; else bad "unbound media engine @$addr"; fi
done
if (( ! fail )); then echo 'PASS: BSP structure and bindings only. No hardware workload executed.'; fi
exit "$fail"
