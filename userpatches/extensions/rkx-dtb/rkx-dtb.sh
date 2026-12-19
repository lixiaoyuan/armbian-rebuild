#!/usr/bin/env bash
function image_specific_armbian_env_ready__install_lz_dtb() {
	local dtb=rockchip/rk3588-lz-d3588-bsp61.dtb boot_dir="$SDCARD/boot"
	local source_dtb="$EXTENSION_DIR/${dtb##*/}" boot_env="$boot_dir/armbianEnv.txt"
	[[ -s $source_dtb && -d $boot_dir/dtb/rockchip && -f $boot_env ]] || exit_with_error 'Missing D-3588 BSP DTB or boot environment' "$source_dtb"
	install -m0644 -- "$source_dtb" "$boot_dir/dtb/$dtb" || exit_with_error 'Cannot install BSP DTB' "$dtb"
	sed -i -E '/^(fdtfile|serialcon)=/d' "$boot_env"
	printf 'fdtfile=%s\nserialcon=ttyS2\n' "$dtb" >> "$boot_env"
	display_alert 'Selected D-3588 BSP DTB' "$dtb" info
}

function pre_umount_final_image__rkx_dtb() {
	local expected installed
	local dtb=rockchip/rk3588-lz-d3588-bsp61.dtb env_file="$MOUNT/boot/armbianEnv.txt"
	[[ $(grep '^fdtfile=' "$env_file") == "fdtfile=$dtb" && $(grep '^serialcon=' "$env_file") == serialcon=ttyS2 ]] ||
		exit_with_error 'Unexpected fdtfile or serialcon in final image' "$env_file"
	expected=$(sha256sum < "$EXTENSION_DIR/${dtb##*/}") || exit_with_error 'Cannot hash source DTB'
	installed=$(sha256sum < "$MOUNT/boot/dtb/$dtb") || exit_with_error 'Cannot hash installed DTB'
	[[ $installed == "$expected" ]] || exit_with_error 'Installed DTB mismatch' "$dtb"
}
