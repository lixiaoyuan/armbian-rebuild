#!/usr/bin/env bash
# 构建时只安装 ATV 工具和依赖，Android 镜像由用户在板上导入。
function post_install_kernel_debs__zz_d3588_atv() {
    local root="${SDCARD:?}" src="${EXTENSION_DIR:?}" lib=/usr/local/lib/d3588-atv f
    [[ ${BOARD} == orangepi5-plus && ${RELEASE} == trixie && ${BUILD_DESKTOP:-no} != yes &&
        -n ${root//\//} && -f ${root}/etc/debian_version ]] || exit_with_error 'Invalid D3588 ATV target'

    (cd "$src" && sha256sum -c vendor-nv15-overlay.tgz.sha256) || exit_with_error 'Invalid ATV overlay'
    (cd "$src/apks" && sha256sum -c SHA256SUMS) || exit_with_error 'Invalid ATV APKs'
    for f in apks/aerial-standard.apk apks/dangbei.apk adb.sh apps.sh splash.py startup.sh hdmi-sink.awk manifest.json media_codecs.xml vendor-nv15-overlay.tgz import.py install-atv.sh; do
        install -Dm0644 "$src/$f" "$root$lib/$f" || exit_with_error 'Cannot stage ATV file' "$f"
    done
    install -Dm0755 "$src/atv" "$root/usr/local/bin/atv" || exit_with_error 'Cannot install atv'
    install -Dm0644 "$src/d3588-atv.service" "$root/etc/systemd/system/d3588-atv.service" || exit_with_error 'Cannot install ATV service'

    install -Dm0644 "$src/d3588-adb.service" "$root/etc/systemd/system/d3588-adb.service" || exit_with_error 'Cannot install ADB service'

    # 安装脚本只在目标根文件系统中运行，完成后从镜像移除。
    chroot_sdcard /bin/bash "$lib/install-atv.sh" || exit_with_error 'ATV dependencies failed'
    rm -f -- "$root$lib/install-atv.sh"
}
