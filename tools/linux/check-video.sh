#!/bin/bash
# Run as a user with video/media access. Does not install packages or change DT.
set -euo pipefail
cd "$(dirname "$0")"
case ${1:-} in
  R1|R2|A1) mode=$1;;
  *) echo 'Requires a recoverable lab card: R1 / R2 / A1';exit 2;;
esac
[[ ${2:-} == --isolated-lab ]] || { echo 'Refusing: no lab confirmation'; exit 2; }
root=$(findmnt -no SOURCE /)
[[ $root =~ ^/dev/mmcblk[0-9]+p[0-9]+$ ]] || { echo 'Need a separate SD card root'; exit 1; }
part=${root##*/}
[[ $(cat /sys/class/block/${part%p*}/device/type) == SD ]] || { echo 'Not SD'; exit 1; }
bash ../../dts/D3588-P21-offline/preflight.sh "$mode"
sha256sum -c SHA256SUMS
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
export GST_REGISTRY="$tmp/registry.bin"
irq(){ awk '/fdc40100.video-codec|fdc38100.video-codec|fdc70000.video-codec/ {n=0;for(i=2;i<=NF && $i~/^[0-9]+$/;i++) n+=$i;print $NF,n}' /proc/interrupts; }

while read -r f codec bytes digest; do
  if [[ $mode == A1 ]]; then
      [[ $codec == av1 ]] || continue
  elif [[ $codec == av1 ]]; then continue; fi
  echo "$f via v4l2sl${codec}dec"
  if ! gst-inspect-1.0 "v4l2sl${codec}dec" > /dev/null; then echo 'Hardware element unavailable';exit 1;fi
  irq
  if ! timeout -k 3 25 gst-launch-1.0 -q filesrc location="clips/$f.mp4" ! qtdemux ! "${codec}parse" ! "v4l2sl${codec}dec" ! videoconvert ! video/x-raw,format=I420 ! fdsink fd=1 | python3 -I -c 'import sys,hashlib
h=hashlib.md5();n=0
while b:=sys.stdin.buffer.read(1048576):h.update(b);n+=len(b)
print(n,h.hexdigest());sys.exit(not(n==int(sys.argv[1]) and h.hexdigest()==sys.argv[2]))' "$bytes" "$digest";then echo 'Decode or frame comparison failed';exit 1;fi
  irq
done <<'DATA'
libx264 h264 8294400 57cea72ac55adbeb2629a6129df95ba1
libx265 h265 8294400 9aeb29f5f2de1067a06cc548a4dc130c
libvpx-vp9 vp9 8294400 2927da3bee37670c454c64d14df0f64c
libx264-hd h264 186624000 60b9f95dd14149ef3c22e1669d5e8390
libx265-hd h265 186624000 bf30692c06c66c787ac504e044a1a119
libaom-av1 av1 8294400 8f98d9967cb79589af161df08ed4c403
DATA
echo "Check hardware IRQ increments above before accepting results."
