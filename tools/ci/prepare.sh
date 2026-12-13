#!/usr/bin/env bash
# Run in the project root. Modify only a fresh build framework checkout.
set -euo pipefail
variant=${1:?variant}
build=$(realpath "${2:?framework checkout}")
[[ -e $build/compile.sh && $build != "$PWD" && ! -L $build/userpatches ]]
sha256sum -c dts/STABLE.sha256
ext=radxa-aic8800,custom-lz-dtb,d3588-graphics
dtb=rk3588-lz-d3588-R1.dtb
case "$variant" in
    server) ;;
    atv) ext+=,d3588-atv;;
    experimental-R1|experimental-R2|experimental-A1)
        (cd dts/D3588-P21-offline && sha256sum -c SHA256SUMS)
        dtb="rk3588-lz-d3588-${variant#experimental-}.dtb";;
    *) echo 'Unknown variant' >&2; exit 2;;
esac
mkdir -p "$build/userpatches"
rsync -a userpatches/ "$build/userpatches/"
custom=$build/userpatches/extensions/custom-lz-dtb
if [[ $variant == experimental-* ]]; then
    install -m644 "dts/D3588-P21-offline/candidates/$dtb" "$custom/$dtb"
    printf '%s\n' "$dtb" > "$custom/candidate.name"
else
    [[ ! -e $custom/candidate.name ]] || { echo 'Stale experimental selection' >&2; exit 1; }
fi
sha256sum "$custom/$dtb"
{ echo "extensions=$ext"; echo "dtb=$dtb"; } >>"${GITHUB_OUTPUT:?}"
