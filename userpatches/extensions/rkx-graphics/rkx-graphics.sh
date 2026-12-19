#!/usr/bin/env bash
# Block vendor userspace before the graphics and ATV installers invoke apt.
function pre_install_kernel_debs__d3588() {
	mkdir -p "$SDCARD/etc/apt/preferences.d"
	cat > "$SDCARD/etc/apt/preferences.d/d3588-no-libmali" <<'EOF'
Package: *libmali*:any
Pin: version *
Pin-Priority: -1
EOF
}

# Server 和 ATV 共用图形环境。根文件系统缓存解包后，在目标系统中安装。
function post_install_kernel_debs__d3588_graphics() {
	[[ ${BOARD} == orangepi5-plus && ${RELEASE} == trixie && ${BUILD_DESKTOP:-no} != yes ]] || return 0

	local root="${SDCARD:?}" src="${EXTENSION_DIR:?}" installer=/usr/local/libexec/d3588-install-graphics
	[[ -n ${root//\//} && -f ${root}/etc/debian_version ]] || exit_with_error "Invalid graphics target rootfs" "${root}"

	display_alert "Installing offline Weston NV15 runtime" "${RELEASE}" "info"
	"${PYTHON:-python3}" -I "${src}/install-weston-nv15.py" "${root}" || exit_with_error "Missing or invalid weston-nv15-arm64.tgz or .sha256 in ${src}. Run make -C packages release-linux"

	display_alert "Installing D-3588 Mesa Backports and Weston kiosk" "${RELEASE}" "info"
	install -Dm0644 "${src}/install-graphics.sh" "${root}${installer}" || exit_with_error "Cannot stage graphics installer"
	chroot_sdcard /bin/bash "${installer}" || exit_with_error "D-3588 graphics installation failed"
	rm -f -- "${root}${installer}"

	# 只部署配置和启动器，是否启动 Weston 由用户或 ATV 服务决定。
	install -Dm0644 "${src}/weston-waydroid.ini" "${root}/etc/xdg/weston/waydroid.ini" || exit_with_error "Cannot install Weston config"
	install -Dm0644 "${src}/display.sh" "${root}/usr/local/lib/d3588-graphics/display.sh" || exit_with_error "Cannot install DRM selector"
	install -Dm0755 "${src}/d3588-weston" "${root}/usr/local/bin/d3588-weston" || exit_with_error "Cannot install Weston launcher"
}

function pre_umount_final_image__rkx_graphics() {
	local library
	# Read dpkg status directly. Include held packages, ignore removed packages with residual config.
	awk '/^Package: / {pkg=tolower($2)} /^Status: / && $4=="installed" && pkg ~ /libmali/ {print pkg; exit 1}' \
		"$MOUNT/var/lib/dpkg/status" || exit_with_error 'Cannot rule out installed libmali package'
	library=$(find "$MOUNT" -xdev -iname 'libmali*.so*' -print -quit) || exit_with_error 'Cannot scan image for libmali'
	[[ -z $library ]] || exit_with_error 'Forbidden libmali library' "$library"
}
