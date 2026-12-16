#!/usr/bin/env bash
# Validate the flattened tree that will actually boot, including phandle targets.
set -euo pipefail
tree=${1:-userpatches/extensions/custom-lz-dtb/rk3588-lz-d3588-bsp61.dtb}
[[ -s $tree ]] || { echo "Missing BSP DTB: $tree" >&2; exit 1; }
dtc -q -I dtb -O dts "$tree" >/dev/null
"${PYTHON:-python3}" -I tools/ci/test-bsp.py "$tree"
