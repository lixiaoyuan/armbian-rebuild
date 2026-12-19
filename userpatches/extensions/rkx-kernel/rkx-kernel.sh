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

function pre_umount_final_image__rkx_kernel() {
	local release commit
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
}
