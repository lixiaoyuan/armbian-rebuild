# Server image only. Install after rootfs cache extraction, in the target chroot.
function post_install_kernel_debs__d3588_graphics() {
	[[ ${BOARD} == orangepi5-plus && ${RELEASE} == trixie && ${BUILD_DESKTOP:-no} != yes ]] || return 0
	local root="${SDCARD:?}" src="${EXTENSION_DIR:?}" installer=/usr/local/libexec/d3588-install-graphics
	[[ -n ${root//\//} && -f ${root}/etc/debian_version ]] || exit_with_error "Invalid graphics target rootfs" "${root}"
	display_alert "Installing D-3588 Mesa Backports and Weston kiosk" "${RELEASE}" "info"
	install -Dm0644 "${src}/install-graphics.sh" "${root}${installer}" || exit_with_error "Cannot stage graphics installer"
	chroot_sdcard /bin/bash "${installer}" || exit_with_error "D-3588 graphics installation failed"
	rm -f -- "${root}${installer}"
	install -Dm0644 "${src}/weston-waydroid.ini" "${root}/etc/xdg/weston/waydroid.ini" || exit_with_error "Cannot install Weston config"
	install -Dm0755 "${src}/d3588-weston" "${root}/usr/local/bin/d3588-weston" || exit_with_error "Cannot install Weston launcher"
}
