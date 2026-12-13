# Optional extension. Do not initialize Android during cross-build.
function post_install_kernel_debs__zz_d3588_atv() {
    local root="${SDCARD:?}" src="${EXTENSION_DIR:?}" lib=/usr/local/lib/d3588-atv f
    [[ ${BOARD} == orangepi5-plus && ${RELEASE} == trixie && ${BUILD_DESKTOP:-no} != yes && -n ${root//\//} && -f ${root}/etc/debian_version ]] || exit_with_error 'Invalid D3588 ATV target'
    for f in manifest.json media_codecs.xml import.py install-atv.sh; do
        install -Dm0644 "$src/$f" "$root$lib/$f" || exit_with_error 'Cannot stage ATV file' "$f"
    done
    install -Dm0755 "$src/atv" "$root/usr/local/bin/atv" || exit_with_error 'Cannot install atv'
    install -Dm0644 "$src/d3588-atv.service" "$root/etc/systemd/system/d3588-atv.service" || exit_with_error 'Cannot install ATV service'
    chroot_sdcard /bin/bash "$lib/install-atv.sh" || exit_with_error 'ATV dependencies failed'
    rm -f -- "$root$lib/install-atv.sh"
}
