# Server 和 ATV 共用图形环境。根文件系统缓存解包后，在目标系统中安装。
function post_install_kernel_debs__d3588_graphics() {
	[[ ${BOARD} == orangepi5-plus && ${RELEASE} == trixie && ${BUILD_DESKTOP:-no} != yes ]] || return 0

	local root="${SDCARD:?}" src="${EXTENSION_DIR:?}" installer=/usr/local/libexec/d3588-install-graphics
	[[ -n ${root//\//} && -f ${root}/etc/debian_version ]] || exit_with_error "Invalid graphics target rootfs" "${root}"

	display_alert "Installing D-3588 Mesa Backports and Weston kiosk" "${RELEASE}" "info"
	install -Dm0644 "${src}/install-graphics.sh" "${root}${installer}" || exit_with_error "Cannot stage graphics installer"
	chroot_sdcard /bin/bash "${installer}" || exit_with_error "D-3588 graphics installation failed"
	rm -f -- "${root}${installer}"

	# 编译安装带线性 NV15 直通与 d3588_nv15_scanout_v1 能力的补丁版 Weston 到 /opt/weston-nv15。
	local weston_installer=/usr/local/libexec/d3588-install-weston-nv15
	local weston_patch=/usr/local/libexec/d3588-weston-14-nv15.patch
	display_alert "Building D-3588 Weston 14 NV15 scanout runtime" "${RELEASE}" "info"
	install -Dm0644 "${src}/weston-14-nv15.patch" "${root}${weston_patch}" || exit_with_error "Cannot stage Weston NV15 patch"
	install -Dm0644 "${src}/install-weston-nv15.sh" "${root}${weston_installer}" || exit_with_error "Cannot stage Weston NV15 installer"
	chroot_sdcard /bin/bash "${weston_installer}" || exit_with_error "D-3588 Weston NV15 build failed"
	rm -f -- "${root}${weston_installer}" "${root}${weston_patch}"

	# 只部署配置和启动器，是否启动 Weston 由用户或 ATV 服务决定。
	install -Dm0644 "${src}/weston-waydroid.ini" "${root}/etc/xdg/weston/waydroid.ini" || exit_with_error "Cannot install Weston config"
	install -Dm0644 "${src}/display.sh" "${root}/usr/local/lib/d3588-graphics/display.sh" || exit_with_error "Cannot install DRM selector"
	install -Dm0755 "${src}/d3588-weston" "${root}/usr/local/bin/d3588-weston" || exit_with_error "Cannot install Weston launcher"
}
