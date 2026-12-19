#!/usr/bin/env bash
# rkx-kernel provides d3588_kernel_release for the target DKMS ABI.
function d3588_patch_sdio_timing() {
	local hdr=$1
	# Radxa selects a separate 150 MHz default on V3 chips.
	sed -i -E 's/^#define (FEATURE_SDIO_CLOCK(_V3)?)[[:space:]].*/#define \1 25000000/;s/^#define FEATURE_SDIO_PHASE[[:space:]].*/#define FEATURE_SDIO_PHASE 0/' "$hdr"
	grep -Fxq '#define FEATURE_SDIO_CLOCK 25000000' "$hdr" && grep -Fxq '#define FEATURE_SDIO_PHASE 0' "$hdr" ||
		exit_with_error 'Cannot patch AIC8800 SDIO timing' "$hdr"
	if grep -q 'FEATURE_SDIO_CLOCK_V3' "$hdr"; then
		grep -Fxq '#define FEATURE_SDIO_CLOCK_V3 25000000' "$hdr" || exit_with_error 'Cannot patch AIC8800 V3 clock' "$hdr"
	fi
}

function post_install_kernel_debs__zzz_patch_aic8800_sdio_clock() {
	local release hdr version driver module vermagic
	local -a sources=("$SDCARD"/usr/src/aic8800-sdio-*)
	release=$(d3588_kernel_release "$SDCARD") || exit_with_error 'No unique AIC8800 target kernel'
	[[ -s $SDCARD/usr/src/linux-headers-$release/Makefile ]] || exit_with_error 'Missing target headers' "$release"
	hdr="${sources[0]}/SDIO/driver_fw/driver/aic8800/aic8800_bsp/aic_bsp_driver.h"
	[[ ${#sources[@]} == 1 && -s $hdr ]] || exit_with_error 'Expected one aic8800-sdio DKMS source' "${sources[*]}"
	version=${sources[0]##*/aic8800-sdio-}
	d3588_patch_sdio_timing "$hdr"
	chroot_sdcard dkms remove "aic8800-sdio/$version" --all || exit_with_error 'Cannot remove stale AIC8800 DKMS build'
	chroot_sdcard dkms install "aic8800-sdio/$version" -k "$release" || exit_with_error 'AIC8800 DKMS rebuild failed' "$release"
	local modules="$SDCARD/lib/modules/$release"
	for driver in aic8800_bsp aic8800_fdrv aic8800_btlpm; do
		module=$(find "$modules" \( -name "${driver}.ko*" -o -name "${driver}_sdio.ko*" \) -print)
		[[ -s $module && $module == "$modules/updates/dkms/${driver}_sdio.ko"* ]] || exit_with_error 'Missing or conflicting AIC8800 module' "$driver $module"
		vermagic=$(modinfo -F vermagic "$module") || exit_with_error 'Cannot inspect AIC8800 module' "$module"
		[[ ${vermagic%% *} == "$release" ]] || exit_with_error 'Wrong AIC8800 module ABI' "$vermagic"
	done
	display_alert 'Rebuilt AIC8800 SDIO at 25 MHz / phase 0' "$release" info
}

# Run after the vendor DKMS install. Only the SDIO U03 Bluetooth pair changes.
function post_install_kernel_debs__zzzz_d3588_bluetooth() {
	local src="${EXTENSION_DIR:?}/bluetooth" root="${SDCARD:?}" name
	local fw="$root/usr/lib/firmware/aic8800_fw/SDIO/aic8800"
	[[ -n ${root//\//} && -d $fw ]] || exit_with_error 'Missing D3588 SDIO firmware directory' "$fw"
	(cd "$src" && sha256sum -c SHA256SUMS) || exit_with_error 'Invalid D3588 Bluetooth patch pair'
	for name in fw_patch_u03.bin fw_patch_table_u03.bin; do
		[[ -s $fw/$name ]] || exit_with_error 'Missing vendor U03 firmware' "$name"
	done
	install -m0644 "$src/fw_patch_u03.bin" "$src/fw_patch_table_u03.bin" "$fw/" || exit_with_error 'Cannot install U03 patches'
	(cd "$fw" && sha256sum -c "$src/SHA256SUMS") || exit_with_error 'Installed U03 patch mismatch'
}
