#!/usr/bin/env bash
# Local, no network or root. Exercise real image hooks against temporary files.
set -euo pipefail
cd "$(dirname "$0")/../.."
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
export GITHUB_SHA=0123456789abcdef0123456789abcdef01234567 GITHUB_RUN_ID=42 GITHUB_RUN_ATTEMPT=3
for f in tools/linux/*.sh tools/android/*.sh userpatches/extensions/*/*.sh userpatches/extensions/d3588-atv/atv tools/ci/*.sh;do bash -n "$f";done
sh -n userpatches/extensions/d3588-graphics/d3588-weston
bash tools/ci/test-bsp.sh
bash tools/ci/test-kernel.sh
bash tools/ci/test-bluetooth.sh
bash tools/ci/test-linux.sh
bash tools/ci/test-graphics.sh
sha256sum -c dts/STABLE.sha256
for v in server atv; do
    build=$t/$v; mkdir -p "$build/images"; touch "$build/compile.sh"
    export GITHUB_OUTPUT=$build/outputs
    bash tools/ci/prepare.sh "$v" "$build" > /dev/null
    EXTENSION_DIR=$build/userpatches/extensions/custom-lz-dtb
    source "$build/userpatches/config-opi5plus.conf"
    [[ $BRANCH == vendor && $INSTALL_HEADERS == yes && $BOARD_FIRMWARE_INSTALL == -full ]]
    SDCARD=$build/root; BOARD=orangepi5-plus; RELEASE=trixie; LINUXFAMILY=rk35xx
    IMAGE_INSTALLED_KERNEL_VERSION=6.1.172
    mkdir -p "$SDCARD/boot/dtb/rockchip" "$SDCARD/etc/systemd/system"
    printf 'verbosity=1\nfdtfile=previous.dtb\n' > "$SDCARD/boot/armbianEnv.txt"
    display_alert(){ :; }
    exit_with_error(){ echo "$*" >&2;exit 1; }
    source "$EXTENSION_DIR/custom-lz-dtb.sh"
    image_specific_armbian_env_ready__install_lz_dtb
    [[ -x $SDCARD/usr/local/sbin/rtc-hym8563-rebind ]]
    [[ $(grep '^serialcon=' "$SDCARD/boot/armbianEnv.txt") == serialcon=ttyS2 ]]
    [[ ! -e $SDCARD/boot/dtb/rockchip/rk3588-lz-d3588.dtb ]]
    [[ ! -e $SDCARD/boot/dtb/rockchip/rk3588-lz-d3588-R1.dtb ]]
    expected=userpatches/extensions/custom-lz-dtb/rk3588-lz-d3588-bsp61.dtb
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
"${PYTHON:-python3}" packages/scripts/test_release.py
