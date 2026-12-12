function post_config_uboot_target__enable_rockusb_and_ums() {
	display_alert "Enabling U-Boot rockusb and UMS support" "${BOARD}" "info"

	[[ -x ./scripts/config ]] || exit_with_error "U-Boot scripts/config not found" "$(pwd)"

	./scripts/config \
		--enable CONFIG_ADC \
		--enable CONFIG_SARADC_ROCKCHIP \
		--enable CONFIG_USB_GADGET \
		--enable CONFIG_USB_GADGET_DOWNLOAD \
		--enable CONFIG_USB_DWC3 \
		--enable CONFIG_USB_DWC3_GENERIC \
		--enable CONFIG_USB_FUNCTION_ROCKUSB \
		--enable CONFIG_CMD_ROCKUSB \
		--enable CONFIG_CMD_USB_MASS_STORAGE \
		--set-val CONFIG_USB_GADGET_VENDOR_NUM 0x2207 \
		--set-val CONFIG_USB_GADGET_PRODUCT_NUM 0x350a \
		--set-str CONFIG_USB_GADGET_MANUFACTURER "Rockchip" \
		--set-val CONFIG_FASTBOOT_BUF_ADDR 0x0c000000 \
		--set-val CONFIG_FASTBOOT_BUF_SIZE 0x04000000

	make olddefconfig || exit_with_error "Failed to update U-Boot .config with olddefconfig"
}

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

	local rtc_svc="${SDCARD}/etc/systemd/system/rtc-hym8563-rebind.service"
	cat <<-'EOF' > "${rtc_svc}"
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
