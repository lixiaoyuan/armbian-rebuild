#!/usr/bin/env bash
# No board, root privileges, FFmpeg or network required.
set -euo pipefail
cd "$(dirname "$0")/../linux"
reject(){ if "$@" >/dev/null 2>&1; then echo "Unexpected success: $*" >&2; exit 1; fi; }
sha256sum -c SHA256SUMS
for mode in R1 R2 A1; do
    rc=0; bash preflight.sh "$mode" >/dev/null 2>&1 || rc=$?
    [[ $rc == 2 ]] || { echo "Legacy preflight accepted $mode"; exit 1; }
    reject bash check-video.sh "$mode" --isolated-lab
done
reject bash check-video.sh mpp
source ./checks.sh
video_medium_ok --isolated-lab SD ext4
video_medium_ok --temporary-emmc MMC tmpfs
reject video_medium_ok --temporary-emmc MMC ext4
reject video_medium_ok --temporary-emmc SD tmpfs
reject video_medium_ok --isolated-lab MMC tmpfs
reject video_medium_ok --unknown MMC tmpfs
vendor_kernel 6.1.172-vendor-rk35xx
reject vendor_kernel 6.1.172-current-rk35xx
reject vendor_kernel 6.12.1-vendor-rk35xx
reject vendor_kernel 6.1.172-vendor-rk35xx-stale
t=$(mktemp -d); trap 'rm -rf -- "$t"' EXIT
gpu=$t/gpu-panthor@fb000000
mkdir "$t/gpu@fb000000" "$gpu"
printf 'disabled\0' > "$t/gpu@fb000000/status"
printf 'okay\0' > "$gpu/status"
printf 'rockchip,rk3588-mali\0arm,mali-valhall-csf\0' > "$gpu/compatible"
printf '\0\0\0\1' > "$gpu/mali-supply"
gpu_tree_ok "$t"
printf 'okay\0' > "$t/gpu@fb000000/status"
reject gpu_tree_ok "$t"
printf 'disabled\0' > "$t/gpu@fb000000/status"
: > "$gpu/mali-supply"
reject gpu_tree_ok "$t"
renderer_ok <<< 'OpenGL ES profile renderer: Mali-G610 MC4 (Panfrost)'
reject renderer_ok <<< 'OpenGL ES profile renderer: llvmpipe (LLVM)'
reject renderer_ok <<< $'OpenGL ES profile renderer: Mali-G610 MC4 (Panfrost)\nOpenGL ES profile renderer: llvmpipe'
panvk_ok <<< $'GPU0:\n deviceName = Mali-G610 MC4\n driverName = panvk\nGPU1:\n deviceName = llvmpipe\n driverName = llvmpipe'
reject panvk_ok <<< $'GPU0:\n deviceName = Mali-G610 MC4\n driverName = other\nGPU1:\n deviceName = llvmpipe\n driverName = panvk'
media(){ "${PYTHON:-python3}" -I media.py "$@"; }
irq=$' CPU0 CPU1\n11: 3 5 GICv3 123 Level fdc38100.rkvdec-core\n12: 1 2 GICv3 124 Level fdc48100.rkvdec-core\n13: 100 0 GICv3 125 Level rga3\n14: 10 1 GICv3 127 Level fdc38700.iommu'
[[ $(media irq mpp <<< "$irq") == 11 && $(media irq rga <<< "$irq") == 100 ]]
media irq mpp 10 <<< "$irq"
reject media irq mpp 11 <<< "$irq"
reject media irq rga <<< $' CPU0\n11: 99 Level rkvdec'
reject media irq rga <<< $' CPU0\n11: bad Level rga2'
[[ $(media pattern | wc -c) -eq 345600 ]]
"${PYTHON:-python3}" -I -c 'import sys;sys.stdout.buffer.write((bytes([32])*160+bytes([192])*160)*180 + bytes([128])*28800)' | media verify rga
reject media verify rga </dev/null
"${PYTHON:-python3}" -I -c 'import sys;sys.stdout.buffer.write(bytes(86400))' | reject media verify rga
reject media verify mpp </dev/null
printf 'BSP board checks passed offline\n'
