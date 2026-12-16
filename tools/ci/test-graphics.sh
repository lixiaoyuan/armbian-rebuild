#!/usr/bin/env bash
# No root or live DRM/PulseAudio session required.
set -euo pipefail
cd "$(dirname "$0")/../.."
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
src=userpatches/extensions/d3588-graphics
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
sink() { awk -v port="$1" -f userpatches/extensions/d3588-atv/hdmi-sink.awk; }
[[ $(sink 0 < "$t/sinks") == alsa_output.platform-hdmi0-sound.hdmi-stereo ]]
[[ $(sink 1 < "$t/sinks") == alsa_output.platform-sound.pro-output-0 ]]
if head -n4 "$t/sinks" | sink 1; then exit 1; fi
printf 'D3588 graphics selection OK\n'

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
EXTENSION_DIR=$src
. "$src/d3588-graphics.sh"
post_install_kernel_debs__d3588_graphics
[[ $(<"$src/display.sh") == "$(<"$SDCARD/usr/local/lib/d3588-graphics/display.sh")" ]]
sh -n "$SDCARD/usr/local/bin/d3588-weston"
sh -n "$SDCARD/usr/local/lib/d3588-graphics/display.sh"
EXTENSION_DIR=userpatches/extensions/d3588-atv
. "$EXTENSION_DIR/d3588-atv.sh"
post_install_kernel_debs__zz_d3588_atv
[[ $(<"$EXTENSION_DIR/hdmi-sink.awk") == "$(<"$SDCARD/usr/local/lib/d3588-atv/hdmi-sink.awk")" ]]
bash -n "$SDCARD/usr/local/bin/atv"
printf 'D3588 graphics staging OK\n'
