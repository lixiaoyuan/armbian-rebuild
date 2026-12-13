function post_family_config__orangepi5plus_use_mainline_uboot() {
	display_alert "Keeping Rockchip/Radxa Vendor U-Boot 2017.09 for full RockUSB Loader support" "${BOARD} - ${BRANCH}" "info"
	declare -g BOOTDIR='u-boot-rockchip64'
	return 0
}

function post_config_uboot_target__configure_vendor_uboot_loader() {
	display_alert "Configuring Vendor U-Boot for Liontron D-3588 (rk3588-evb + RockUSB Loader)" "${BOARD}" "info"

	[[ -f .config ]] || exit_with_error "U-Boot .config not found" "$(pwd)"

	set_uboot_cfg() {
		local key="$1" line="$2"
		sed -i -E "/^(${key}=|# ${key} is not set\$)/d" .config
		printf '%s\n' "${line}" >> .config
	}

	# Use rk3588-evb DTB (same as liontron-d3588_defconfig):
	# - adc-keys on saradc ch1 mapped to KEY_VOLUMEUP (triggers native Rockchip Loader mode)
	# - usbdrd_dwc3_0 keeps dr_mode="otg" (rk3588-orangepi-5-plus.dts forces dr_mode="host")
	# - avoids Orange Pi 5 Plus GPIO conflicts (e.g. GPIO3_B7 is GMAC1 PHY reset on D-3588)
	set_uboot_cfg CONFIG_DEFAULT_DEVICE_TREE 'CONFIG_DEFAULT_DEVICE_TREE="rk3588-evb"'
	set_uboot_cfg CONFIG_SARADC_ROCKCHIP '# CONFIG_SARADC_ROCKCHIP is not set'
	set_uboot_cfg CONFIG_SARADC_ROCKCHIP_V2 'CONFIG_SARADC_ROCKCHIP_V2=y'
	set_uboot_cfg CONFIG_DM_KEY 'CONFIG_DM_KEY=y'
	set_uboot_cfg CONFIG_ADC_KEY 'CONFIG_ADC_KEY=y'
	set_uboot_cfg CONFIG_USB_GADGET 'CONFIG_USB_GADGET=y'
	set_uboot_cfg CONFIG_USB_GADGET_DOWNLOAD 'CONFIG_USB_GADGET_DOWNLOAD=y'
	set_uboot_cfg CONFIG_USB_DWC3 'CONFIG_USB_DWC3=y'
	set_uboot_cfg CONFIG_USB_DWC3_GADGET 'CONFIG_USB_DWC3_GADGET=y'
	set_uboot_cfg CONFIG_USB_DWC3_GENERIC 'CONFIG_USB_DWC3_GENERIC=y'
	set_uboot_cfg CONFIG_USB_GADGET_MANUFACTURER 'CONFIG_USB_GADGET_MANUFACTURER="Rockchip"'
	set_uboot_cfg CONFIG_USB_GADGET_VENDOR_NUM 'CONFIG_USB_GADGET_VENDOR_NUM=0x2207'
	set_uboot_cfg CONFIG_USB_GADGET_PRODUCT_NUM 'CONFIG_USB_GADGET_PRODUCT_NUM=0x350a'

	make olddefconfig || exit_with_error "Failed to update Vendor U-Boot .config with olddefconfig"
	grep -q '^CONFIG_DEFAULT_DEVICE_TREE="rk3588-evb"$' .config || exit_with_error "CONFIG_DEFAULT_DEVICE_TREE did not stick after olddefconfig"
}

function image_specific_armbian_env_ready__install_lz_dtb() {
	local dtb="rockchip/rk3588-lz-d3588-R1.dtb"
	# Only the disposable CI checkout receives a candidate selector.
	if [[ -f ${EXTENSION_DIR}/candidate.name ]]; then
		local candidate
		candidate=$(<"${EXTENSION_DIR}/candidate.name")
		case "$candidate" in
			rk3588-lz-d3588-R1.dtb|rk3588-lz-d3588-R2.dtb|rk3588-lz-d3588-A1.dtb)
				dtb="rockchip/$candidate" ;;
			*) exit_with_error 'Invalid D3588 candidate' "$candidate"; return 1 ;;
		esac
	fi
	local source_dtb="${EXTENSION_DIR}/${dtb##*/}"
	local boot_dir="${SDCARD}/boot"
	local boot_env="${boot_dir}/armbianEnv.txt"

	[[ -s "${source_dtb}" ]] || exit_with_error "Custom DTB is missing or empty" "${source_dtb}"
	[[ -d "${boot_dir}/dtb/rockchip" ]] || exit_with_error "Rockchip DTB directory is missing" "${boot_dir}/dtb/rockchip"
	[[ -f "${boot_env}" ]] || exit_with_error "Armbian boot environment is missing" "${boot_env}"

	install -m0644 "${EXTENSION_DIR}/rk3588-lz-d3588.dtb" "${boot_dir}/dtb/rockchip/rk3588-lz-d3588.dtb" || exit_with_error 'Cannot stage fallback DTB'
	install -m 0644 -- "${source_dtb}" "${boot_dir}/dtb/${dtb}" || exit_with_error "Could not install custom DTB" "${dtb}"
	sed -i '/^fdtfile=/d' "${boot_env}" || exit_with_error "Could not update boot environment" "${boot_env}"
	printf 'fdtfile=%s\n' "${dtb}" >> "${boot_env}" || exit_with_error "Could not select custom DTB" "${boot_env}"
	display_alert "Selected custom boot DTB" "${dtb}" "info"

	local rtc_svc="${SDCARD}/etc/systemd/system/rtc-hym8563-rebind.service"
	cat <<'EOF' > "${rtc_svc}"
[Unit]
Description=Ensure HYM8563 RTC on i2c-6@0x51 is bound
After=systemd-modules-load.service
ConditionPathExists=!/dev/rtc0

[Service]
Type=oneshot
ExecStart=/bin/sh -c "modprobe rtc-hym8563; echo 6-0051 > /sys/bus/i2c/drivers/rtc-hym8563/bind || true"

[Install]
WantedBy=multi-user.target
EOF
	mkdir -p "${SDCARD}/etc/systemd/system/multi-user.target.wants"
	ln -sf ../rtc-hym8563-rebind.service "${SDCARD}/etc/systemd/system/multi-user.target.wants/rtc-hym8563-rebind.service"
	display_alert "Installed HYM8563 RTC rebind service" "${BOARD}" "info"
}

function post_install_kernel_debs__zzz_patch_aic8800_sdio_clock() {
	local hdr
	hdr="$(find "${SDCARD}/usr/src" -maxdepth 8 -path "*/aic8800-sdio-*/SDIO/driver_fw/driver/aic8800/aic8800_bsp/aic_bsp_driver.h" 2>/dev/null | head -n 1)"
	if [[ -z "${hdr}" || ! -f "${hdr}" ]]; then
		exit_with_error "aic8800-sdio DKMS source not found in ${SDCARD}/usr/src" "${BOARD}"
	fi

	display_alert "Patching aic8800-sdio FEATURE_SDIO_CLOCK=25MHz and FEATURE_SDIO_PHASE=0" "${hdr}" "info"
	sed -i -E 's/^#define FEATURE_SDIO_CLOCK[[:space:]].*/#define FEATURE_SDIO_CLOCK 25000000/' "${hdr}"
	sed -i -E 's/^#define FEATURE_SDIO_PHASE[[:space:]].*/#define FEATURE_SDIO_PHASE 0/' "${hdr}"
	grep -q '^#define FEATURE_SDIO_CLOCK 25000000$' "${hdr}" || exit_with_error "Failed to patch FEATURE_SDIO_CLOCK in aic_bsp_driver.h" "${hdr}"
	grep -q '^#define FEATURE_SDIO_PHASE 0$' "${hdr}" || exit_with_error "Failed to patch FEATURE_SDIO_PHASE in aic_bsp_driver.h" "${hdr}"

	local pkg_dir dkms_ver kver
	pkg_dir="$(basename "$(echo "${hdr}" | sed 's|/SDIO/driver_fw/.*||')")"
	dkms_ver="${pkg_dir#aic8800-sdio-}"
	kver="$(basename "$(find "${SDCARD}/lib/modules" -mindepth 1 -maxdepth 1 -type d | head -n 1)")"

	[[ -n "${dkms_ver}" && -n "${kver}" ]] || exit_with_error "Could not determine aic8800-sdio dkms_ver (${dkms_ver}) or kver (${kver})"

	chroot_sdcard dkms remove "aic8800-sdio/${dkms_ver}" --all || true
	chroot_sdcard dkms install "aic8800-sdio/${dkms_ver}" -k "${kver}" || exit_with_error "Failed to rebuild aic8800-sdio DKMS" "${dkms_ver}"
	display_alert "Rebuilt aic8800-sdio DKMS for ${kver}" "25MHz / phase=0" "info"
}
