#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
t=$(mktemp -d); trap 'rm -rf -- "$t"' EXIT
reject(){ if "$@" 2>/dev/null; then echo "Unexpected success: $*"; exit 1; fi; }
base=rk3588-lz-d3588.dtb
cp "userpatches/extensions/custom-lz-dtb/$base" "$t/"
stage(){ python3 -I tools/linux/stage-r1.py "$t/env" "$t/$base" "$t/$1"; }
printf 'rootdev=UUID=test\nfdtfile=rockchip/%s\nverbosity=1\n' "$base" > "$t/env"
stage kit
cmp "$t/env" "$t/kit/armbianEnv.base"
sed 's/d3588.dtb/d3588-R1.dtb/' "$t/env" | cmp - "$t/kit/armbianEnv.R1"
cmp "$t/kit/rk3588-lz-d3588-R1.dtb" userpatches/extensions/custom-lz-dtb/rk3588-lz-d3588-R1.dtb
reject stage kit
echo overlays=test >> "$t/env"; reject stage overlay
cp "$t/kit/armbianEnv.base" "$t/env"; echo fdtfile=bad >> "$t/env"; reject stage duplicate
cp "$t/kit/armbianEnv.base" "$t/env"; echo bad >> "$t/$base"; reject stage corrupt
irq(){ python3 -I tools/linux/video-irq.py "$@" < "$t/irq"; }
printf ' CPU0 CPU1\n11: 0 2 GICv3 123 Level fdc38100.video-codec\n12: 1 3 GICv3 124 Level fdc40100.video-codec\n15: 99 9 GICv3 140 Level fdc70000.video-codec\n' > "$t/irq"
[[ $(irq R1) == 6 && $(irq R2) == 6 && $(irq A1) == 108 ]]
irq R1 5
reject irq R1 6
reject irq R1 7
sed -i '/fdc[34]/d' "$t/irq"; reject irq R1
: > "$t/irq"; reject irq R1
echo 'R1 offline checks passed'
