#!/usr/bin/env bash
# Exercise each variant in a fresh process with its own target filesystem.
set -euo pipefail
cd "$(dirname "$0")/../.."
v=${1:?server or atv}
[[ $v == server || $v == atv ]]
build=${2:?prepared build directory}
SDCARD=$(mktemp -d)
trap 'rm -rf -- "$SDCARD"' EXIT
EXTENSION_DIR=$build/userpatches/extensions/rkx-dtb
source "$build/userpatches/config-opi5plus.conf"
[[ $BRANCH == vendor && $INSTALL_HEADERS == yes && $BOARD_FIRMWARE_INSTALL == -full ]]
BOARD=orangepi5-plus; RELEASE=trixie; LINUXFAMILY=rk35xx
IMAGE_INSTALLED_KERNEL_VERSION=6.1.172
mkdir -p "$SDCARD/boot/dtb/rockchip" "$SDCARD/etc/systemd/system"
printf 'verbosity=1\nfdtfile=previous.dtb\n' > "$SDCARD/boot/armbianEnv.txt"
display_alert(){ :; }
exit_with_error(){ echo "$*" >&2;exit 1; }
source "$EXTENSION_DIR/rkx-dtb.sh"
image_specific_armbian_env_ready__install_lz_dtb
EXTENSION_DIR=$build/userpatches/extensions/rkx-rtc
source "$EXTENSION_DIR/rkx-rtc.sh"
image_specific_armbian_env_ready__rkx_rtc
[[ -x $SDCARD/usr/local/sbin/rtc-hym8563-rebind ]]
[[ $(grep '^serialcon=' "$SDCARD/boot/armbianEnv.txt") == serialcon=ttyS2 ]]
[[ ! -e $SDCARD/boot/dtb/rockchip/rk3588-lz-d3588.dtb ]]
[[ ! -e $SDCARD/boot/dtb/rockchip/rk3588-lz-d3588-R1.dtb ]]
expected=userpatches/extensions/rkx-dtb/rk3588-lz-d3588-bsp61.dtb
cmp "$expected" "$SDCARD/boot/dtb/rockchip/${expected##*/}"
[[ $(grep '^fdtfile=' "$SDCARD/boot/armbianEnv.txt") == "fdtfile=rockchip/${expected##*/}" ]]
if [[ $v == atv ]];then
    EXTENSION_DIR=$build/userpatches/extensions/rkx-atv
    touch "$SDCARD/etc/debian_version"
    chroot_sdcard(){ [[ $1 == /bin/bash && -s $SDCARD$2 ]]; }
    source "$EXTENSION_DIR/rkx-atv.sh"
    post_install_kernel_debs__zz_d3588_atv
    test -x "$SDCARD/usr/local/bin/atv"
    test -s "$SDCARD/usr/local/lib/d3588-atv/apps.sh"
    test -s "$SDCARD/usr/local/lib/d3588-atv/splash.py"
    for apk in aerial-standard.apk dangbei.apk; do
        cmp "$EXTENSION_DIR/apks/$apk" "$SDCARD/usr/local/lib/d3588-atv/apks/$apk"
    done
    test -s "$SDCARD/etc/systemd/system/d3588-atv.service"
    test -s "$SDCARD/usr/local/lib/d3588-atv/media_codecs.xml"
fi
EXTENSION_DIR=$build/userpatches/extensions/rkx-remote
source "$EXTENSION_DIR/rkx-remote.sh"
chroot_sdcard() {
    case "$*" in
        'systemd-hwdb update') test -s "$SDCARD/etc/udev/hwdb.d/90-d3588-cmcc.hwdb" ;;
        'systemctl --root=/ enable d3588-remote-pair.service') touch "$SDCARD/pair-enabled" ;;
        *) return 1 ;;
    esac
}
post_install_kernel_debs__zzzzz_rkx_remote
if [[ $v == atv ]]; then
    test -f "$SDCARD/pair-enabled"
    cmp "$EXTENSION_DIR/pair.py" "$SDCARD/usr/local/lib/d3588-atv/pair.py"
    cmp "$EXTENSION_DIR/d3588-remote-pair.service" "$SDCARD/etc/systemd/system/d3588-remote-pair.service"
else
    [[ ! -e $SDCARD/pair-enabled && ! -e $SDCARD/usr/local/lib/d3588-atv/pair.py && ! -e $SDCARD/etc/systemd/system/d3588-remote-pair.service ]]
fi
