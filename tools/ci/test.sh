#!/usr/bin/env bash
# Local, no network or root. Exercise real image hooks against temporary files.
set -euo pipefail
cd "$(dirname "$0")/../.."
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
export GITHUB_SHA=0123456789abcdef0123456789abcdef01234567 GITHUB_RUN_ID=42 GITHUB_RUN_ATTEMPT=3
for f in tools/linux/*.sh tools/android/*.sh userpatches/extensions/*/*.sh userpatches/extensions/rkx-atv/atv tools/ci/*.sh;do bash -n "$f";done
sh -n userpatches/extensions/rkx-graphics/d3588-weston
bash tools/ci/test-bsp.sh
bash tools/ci/test-kernel.sh
bash tools/ci/test-bluetooth.sh
bash tools/ci/test-atv-apps.sh
bash tools/ci/test-atv-adb.sh
"${PYTHON:-python3}" -I -B tools/ci/test-atv-pair.py
"${PYTHON:-python3}" -I tools/ci/test-atv-splash.py
bash tools/ci/test-linux.sh
bash tools/ci/test-graphics.sh
sha256sum -c dts/STABLE.sha256
for v in server atv; do
    build=$t/$v; mkdir -p "$build/images"; touch "$build/compile.sh"
    export GITHUB_OUTPUT=$build/outputs
    bash tools/ci/prepare.sh "$v" "$build" > /dev/null
    common=radxa-aic8800,rkx-uboot,rkx-kernel,rkx-dtb,rkx-rtc,rkx-aic8800,rkx-graphics,rkx-remote
    if [[ $v == atv ]]; then common+=,rkx-atv; fi
    grep -Fxq "extensions=$common" "$GITHUB_OUTPUT"
    for ext in ${common//,/ }; do
        [[ $ext == radxa-aic8800 || -s $build/userpatches/extensions/$ext/$ext.sh ]]
    done
    grep -Fxq 'dtb=rk3588-lz-d3588-bsp61.dtb' "$GITHUB_OUTPUT"
    bash tools/ci/test-image-hooks.sh "$v" "$build"
    version=6.1.172; label=Server
    if [[ $v == atv ]]; then version=6.1.173; label=ATV; fi
    printf '%s' "$v" | xz >"$build/images/Armbian_26_Orangepi5-plus_trixie_vendor_$version.img.xz"
    bash tools/ci/package.sh "$v" "$build/images" "$build/dist"
    artifact=$(sed -n 's/^name=//p' "$GITHUB_OUTPUT" | tail -1)
    [[ $artifact == "D3588-Trixie-$label-$version-01234567-42.3" ]]
    image=$(basename "$build/dist/"*.img.xz)
    [[ $image =~ ^"D3588-Trixie-$label-$version-"[0-9]{8}\.img\.xz$ ]]
    [[ -f $build/dist/$image.sha256 ]]
    (cd "$build/dist"; sha256sum -c *.sha256 >/dev/null; [[ $(xzcat *.xz) == "$v" ]])
done
[[ $(find "$t" -name '*.img.xz' -printf '%f\n' |sort -u |wc -l) == 2 ]]
if bash tools/ci/prepare.sh bad "$build" >/dev/null 2>&1; then exit 1;fi
if bash tools/ci/package.sh atv "$build/images" "$t/empty" 2>/dev/null; then exit 1; fi
for bad in current_6.1.172 vendor_6.12.1 vendor_6.1.172-current vendor_6.1.172-vendor vendor_6.1.172_desktop vendor_6.1.172.1; do
    file="$build/images/Armbian_26_Orangepi5-plus_trixie_$bad.img.xz"
    printf 'bad' | xz > "$file"
    if bash tools/ci/package.sh atv "$build/images" "$t/rejected" 2>/dev/null; then exit 1; fi
    rm "$file"
done
printf 'invalid xz' > "$build/images/Armbian_26_Orangepi5-plus_trixie_vendor_6.1.172.img.xz"
if bash tools/ci/package.sh atv "$build/images" "$t/rejected" 2>/dev/null; then exit 1; fi
"${PYTHON:-python3}" -I tools/ci/test-import.py
"${PYTHON:-python3}" -I -B tools/ci/test-packages-release.py
"${PYTHON:-python3}" -I -B tools/ci/test-packages-android.py
