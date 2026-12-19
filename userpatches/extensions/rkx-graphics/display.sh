# Shared by the POSIX Weston launcher and the ATV service. The platform driver
# owns the DRM device. Card numbers and udev by-path links are not stable.
d3588_display() (
    drm=$1
    for render in "$drm"/renderD*; do
        grep -qsx DRIVER=panthor "$render/device/uevent" || continue
        for connector in HDMI-A-1 HDMI-A-2; do
            for output in "$drm"/card*-"$connector"; do
                card=${output%-HDMI-A-*}
                grep -qsx DRIVER=rockchip-drm "$card/device/uevent" || continue
                grep -qsx connected "$output/status" || continue
                printf '%s %s %s\n' "${card##*/}" "$connector" "${render##*/}"
                exit 0
            done
        done
    done
    exit 1
)
