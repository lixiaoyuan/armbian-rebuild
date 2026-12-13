#!/usr/bin/env bash
set -euo pipefail
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
export WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-wayland-0}
case ${1:-gbm} in
  gbm) platform=gbm;;
  wayland) platform=wayland;;
  *) echo 'Use gbm or wayland';exit 2;;
esac
out=$(eglinfo -B -p "$platform")
lines=$(grep -i 'profile renderer' <<<"$out" || :)
printf '%s\n' "$lines"
grep -Ei 'OpenGL ES profile renderer:.*Mali-G610.*Panfrost' <<<"$lines" >/dev/null || { echo 'No Panfrost GLES renderer' >&2;exit 1; }
info=$(vulkaninfo --summary)
grep -E 'deviceName|driverName' <<<"$info"
grep -E 'driverName.*panvk' <<<"$info" >/dev/null
