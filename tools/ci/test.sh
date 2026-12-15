#!/usr/bin/env bash
# Local, no network or root. Exercise real image hooks against temporary files.
set -euo pipefail
cd "$(dirname "$0")/../.."
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
export GITHUB_SHA=0123456789abcdef0123456789abcdef01234567 GITHUB_RUN_ID=42 GITHUB_RUN_ATTEMPT=3
for f in tools/linux/*.sh tools/android/*.sh userpatches/extensions/*/*.sh userpatches/extensions/d3588-atv/atv tools/ci/*.sh;do bash -n "$f";done
sh -n userpatches/extensions/d3588-graphics/d3588-weston
bash tools/ci/test-r1.sh
sha256sum -c dts/STABLE.sha256
r1=rk3588-lz-d3588-R1
# Replay the board's R1 root block on the pinned base without a kernel checkout.
{
    printf '%s\n' '/dts-v1/;' '/plugin/;'
    sed -n '/^&{\/} {$/,/^};$/p' dts/rk3588-lz-d3588.dts
} > "$t/r1.dts"
dtc -@ -qq -I dts -O dtb -o "$t/r1.dtbo" "$t/r1.dts"
fdtoverlay -i userpatches/extensions/custom-lz-dtb/rk3588-lz-d3588.dtb \
    -o "$t/rebuilt.dtb" "$t/r1.dtbo"
dtc -qq -s -I dtb -O dts -o "$t/rebuilt.dts" "$t/rebuilt.dtb"
dtc -qq -s -I dtb -O dts -o "$t/shipped.dts" "userpatches/extensions/custom-lz-dtb/$r1.dtb"
cmp "$t/rebuilt.dts" "$t/shipped.dts"
for v in server atv; do
    build=$t/$v; mkdir -p "$build/images"; touch "$build/compile.sh"
    export GITHUB_OUTPUT=$build/outputs
    bash tools/ci/prepare.sh "$v" "$build" > /dev/null
    EXTENSION_DIR=$build/userpatches/extensions/custom-lz-dtb
    SDCARD=$build/root; BOARD=orangepi5-plus; RELEASE=trixie
    mkdir -p "$SDCARD/boot/dtb/rockchip" "$SDCARD/etc/systemd/system"
    printf 'verbosity=1\nfdtfile=previous.dtb\n' > "$SDCARD/boot/armbianEnv.txt"
    display_alert(){ :; }
    exit_with_error(){ echo "$*" >&2;exit 1; }
    source "$EXTENSION_DIR/custom-lz-dtb.sh"
    image_specific_armbian_env_ready__install_lz_dtb
    cmp userpatches/extensions/custom-lz-dtb/rk3588-lz-d3588.dtb "$SDCARD/boot/dtb/rockchip/rk3588-lz-d3588.dtb"
    expected=userpatches/extensions/custom-lz-dtb/rk3588-lz-d3588-R1.dtb
    grep -Fxq "dtb=${expected##*/}" "$GITHUB_OUTPUT"
    cmp "$expected" "$SDCARD/boot/dtb/rockchip/${expected##*/}"
    [[ $(grep '^fdtfile=' "$SDCARD/boot/armbianEnv.txt") == "fdtfile=rockchip/${expected##*/}" ]]
    if [[ $v == atv ]];then
        grep -q ',d3588-atv$' "$GITHUB_OUTPUT"
        EXTENSION_DIR=$build/userpatches/extensions/d3588-atv
        touch "$SDCARD/etc/debian_version"
        chroot_sdcard(){ [[ $1 == /bin/bash && -s $SDCARD$2 ]]; }
        source "$EXTENSION_DIR/d3588-atv.sh"
        post_install_kernel_debs__zz_d3588_atv
        test -x "$SDCARD/usr/local/bin/atv"
        test -s "$SDCARD/etc/systemd/system/d3588-atv.service"
        test -s "$SDCARD/usr/local/lib/d3588-atv/media_codecs.xml"
    else
        if grep -q 'd3588-atv' "$GITHUB_OUTPUT"; then exit 1; fi
    fi
    printf '%s' "$v" | xz >"$build/images/Armbian_26_Orangepi5-plus_trixie_current_6.18.67.img.xz"
    bash tools/ci/package.sh "$v" "$build/images" "$build/dist"
    artifact=$(sed -n 's/^name=//p' "$GITHUB_OUTPUT" | tail -1)
    [[ $artifact == *-01234567-42.3 ]]
    image=$(basename "$build/dist/"*.img.xz)
    [[ $image =~ ^D3588-Trixie-(Server|ATV)-6\.18\.67-[0-9]{8}\.img\.xz$ ]]
    [[ -f $build/dist/$image.sha256 ]]
    (cd "$build/dist"; sha256sum -c *.sha256 >/dev/null; [[ $(xzcat *.xz) == "$v" ]])
done
[[ $(find "$t" -name '*.img.xz' -printf '%f\n' |sort -u |wc -l) == 2 ]]
if bash tools/ci/prepare.sh bad "$build" >/dev/null 2>&1; then exit 1;fi
if bash tools/ci/package.sh atv "$build/images" "$t/empty" 2>/dev/null; then exit 1; fi
python3 -I tools/ci/test-import.py
