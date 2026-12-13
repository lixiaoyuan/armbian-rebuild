function post_config_uboot_target__enable_rockusb_and_ums() {
	display_alert "Enabling U-Boot rockusb, UMS, and ADC key auto-loader" "${BOARD}" "info"

	[[ -x ./scripts/config ]] || exit_with_error "U-Boot scripts/config not found" "$(pwd)"

	./scripts/config \
		--enable CONFIG_BOARD_LATE_INIT \
		--set-val CONFIG_ROCKCHIP_BOOT_MODE_REG 0xfd588080 \
		--enable CONFIG_ADC \
		--enable CONFIG_SARADC_ROCKCHIP \
		--enable CONFIG_CMD_ADC \
		--enable CONFIG_USB_GADGET \
		--enable CONFIG_USB_GADGET_DOWNLOAD \
		--enable CONFIG_USB_DWC3 \
		--enable CONFIG_USB_DWC3_GADGET \
		--enable CONFIG_USB_DWC3_GENERIC \
		--enable CONFIG_PHY_ROCKCHIP_INNO_USB2 \
		--enable CONFIG_PHY_ROCKCHIP_USBDP \
		--enable CONFIG_USB_FUNCTION_ROCKUSB \
		--enable CONFIG_CMD_ROCKUSB \
		--enable CONFIG_CMD_USB_MASS_STORAGE \
		--set-val CONFIG_USB_GADGET_VENDOR_NUM 0x2207 \
		--set-val CONFIG_USB_GADGET_PRODUCT_NUM 0x350a \
		--set-str CONFIG_USB_GADGET_MANUFACTURER "Rockchip" \
		--set-val CONFIG_FASTBOOT_BUF_ADDR 0x0c000000 \
		--set-val CONFIG_FASTBOOT_BUF_SIZE 0x04000000

	make olddefconfig || exit_with_error "Failed to update U-Boot .config with olddefconfig"

	# Ensure SARADC is enabled in Orange Pi 5 Plus U-Boot DTB (Liontron D-3588 key is on saradc ch1)
	local uboot_dtsi="arch/arm/dts/rk3588-orangepi-5-plus-u-boot.dtsi"
	if [[ -f "${uboot_dtsi}" ]] && ! grep -q "custom-lz-d3588-saradc" "${uboot_dtsi}"; then
		cat <<'EOF' >> "${uboot_dtsi}"

/* custom-lz-d3588-saradc: enable SARADC (ch1 key) with fixed 1.8V vref (no PMIC in U-Boot) and USB0 peripheral mode */
/ {
	vcc_1v8_saradc_uboot: regulator-vcc-1v8-saradc-uboot {
		compatible = "regulator-fixed";
		regulator-name = "vcc_1v8_saradc_uboot";
		regulator-min-microvolt = <1800000>;
		regulator-max-microvolt = <1800000>;
		regulator-always-on;
		regulator-boot-on;
		bootph-all;
	};
};

&saradc {
	bootph-all;
	vref-supply = <&vcc_1v8_saradc_uboot>;
	status = "okay";
};

&usb_host0_xhci {
	dr_mode = "peripheral";
	phys = <&u2phy0_otg>;
	phy-names = "usb2-phy";
	maximum-speed = "high-speed";
	snps,dis_u2_susphy_quirk;
	snps,dis_u3_susphy_quirk;
	/delete-property/ usb-role-switch;
	status = "okay";
};

&u2phy0_otg {
	/delete-property/ phy-supply;
	status = "okay";
};
EOF
		display_alert "Enabled &saradc in U-Boot DTSI" "${uboot_dtsi}" "info"
	fi

	# Patch arch/arm/mach-rockchip/boot_mode.c so holding the ADC ch1 key enters
	# RockUSB Loader mode ("rockusb 0 mmc 0") with automatic MaskROM fallback.
	local boot_mode_c="arch/arm/mach-rockchip/boot_mode.c"
	if [[ -f "${boot_mode_c}" ]] && ! grep -q "custom-lz-d3588-loader" "${boot_mode_c}"; then
		python3 - "${boot_mode_c}" <<'PYEOF' || exit_with_error "Failed to patch U-Boot boot_mode.c" "${boot_mode_c}"
import re, sys

path = sys.argv[1]
s = open(path, "r").read()

if "#include <command.h>" not in s:
    s = "#include <command.h>\n" + s

new_key_fn = '''/* custom-lz-d3588-loader */
__weak int rockchip_dnl_key_pressed(void)
{
#if IS_ENABLED(CONFIG_ADC)
	unsigned int val = 0;
	const char * const adc_names[] = { "adc@fec10000", "saradc@fec10000", "saradc" };
	int i, ret = -1;

	for (i = 0; i < ARRAY_SIZE(adc_names); i++) {
		ret = adc_channel_single_shot(adc_names[i], 1, &val);
		if (!ret)
			break;
	}
	if (ret) {
		printf("%s: adc_channel_single_shot(ch1) failed (%d)\\n", __func__, ret);
		return false;
	}
	/* RK3588 SARADC is 12-bit (0..4095); pressed key is < 150 (~65mV) */
	return (val <= 150);
#else
	return false;
#endif
}'''

new_chk_fn = '''void rockchip_dnl_mode_check(void)
{
	if (rockchip_dnl_key_pressed()) {
		printf("download key pressed, entering rockusb loader mode...\\n");
#if IS_ENABLED(CONFIG_CMD_ROCKUSB)
		run_command("rockusb 0 mmc 0", 0);
		printf("rockusb exited, falling back to bootrom maskrom mode...\\n");
#endif
		set_back_to_bootrom_dnl_flag();
		do_reset(NULL, 0, 0, NULL);
	}
}'''

s_new, n1 = re.subn(
    r"__weak\s+int\s+rockchip_dnl_key_pressed\s*\(\s*void\s*\)\s*\{.*?\n\}",
    lambda _m: new_key_fn,
    s,
    count=1,
    flags=re.S,
)
s_new, n2 = re.subn(
    r"void\s+rockchip_dnl_mode_check\s*\(\s*void\s*\)\s*\{.*?\n\}",
    lambda _m: new_chk_fn,
    s_new,
    count=1,
    flags=re.S,
)
if n1 != 1 or n2 != 1:
    sys.stderr.write(f"Unexpected match count: key={n1}, chk={n2}\n")
    sys.exit(1)

open(path, "w").write(s_new)
PYEOF
		display_alert "Patched U-Boot boot_mode.c for ADC ch1 auto-loader" "${boot_mode_c}" "info"
	fi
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
	hdr="$(find "${SDCARD}/usr/src" -maxdepth 6 -path "*/aic8800-sdio-*/SDIO/driver_fw/driver/aic8800/aic8800_bsp/aic_bsp_driver.h" 2>/dev/null | head -n 1)"
	if [[ -z "${hdr}" || ! -f "${hdr}" ]]; then
		exit_with_error "aic8800-sdio DKMS source not found in ${SDCARD}/usr/src" "${BOARD}"
	fi

	display_alert "Patching aic8800-sdio FEATURE_SDIO_CLOCK=25MHz and FEATURE_SDIO_PHASE=0" "${hdr}" "info"
	sed -i 's/^#define FEATURE_SDIO_CLOCK .*/#define FEATURE_SDIO_CLOCK 25000000/' "${hdr}"
	sed -i 's/^#define FEATURE_SDIO_PHASE .*/#define FEATURE_SDIO_PHASE 0/' "${hdr}"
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

function post_customize_image__patch_aic8800_sdio_clock() {
	local hdr
	for hdr in "${SDCARD}"/usr/src/aic8800-sdio-*/SDIO/driver_fw/driver/aic8800/aic8800_bsp/aic_bsp_driver.h; do
		[[ -f "${hdr}" ]] || continue
		display_alert "Patching AIC8800 SDIO clock to 25MHz for RK3588 legacy 3.3V SDIO" "${hdr#${SDCARD}}" "info"
		sed -i 's/#define FEATURE_SDIO_CLOCK[[:space:]]*50000000/#define FEATURE_SDIO_CLOCK          25000000/' "${hdr}" || \
			exit_with_error "Failed to patch AIC8800 SDIO clock" "${hdr}"

		local src_dir="${hdr%/SDIO/driver_fw/driver/aic8800/aic8800_bsp/aic_bsp_driver.h}"
		local pkg_ver="${src_dir##*/aic8800-sdio-}"
		local kver
		kver="$(basename "${SDCARD}"/lib/modules/*-rockchip64 2>/dev/null | head -n 1)"
		if [[ -n "${kver}" && -n "${pkg_ver}" ]]; then
			chroot_sdcard dkms remove -m aic8800-sdio -v "${pkg_ver}" -k "${kver}" --all || true
			chroot_sdcard dkms build -m aic8800-sdio -v "${pkg_ver}" -k "${kver}" || \
				exit_with_error "Failed to rebuild aic8800-sdio DKMS at 25MHz" "${pkg_ver}"
			chroot_sdcard dkms install -m aic8800-sdio -v "${pkg_ver}" -k "${kver}" --force || \
				exit_with_error "Failed to install aic8800-sdio DKMS at 25MHz" "${pkg_ver}"
			display_alert "Rebuilt aic8800-sdio DKMS with 25MHz SDIO clock" "${pkg_ver} (${kver})" "info"
		fi
	done
}
