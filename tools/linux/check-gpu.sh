#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/checks.sh"
export LC_ALL=C
platform=${1:-gbm}
case $platform in
    gbm) ;;
    wayland)
        export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
        export WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-wayland-0} ;;
    *) echo 'Use gbm or wayland'; exit 2;;
esac
vendor_kernel "$(uname -r)" || { echo 'Expected Rockchip vendor 6.1 kernel'; exit 1; }
panthor_bound
out=$(eglinfo -B -p "$platform")
grep -i 'profile renderer' <<<"$out" || :
renderer_ok <<<"$out" || { echo 'Expected Panfrost GLES on Mali-G610' >&2; exit 1; }
info=$(vulkaninfo --summary)
grep -E 'deviceName|driverName' <<<"$info"
panvk_ok <<<"$info" || { echo 'No PanVK device for Mali-G610' >&2; exit 1; }
echo "PASS: $platform GLES renderer and PanVK enumeration. Check Weston logs and Vulkan rendering separately."
