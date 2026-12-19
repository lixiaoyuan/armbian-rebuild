#!/usr/bin/env bash
# Run after ATV dependency installation and the AIC8800 firmware update.
function post_install_kernel_debs__zzzzz_rkx_remote() {
	local src="${EXTENSION_DIR:?}" root="${SDCARD:?}"
	[[ -n ${root//\//} && -d $root/etc ]] || exit_with_error 'Invalid remote target rootfs'
	install -Dm0644 "$src/90-d3588-cmcc.hwdb" "$root/etc/udev/hwdb.d/90-d3588-cmcc.hwdb" || exit_with_error 'Cannot install CMCC key mapping'
	chroot_sdcard systemd-hwdb update || exit_with_error 'Cannot update D3588 hardware database'

	# Only the ATV image ships the pairing client and its Python dependencies.
	[[ -f $root/etc/systemd/system/d3588-atv.service ]] || return 0
	install -Dm0644 "$src/pair.py" "$root/usr/local/lib/d3588-atv/pair.py" || exit_with_error 'Cannot install pairing client'
	install -Dm0644 "$src/d3588-remote-pair.service" "$root/etc/systemd/system/d3588-remote-pair.service" || exit_with_error 'Cannot install remote pairing service'
	chroot_sdcard systemctl --root=/ enable d3588-remote-pair.service || exit_with_error 'Cannot enable remote pairing'
}
