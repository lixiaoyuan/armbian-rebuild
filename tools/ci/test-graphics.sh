#!/usr/bin/env bash
# No root or live DRM/PulseAudio session required.
set -euo pipefail
cd "$(dirname "$0")/../.."
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
src=userpatches/extensions/rkx-graphics
mkdir -p "$t"/{card0,card3,renderD129}/device "$t"/{card0-HDMI-A-1,card3-HDMI-A-1,card3-HDMI-A-2}
echo DRIVER=simple-framebuffer > "$t/card0/device/uevent"
echo DRIVER=rockchip-drm > "$t/card3/device/uevent"
echo DRIVER=panthor > "$t/renderD129/device/uevent"
echo connected > "$t/card0-HDMI-A-1/status"
echo disconnected > "$t/card3-HDMI-A-1/status"
echo connected > "$t/card3-HDMI-A-2/status"
# A connected framebuffer and a disconnected first HDMI must both be skipped.
. "$src/display.sh"
[[ $(d3588_display "$t") == 'card3 HDMI-A-2 renderD129' ]]
echo connected > "$t/card3-HDMI-A-1/status"
[[ $(d3588_display "$t") == 'card3 HDMI-A-1 renderD129' ]]
echo disconnected > "$t/card3-HDMI-A-1/status"
echo disconnected > "$t/card3-HDMI-A-2/status"
if d3588_display "$t"; then exit 1; fi
echo connected > "$t/card3-HDMI-A-1/status"
echo DRIVER=mali > "$t/renderD129/device/uevent"
if d3588_display "$t"; then exit 1; fi

cat > "$t/sinks" <<'EOF'
Sink #1
    Name: alsa_output.platform-es8388.stereo-fallback
Sink #2
    Name: alsa_output.platform-hdmi0-sound.hdmi-stereo
Sink #3
    Name: alsa_output.platform-sound.pro-output-0
    Properties:
        alsa.card_name = "rockchip,hdmi1"
EOF
sink() { awk -v port="$1" -f userpatches/extensions/rkx-atv/hdmi-sink.awk; }
[[ $(sink 0 < "$t/sinks") == alsa_output.platform-hdmi0-sound.hdmi-stereo ]]
[[ $(sink 1 < "$t/sinks") == alsa_output.platform-sound.pro-output-0 ]]
if head -n4 "$t/sinks" | sink 1; then exit 1; fi
printf 'D3588 graphics selection OK\n'

# Both editions need BlueZ and rfkill for the board's AIC8800 service.
# Stop at the install call, before any target filesystem checks.
(
    dpkg() { echo arm64; }
    apt-cache() { echo 'trixie-backports/main'; }
    apt-get() {
        [[ $* == *' install '* ]] || return 0
        printf '%s\n' "$@" > "$t/packages"
        exit 0
    }
    source "$src/install-graphics.sh"
)
for pkg in bluez rfkill; do
    grep -Fxq "$pkg" "$t/packages" || { echo "Missing shared package: $pkg" >&2; exit 1; }
done

# Stage both hooks without running apt or accessing the host's rootfs.
SDCARD=$t/root
BOARD=orangepi5-plus
RELEASE=trixie
BUILD_DESKTOP=no
mkdir -p "$SDCARD/etc"
touch "$SDCARD/etc/debian_version"
display_alert() { :; }
exit_with_error() { echo "$*" >&2; exit 1; }
chroot_sdcard() { [[ $1 == /bin/bash && -s $SDCARD$2 ]]; }
EXTENSION_DIR=$t/graphics
mkdir -p "$EXTENSION_DIR"
cp "$src"/*.sh "$src"/*.ini "$src/d3588-weston" "$EXTENSION_DIR/"
cp "$src/install-weston-nv15.py" "$EXTENSION_DIR/"
. "$src/rkx-graphics.sh"
archive=$EXTENSION_DIR/weston-nv15-arm64.tgz
reject_weston() {
    if (post_install_kernel_debs__d3588_graphics) 2>"$t/error"; then
        echo "Invalid Weston package accepted: $1" >&2
        exit 1
    fi
    grep -qi weston "$t/error"
    [[ ! -e $SDCARD/opt/weston-nv15 ]]
}
reject_weston missing
prefix=opt/weston-nv15
lib=$prefix/lib/aarch64-linux-gnu
mkdir -p "$t/$prefix/bin" "$t/$lib"/{libweston-14,weston}
for exe in weston modetest; do install -m755 "$src/d3588-weston" "$t/$prefix/bin/$exe"; done
for so in libweston-14.so.0 libweston-14/{drm-backend,gl-renderer}.so weston/kiosk-shell.so; do
    echo fixture > "$t/$lib/$so"
done
pack_weston() {
    tar -C "$t" -czf - "$@" > "$archive"
    local digest
    digest=$(sha256sum < "$archive")
    printf '%s  %s\n' "${digest%% *}" "${archive##*/}" > "$archive.sha256"
}
pack_weston "$prefix/bin"
reject_weston incomplete
pack_weston "$prefix" sinks
reject_weston unexpected-path
[[ ! -e $SDCARD/sinks ]]
pack_weston "$prefix"
printf 'bad' >> "$archive"
reject_weston checksum
pack_weston "$prefix"
post_install_kernel_debs__d3588_graphics
[[ -x $SDCARD/$prefix/bin/weston && -s $SDCARD/$lib/weston/kiosk-shell.so ]]
[[ $(<"$src/display.sh") == "$(<"$SDCARD/usr/local/lib/d3588-graphics/display.sh")" ]]
sh -n "$SDCARD/usr/local/bin/d3588-weston"
sh -n "$SDCARD/usr/local/lib/d3588-graphics/display.sh"
bash -n packages/weston-nv15/build.sh
EXTENSION_DIR=userpatches/extensions/rkx-atv
. "$EXTENSION_DIR/rkx-atv.sh"
post_install_kernel_debs__zz_d3588_atv
[[ $(<"$EXTENSION_DIR/hdmi-sink.awk") == "$(<"$SDCARD/usr/local/lib/d3588-atv/hdmi-sink.awk")" ]]
[[ -s $SDCARD/usr/local/lib/d3588-atv/vendor-nv15-overlay.tgz ]]
bash -n "$SDCARD/usr/local/bin/atv"
cmp "$EXTENSION_DIR/adb.sh" "$SDCARD/usr/local/lib/d3588-atv/adb.sh"
cmp "$EXTENSION_DIR/d3588-adb.service" "$SDCARD/etc/systemd/system/d3588-adb.service"
printf 'D3588 graphics staging OK\n'

# Exercise the installed startup helpers without a live container.
work=$t/waydroid
mkdir -p "$work/lxc/waydroid"
printf '[waydroid]\narch = arm64\n[properties]\nkeep = yes\n' > "$work/waydroid.cfg"
refreshes=0
waydroid() {
    [[ $* == 'upgrade -o' ]] || return 1
    local node
    node=$(sed -n 's/^drm_device = //p' "$work/waydroid.cfg")
    printf 'gralloc.gbm.device=%s\n' "$node" > "$work/waydroid_base.prop"
    printf 'lxc.mount.entry = %s %s none bind,create=file,optional 0 0\n' "$node" "${node#/}" > "$work/lxc/waydroid/config_nodes"
    ((++refreshes))
}
. "$SDCARD/usr/local/lib/d3588-atv/startup.sh"
configure_gpu "$work" renderD129
configure_gpu "$work" renderD129
[[ $refreshes == 1 ]]
configure_gpu "$work" renderD128
[[ $refreshes == 2 && $(grep -c '^drm_device' "$work/waydroid.cfg") == 1 ]]
grep -Fxq 'drm_device = /dev/dri/renderD128' "$work/waydroid.cfg"
grep -Fxq 'keep = yes' "$work/waydroid.cfg"
: > "$work/lxc/waydroid/config_nodes"
configure_gpu "$work" renderD128
[[ $refreshes == 3 ]]
: > "$work/waydroid_base.prop"
waydroid() { :; }
if configure_gpu "$work" renderD128; then exit 1; fi

: > "$work/lxc/waydroid/config"
configure_mpp "$work"
configure_mpp "$work"
[[ $(grep -c '/dev/mpp_service' "$work/lxc/waydroid/config") == 1 ]]

# Simulate seconds without sleeping, including a slow successful first boot.
SECONDS=0
sleep() { SECONDS=$((SECONDS + 10)); }
android() { [[ $* == 'getprop sys.boot_completed' && $SECONDS -ge 250 ]] && echo 1; }
wait_for_android
android() { return 1; }
SECONDS=0
if wait_for_android; then exit 1; fi
(( SECONDS >= 300 && SECONDS < 310 ))
# A final probe at second 299 must not use the usual five-second timeout.
SECONDS=0
android() { (( SECONDS == 299 )) && echo "${query_timeout:-5}"; }
# Bound the fake clock even if the probe fails to use the remaining second.
sleep() { if (( SECONDS < 299 )); then SECONDS=299; else SECONDS=300; fi; }
wait_for_android
grep -Fxq 'TimeoutStartSec=420' "$SDCARD/etc/systemd/system/d3588-atv.service"
printf 'D3588 Waydroid GPU and boot deadline OK\n'
