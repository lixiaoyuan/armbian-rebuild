#!/usr/bin/env bash
# Armbian uses the same arrays for the artifact hash (no checkout yet) and scripts/config.
function custom_kernel_config__d3588() {
	[[ ${BRANCH} == vendor && ${KERNEL_MAJOR_MINOR} == 6.1 ]] || exit_with_error 'D-3588 requires vendor 6.1' "${BRANCH} ${KERNEL_MAJOR_MINOR}"
	opts_n+=(MALI_MIDGARD MALI_VALHALL MALI_BIFROST MALI400)
	opts_m+=(DRM_PANTHOR)
	opts_y+=(ANDROID_BINDER_IPC ANDROID_BINDERFS NAMESPACES USER_NS PID_NS IPC_NS UTS_NS NET_NS CGROUPS MEMFD_CREATE)
	# Inherit the quoted six-device string from linux-rk35xx-vendor.config.
	# Armbian runs opts_val through a shell, stripping the quotes needed by Kconfig.
}

function d3588_validate_kernel() {
	local root=$1 release=$2 opt forbidden panthor
	local config="$root/boot/config-$release" modules="$root/lib/modules/$release"
	[[ $release =~ ^6\.1\.[0-9]+-vendor-rk35xx$ && -s $config && -d $modules ]] || exit_with_error 'Expected vendor 6.1 config and modules' "$release"
	if grep -E '^CONFIG_MALI(_MIDGARD|_VALHALL|_BIFROST|400)=[ym]$' "$config"; then
		exit_with_error 'Vendor MALI driver enabled' "$config"
	fi
	grep -Fxq 'CONFIG_DRM_PANTHOR=m' "$config" || exit_with_error 'Expected CONFIG_DRM_PANTHOR=m' "$config"
	for opt in ANDROID_BINDER_IPC ANDROID_BINDERFS NAMESPACES USER_NS PID_NS IPC_NS UTS_NS NET_NS CGROUPS MEMFD_CREATE \
		ROCKCHIP_MPP_SERVICE ROCKCHIP_MPP_RKVDEC2 ROCKCHIP_MULTI_RGA DMABUF_HEAPS_SYSTEM DMABUF_HEAPS_CMA; do
		grep -Fxq "CONFIG_${opt}=y" "$config" || exit_with_error "Expected CONFIG_${opt}=y" "$config"
	done
	for opt in BRIDGE VETH OVERLAY_FS RTC_DRV_HYM8563; do
		grep -Eq "^CONFIG_${opt}=[ym]$" "$config" || exit_with_error "Missing CONFIG_${opt}" "$config"
	done
	grep -Fxq 'CONFIG_ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder,anbox-binder,anbox-hwbinder,anbox-vndbinder"' "$config" ||
		exit_with_error 'Unexpected CONFIG_ANDROID_BINDER_DEVICES' "$config"
	panthor=$(find "$modules" -name 'panthor.ko*' -print -quit)
	[[ -s $panthor ]] || exit_with_error 'Missing panthor.ko' "$modules"
	forbidden=$(find "$modules" \( -iname '*kbase*.ko*' -o -iname 'mali*.ko*' ! -iname 'mali-dp.ko*' ! -iname 'mali_dp.ko*' \) -print -quit)
	[[ -z $forbidden ]] || exit_with_error 'Vendor Mali module' "$forbidden"
}

# Inspect the actual post-olddefconfig payload and keep its source revision across cache hits.
function post_kernel_deb_callback__d3588() {
	[[ ${artifact_deb_id} == linux-image ]] || return 0
	# arch/arm64/boot/install.sh can omit the config if the host lacks installkernel(8).
	local config="$package_directory/boot/config-$kernel_version_family"
	if [[ ! -e $config ]]; then
		install -m0644 "$kernel_work_dir/.config" "$config" || exit_with_error 'Cannot stage final kernel config'
	fi
	d3588_validate_kernel "$package_directory" "$kernel_version_family"
	[[ ${KERNEL_GIT_SHA1:-} =~ ^[[:xdigit:]]{40}$ ]] || exit_with_error 'Missing kernel source revision'
	printf '%s\n' "$KERNEL_GIT_SHA1" > "$package_directory/boot/d3588-kernel-commit"
	display_alert 'D-3588 kernel commit' "$KERNEL_GIT_SHA1" info
}

# IMAGE_INSTALLED_KERNEL_VERSION is only the upstream version, not the full module ABI.
function d3588_kernel_release() {
	local -a versions=("$1"/lib/modules/*)
	[[ ${#versions[@]} == 1 && -d ${versions[0]} && ${versions[0]##*/} =~ ^6\.1\.[0-9]+-vendor-rk35xx$ ]] ||
		exit_with_error 'Expected exactly one vendor 6.1 kernel' "${versions[*]}"
	printf '%s\n' "${versions[0]##*/}"
}

# Block vendor userspace before the graphics and ATV installers invoke apt.
function pre_install_kernel_debs__d3588() {
	mkdir -p "$SDCARD/etc/apt/preferences.d"
	cat > "$SDCARD/etc/apt/preferences.d/d3588-no-libmali" <<'EOF'
Package: *libmali*:any
Pin: version *
Pin-Priority: -1
EOF
}

function pre_umount_final_image__d3588() {
	local release library commit expected installed
	local dtb=rockchip/rk3588-lz-d3588-bsp61.dtb env_file="$MOUNT/boot/armbianEnv.txt"
	[[ $(grep '^fdtfile=' "$env_file") == "fdtfile=$dtb" && $(grep '^serialcon=' "$env_file") == serialcon=ttyS2 ]] ||
		exit_with_error 'Unexpected fdtfile or serialcon in final image' "$env_file"
	expected=$(sha256sum < "$EXTENSION_DIR/${dtb##*/}") || exit_with_error 'Cannot hash source DTB'
	installed=$(sha256sum < "$MOUNT/boot/dtb/$dtb") || exit_with_error 'Cannot hash installed DTB'
	[[ $installed == "$expected" ]] || exit_with_error 'Installed DTB mismatch' "$dtb"
	release=$(d3588_kernel_release "$MOUNT") || exit_with_error 'Cannot determine image kernel'
	d3588_validate_kernel "$MOUNT" "$release"
	commit=$(cat "$MOUNT/boot/d3588-kernel-commit") || exit_with_error 'Missing D-3588 kernel provenance'
	[[ $commit =~ ^[[:xdigit:]]{40}$ ]] || exit_with_error 'Invalid kernel commit' "$commit"
	display_alert 'Installed D-3588 kernel' "$release $commit" info
	local fw="$MOUNT/lib/firmware/arm/mali/arch10.8/mali_csffw.bin"
	if [[ ! -s $fw ]]; then
		[[ -s $fw.zst ]] && grep -Fxq CONFIG_FW_LOADER_COMPRESS_ZSTD=y "$MOUNT/boot/config-$release" ||
			exit_with_error 'Missing Panthor G610 firmware' "$fw"
	fi
	# Read dpkg status directly. Include held packages, ignore removed packages with residual config.
	awk '/^Package: / {pkg=tolower($2)} /^Status: / && $4=="installed" && pkg ~ /libmali/ {print pkg; exit 1}' \
		"$MOUNT/var/lib/dpkg/status" || exit_with_error 'Cannot rule out installed libmali package'
	library=$(find "$MOUNT" -xdev -iname 'libmali*.so*' -print -quit) || exit_with_error 'Cannot scan image for libmali'
	[[ -z $library ]] || exit_with_error 'Forbidden libmali library' "$library"
}

# Override the Orange Pi board hook with the same name, retaining the family vendor source.
function post_family_config__orangepi5plus_use_mainline_uboot() {
	[[ $BRANCH == vendor && $BOOTSOURCE == https://github.com/radxa/u-boot.git && $BOOTBRANCH == branch:next-dev-v2024.10 ]] ||
		exit_with_error 'Expected Radxa vendor U-Boot' "$BRANCH $BOOTSOURCE $BOOTBRANCH"
	declare -g BOOTDIR='u-boot-rockchip64'
}

function post_config_uboot_target__configure_vendor_uboot_loader() {
	[[ -f .config ]] || exit_with_error 'U-Boot .config not found' "$PWD"
	grep -Eq '^VERSION[[:space:]]*=[[:space:]]*2017$' Makefile && grep -Eq '^PATCHLEVEL[[:space:]]*=[[:space:]]*09$' Makefile ||
		exit_with_error 'Expected U-Boot 2017.09' "$PWD"
	local setting key
	local -a settings=(
		'DEFAULT_DEVICE_TREE="rk3588-evb"' SARADC_ROCKCHIP_V2=y DM_KEY=y ADC_KEY=y
		USB_GADGET=y USB_GADGET_DOWNLOAD=y USB_DWC3=y USB_DWC3_GADGET=y USB_DWC3_GENERIC=y
		'USB_GADGET_MANUFACTURER="Rockchip"' USB_GADGET_VENDOR_NUM=0x2207 USB_GADGET_PRODUCT_NUM=0x350a CMD_ROCKUSB=y
	)
	for setting in SARADC_ROCKCHIP=n "${settings[@]}"; do
		key=CONFIG_${setting%%=*}
		sed -i -E "/^(${key}=|# ${key} is not set\$)/d" .config
		if [[ $setting == *=n ]]; then printf '# %s is not set\n' "$key"; else printf 'CONFIG_%s\n' "$setting"; fi >> .config
	done
	make olddefconfig || exit_with_error 'Failed to resolve U-Boot configuration'
	if grep -Eq '^CONFIG_SARADC_ROCKCHIP=[ym]$' .config; then exit_with_error 'Unexpected SARADC v1'; fi
	for setting in "${settings[@]}"; do
		grep -Fxq "CONFIG_$setting" .config || exit_with_error 'U-Boot option lost after olddefconfig' "$setting"
	done
}

function image_specific_armbian_env_ready__install_lz_dtb() {
	local dtb=rockchip/rk3588-lz-d3588-bsp61.dtb boot_dir="$SDCARD/boot"
	local source_dtb="$EXTENSION_DIR/${dtb##*/}" boot_env="$boot_dir/armbianEnv.txt"
	[[ -s $source_dtb && -d $boot_dir/dtb/rockchip && -f $boot_env ]] || exit_with_error 'Missing D-3588 BSP DTB or boot environment' "$source_dtb"
	install -m0644 -- "$source_dtb" "$boot_dir/dtb/$dtb" || exit_with_error 'Cannot install BSP DTB' "$dtb"
	sed -i -E '/^(fdtfile|serialcon)=/d' "$boot_env"
	printf 'fdtfile=%s\nserialcon=ttyS2\n' "$dtb" >> "$boot_env"
	display_alert 'Selected D-3588 BSP DTB' "$dtb" info

	local units="$SDCARD/etc/systemd/system"
	install -Dm0755 "$EXTENSION_DIR/rtc-hym8563-rebind.sh" "$SDCARD/usr/local/sbin/rtc-hym8563-rebind"
	mkdir -p "$units/multi-user.target.wants"
	cat > "$units/rtc-hym8563-rebind.service" <<'EOF'
[Unit]
Description=Bind D-3588 HYM8563 RTC on I2C6
After=systemd-modules-load.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/rtc-hym8563-rebind

[Install]
WantedBy=multi-user.target
EOF
	ln -sf ../rtc-hym8563-rebind.service "$units/multi-user.target.wants/rtc-hym8563-rebind.service"
}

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
	install -Dm0644 "$src/90-d3588-cmcc.hwdb" "$root/etc/udev/hwdb.d/90-d3588-cmcc.hwdb" || exit_with_error 'Cannot install CMCC key mapping'
	chroot_sdcard systemd-hwdb update || exit_with_error 'Cannot update D3588 hardware database'
}
