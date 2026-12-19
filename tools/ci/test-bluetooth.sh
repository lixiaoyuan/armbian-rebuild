#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
EXTENSION_DIR=$t/ext
cp -r userpatches/extensions/rkx-aic8800 "$EXTENSION_DIR"
source "$EXTENSION_DIR/rkx-aic8800.sh"
SDCARD=$t/root
fw=$SDCARD/usr/lib/firmware/aic8800_fw/SDIO/aic8800
mkdir -p "$fw" "$SDCARD/etc"
ln -s usr/lib "$SDCARD/lib"
for name in fw_patch_u03 fw_patch_table_u03 fmacfw fw_adid_u03; do echo vendor > "$fw/$name.bin"; done
exit_with_error() { echo "$*" >&2; exit 1; }
chroot_sdcard() { [[ $* == 'systemd-hwdb update' && -s $SDCARD/etc/udev/hwdb.d/90-d3588-cmcc.hwdb ]] && touch "$t/updated"; }
source userpatches/extensions/rkx-remote/rkx-remote.sh
apply() {
    post_install_kernel_debs__zzzz_d3588_bluetooth
    EXTENSION_DIR=userpatches/extensions/rkx-remote post_install_kernel_debs__zzzzz_rkx_remote
}
apply
apply
[[ -f $t/updated ]]
(cd "$fw" && sha256sum -c "$EXTENSION_DIR/bluetooth/SHA256SUMS")
for f in fmacfw fw_adid_u03; do grep -Fxq vendor "$fw/$f.bin"; done
rule=$SDCARD/etc/udev/hwdb.d/90-d3588-cmcc.hwdb
[[ $(grep -vE '^#|^$' "$rule") == $'evdev:input:b0005v0416p0300e0110-*\n KEYBOARD_KEY_c0041=enter' ]]
echo sentinel > "$fw/fw_patch_u03.bin"
echo corrupt >> "$EXTENSION_DIR/bluetooth/fw_patch_table_u03.bin"
if (apply) >"$t/log" 2>&1; then exit 1; fi
grep -Fxq sentinel "$fw/fw_patch_u03.bin"
echo 'D3588 Bluetooth checks passed'
