function image_specific_armbian_env_ready__install_lz_dtb() {
	local dtb="rockchip/rk3588-lz-d3588.dtb"
	local source_dtb="${EXTENSION_DIR}/${dtb##*/}"
	local boot_dir="${SDCARD}/boot"
	local boot_env="${boot_dir}/armbianEnv.txt"

	[[ -s "${source_dtb}" ]] || exit_with_error "Custom DTB is missing or empty" "${source_dtb}"
	[[ -d "${boot_dir}/dtb/rockchip" ]] || exit_with_error "Rockchip DTB directory is missing" "${boot_dir}/dtb/rockchip"
	[[ -f "${boot_env}" ]] || exit_with_error "Armbian boot environment is missing" "${boot_env}"

	install -m 0644 -- "${source_dtb}" "${boot_dir}/dtb/${dtb}" || exit_with_error "Could not install custom DTB" "${dtb}"
	sed -i '/^fdtfile=/d' "${boot_env}" || exit_with_error "Could not update boot environment" "${boot_env}"
	printf 'fdtfile=%s\n' "${dtb}" >> "${boot_env}" || exit_with_error "Could not select custom DTB" "${boot_env}"
	display_alert "Selected custom boot DTB" "${dtb}" "info"
}
