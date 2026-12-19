#!/usr/bin/env bash
# Linux BSP only. Never installs tools, edits DT, mounts storage or changes permissions.
set -euo pipefail
cd "$(dirname "$0")"
source ./checks.sh
case ${1-} in mpp|rga|all) mode=$1;; *) echo 'Usage: bash check-video.sh mpp|rga|all --isolated-lab|--temporary-emmc' >&2; exit 2;; esac
[[ $# == 2 && ( $2 == --isolated-lab || $2 == --temporary-emmc ) ]] || { echo 'Refusing: select an explicit test mode' >&2; exit 2; }
(( EUID != 0 )) || { echo 'Run as an unprivileged user' >&2; exit 1; }
root=$(findmnt -no SOURCE /)
[[ $root =~ ^/dev/mmcblk[0-9]+p[0-9]+$ ]] || { echo 'Expected an MMC block partition as root'; exit 1; }
part=${root##*/}
medium=$(cat /sys/class/block/${part%p*}/device/type)
if [[ $2 == --temporary-emmc ]]; then
    export TMPDIR=/tmp
    echo 'Temporary eMMC test only. This does not qualify the SD image.'
fi
video_medium_ok "$2" "$medium" "$(findmnt -nro FSTYPE -T "${TMPDIR:-/tmp}")" || {
    echo 'Expected separate SD root, or explicit temporary eMMC mode with /tmp on tmpfs' >&2
    exit 1
}
bash ./preflight.sh bsp
sha256sum -c SHA256SUMS
unverified(){ echo "UNVERIFIED: $* (see docs/HARDWARE.md)" >&2; exit 3; }
ffmpeg=${FFMPEG:-ffmpeg}
if [[ -z ${FFMPEG:-} && -x /usr/lib/jellyfin-ffmpeg/ffmpeg ]]; then ffmpeg=/usr/lib/jellyfin-ffmpeg/ffmpeg; fi
for cmd in "$ffmpeg" python3 timeout; do command -v "$cmd" >/dev/null || unverified "missing $cmd"; done
for dev in /dev/dma_heap/system /dev/dma_heap/system-uncached; do
    [[ -r $dev && -w $dev ]] || unverified "no access to $dev"
done
run(){ timeout -k 3 25 "$ffmpeg" -nostdin -hide_banner -v error -xerror "$@"; }
irq(){ python3 -I media.py irq "$@" </proc/interrupts; }
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
if [[ $mode != rga ]]; then
    [[ -r /dev/mpp_service && -w /dev/mpp_service ]] || unverified 'no access to /dev/mpp_service'
    decoders=$(run -decoders) || unverified 'cannot list decoders'
    grep -wq h264_rkmpp <<<"$decoders" || unverified 'missing h264_rkmpp decoder'
    before=$(irq mpp)
    run -c:v h264_rkmpp -i clips/libx264.mp4 -map 0:v:0 -fps_mode passthrough \
        -pix_fmt yuv420p -f rawvideo "$tmp/mpp.yuv"
    irq mpp "$before"
    python3 -I media.py verify mpp <"$tmp/mpp.yuv"
fi
if [[ $mode != mpp ]]; then
    [[ -r /dev/rga && -w /dev/rga ]] || unverified 'no access to /dev/rga'
    filters=$(run -filters) || unverified 'cannot list filters'
    grep -wq scale_rkrga <<<"$filters" || unverified 'missing scale_rkrga filter'
    python3 -I media.py pattern >"$tmp/bars.nv12"
    before=$(irq rga)
    run -init_hw_device rkmpp=rk -filter_hw_device rk -f rawvideo -pix_fmt nv12 -s 640x360 \
        -i "$tmp/bars.nv12" -vf hwupload,scale_rkrga=w=320:h=180:format=nv12,hwdownload,format=nv12 \
        -frames:v 1 -f rawvideo "$tmp/rga.nv12"
    irq rga "$before"
    python3 -I media.py verify rga <"$tmp/rga.nv12"
fi
echo "PASS: Linux $mode workload, output and IRQ delta. Review kernel logs separately."
