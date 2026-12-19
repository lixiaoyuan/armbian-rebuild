#!/usr/bin/env bash
# Exercise the extension at both kernel artifact and final filesystem boundaries.
set -euo pipefail
cd "$(dirname "$0")/../.."
for ext in rkx-kernel rkx-dtb rkx-graphics rkx-aic8800 rkx-uboot; do
    source "userpatches/extensions/$ext/$ext.sh"
done
check_image() {
    pre_umount_final_image__rkx_dtb
    pre_umount_final_image__rkx_kernel
    pre_umount_final_image__rkx_graphics
}
t=$(mktemp -d)
trap 'cd /; rm -rf -- "$t"' EXIT
cd "$t"
t=$PWD
exit_with_error() { echo "$*" >&2; exit 1; }
display_alert() { :; }
reject() {
    if ( "$@" ) >log 2>&1; then exit_with_error "Unexpected success: $*"; fi
    grep -Fq "$reason" log || { cat log >&2; exit 1; }
}
BOARD=orangepi5-plus BRANCH=vendor KERNEL_MAJOR_MINOR=6.1
# Armbian hashes these arrays before it checks out any kernel sources.
declare -a opts_n=() opts_y=() opts_m=()
declare -A opts_val=()
custom_kernel_config__d3588
[[ ! -f .config ]]
for driver in MALI_MIDGARD MALI_VALHALL MALI_BIFROST MALI400; do
    [[ " ${opts_n[*]} " == *" ${driver} "* ]]
done
[[ " ${opts_m[*]} " == *' DRM_PANTHOR '* ]]
# Armbian's --set-val command strips string quotes. Keep the vendor config intact.
[[ ! -v 'opts_val[ANDROID_BINDER_DEVICES]' ]] || exit_with_error 'Binder string must not use --set-val'
BRANCH=current reason=vendor reject custom_kernel_config__d3588
KERNEL_MAJOR_MINOR=6.12 reason=vendor reject custom_kernel_config__d3588

kernel_version_family=6.1.172-vendor-rk35xx
KERNEL_GIT_SHA1=0123456789abcdef0123456789abcdef01234567
artifact_deb_id=linux-image
package_directory=$t/image
MOUNT=$package_directory SDCARD=$package_directory
modules=$MOUNT/lib/modules/$kernel_version_family
config=$MOUNT/boot/config-$kernel_version_family
fw=$MOUNT/lib/firmware/arm/mali/arch10.8/mali_csffw.bin
mkdir -p "$MOUNT/boot" "$modules" "${fw%/*}" "$MOUNT/var/lib/dpkg" "$MOUNT/usr/lib"
printf 'CONFIG_%s=y\n' ANDROID_BINDER_IPC ANDROID_BINDERFS NAMESPACES USER_NS PID_NS IPC_NS UTS_NS NET_NS CGROUPS MEMFD_CREATE ROCKCHIP_MPP_SERVICE ROCKCHIP_MPP_RKVDEC2 ROCKCHIP_MULTI_RGA DMABUF_HEAPS_SYSTEM DMABUF_HEAPS_CMA RTC_DRV_HYM8563 > "$config"
printf 'CONFIG_%s=m\n' DRM_PANTHOR BRIDGE VETH OVERLAY_FS >> "$config"
printf '%s\n' 'CONFIG_ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder,anbox-binder,anbox-hwbinder,anbox-vndbinder"' >> "$config"
printf display > "$modules/mali-dp.ko.xz"
printf module > "$modules/panthor.ko.zst"
post_kernel_deb_callback__d3588
[[ $(cat "$MOUNT/boot/d3588-kernel-commit") == "$KERNEL_GIT_SHA1" ]]
cp "$config" valid
kernel_work_dir=$t
cp valid .config
rm "$config"
post_kernel_deb_callback__d3588
[[ $(<valid) == "$(<"$config")" ]]
for driver in MALI_MIDGARD MALI_VALHALL MALI_BIFROST MALI400; do
    echo "CONFIG_$driver=y" >> "$config"
    reason=MALI reject post_kernel_deb_callback__d3588
    cp valid "$config"
done
# olddefconfig falls back to these three names on malformed input.
sed 's/^CONFIG_ANDROID_BINDER_DEVICES=.*/CONFIG_ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"/' valid > "$config"
reason=ANDROID_BINDER_DEVICES reject post_kernel_deb_callback__d3588
for required in DRM_PANTHOR ANDROID_BINDERFS ANDROID_BINDER_DEVICES MEMFD_CREATE VETH ROCKCHIP_MPP_SERVICE; do
    sed "/^CONFIG_$required=/d" valid > "$config"
    reason=$required reject post_kernel_deb_callback__d3588
done
cp valid "$config"
printf 'Package: mesa-vulkan-drivers\nStatus: install ok installed\n' > "$MOUNT/var/lib/dpkg/status"
printf firmware > "$fw"
EXTENSION_DIR=$t/source
mkdir -p "$EXTENSION_DIR" "$MOUNT/boot/dtb/rockchip"
dtb=rockchip/rk3588-lz-d3588-bsp61.dtb
printf bsp61 > "$EXTENSION_DIR/${dtb##*/}"
cp "$EXTENSION_DIR/${dtb##*/}" "$MOUNT/boot/dtb/$dtb"
printf 'fdtfile=%s\nserialcon=ttyS2\n' "$dtb" > "$MOUNT/boot/armbianEnv.txt"
pre_install_kernel_debs__d3588
grep -Fxq 'Pin-Priority: -1' "$MOUNT/etc/apt/preferences.d/d3588-no-libmali"
check_image
printf stale > "$MOUNT/boot/dtb/$dtb"
reason=DTB reject check_image
cp "$EXTENSION_DIR/${dtb##*/}" "$MOUNT/boot/dtb/$dtb"
echo 'serialcon=ttyFIQ0' >> "$MOUNT/boot/armbianEnv.txt"
reason=serialcon reject check_image
sed -i '$d' "$MOUNT/boot/armbianEnv.txt"
rm "$fw"
reason=mali_csffw reject check_image
printf firmware > "$fw"
for file in "$modules/mali_kbase.ko.xz" "$modules/mali.ko" "$MOUNT/usr/lib/libMali.so.1"; do
    touch "$file"
    reason=${file##*/} reject check_image
    rm "$file"
done
printf '\nPackage: libmali-valhall-g610\nStatus: hold ok installed\n' >> "$MOUNT/var/lib/dpkg/status"
reason=libmali reject check_image
rm "$modules/panthor.ko.zst"
reason=panthor reject post_kernel_deb_callback__d3588

# The target ABI must determine both the DKMS build and the installed module checks.
mkdir -p "$modules/updates/dkms" "$MOUNT/usr/src/linux-headers-$kernel_version_family"
header_dir=$MOUNT/usr/src/aic8800-sdio-1.2/SDIO/driver_fw/driver/aic8800/aic8800_bsp
mkdir -p "$header_dir"
hdr=$header_dir/aic_bsp_driver.h
printf '#define FEATURE_SDIO_CLOCK 50000000\n#define FEATURE_SDIO_CLOCK_V3 150000000\n#define FEATURE_SDIO_PHASE 2\n' > "$hdr"
reason=headers reject post_install_kernel_debs__zzz_patch_aic8800_sdio_clock
echo all: > "$MOUNT/usr/src/linux-headers-$kernel_version_family/Makefile"
chroot_sdcard() {
    case $* in
        'dkms remove aic8800-sdio/1.2 --all') rm -f "$modules"/updates/dkms/*.ko ;;
        "dkms install aic8800-sdio/1.2 -k $kernel_version_family")
            for name in bsp fdrv btlpm; do
                printf '%s SMP\n' "${abi:-$kernel_version_family}" > "$modules/updates/dkms/aic8800_${name}_sdio.ko"
            done ;;
        *) return 1 ;;
    esac
}
modinfo() { [[ $1 == -F && $2 == vermagic ]] && cat "$3"; }
post_install_kernel_debs__zzz_patch_aic8800_sdio_clock
grep -Fxq '#define FEATURE_SDIO_CLOCK 25000000' "$hdr"
grep -Fxq '#define FEATURE_SDIO_CLOCK_V3 25000000' "$hdr"
grep -Fxq '#define FEATURE_SDIO_PHASE 0' "$hdr"
abi=6.12.0 reason=ABI reject post_install_kernel_debs__zzz_patch_aic8800_sdio_clock
touch "$modules/aic8800_fdrv.ko.xz"
reason=conflicting reject post_install_kernel_debs__zzz_patch_aic8800_sdio_clock
mkdir "$MOUNT/lib/modules/6.12.0"
reason='one vendor' reject post_install_kernel_debs__zzz_patch_aic8800_sdio_clock

# The final U-Boot config must still carry every required option after Kconfig resolves it.
printf 'VERSION = 2017\nPATCHLEVEL = 09\n' > Makefile
touch .config
make() { [[ $1 == olddefconfig ]]; }
post_config_uboot_target__configure_vendor_uboot_loader
grep -Fxq 'CONFIG_USB_GADGET_PRODUCT_NUM=0x350a' .config
make() { sed -i '/^CONFIG_ADC_KEY=/d' .config; }
reason=ADC_KEY reject post_config_uboot_target__configure_vendor_uboot_loader
