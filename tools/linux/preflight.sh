#!/bin/bash
# Read-only. Checks an already booted tree. No video device is opened.
set -eu
mode=${1:-base}
case $mode in base|R1|R2|A1) ;; *) echo 'Usage: bash preflight.sh base|R1|R2|A1'; exit 2;; esac
root=/sys/firmware/devicetree/base
fail=0
bad(){ echo "FAIL: $*";fail=1; }
checkpair(){
 local device=$1 mmu=$2
 if [[ ! -s $root/$device/iommus || ! -s $root/$mmu/phandle ]] || ! cmp -s "$root/$device/iommus" "$root/$mmu/phandle";then bad "$device -> $mmu"; fi
}
echo "mode=$mode kernel=$(uname -r) model=$(tr -d '\0' <"$root/model")"
[[ $(uname -r) == 6.18.67-current-rockchip64 ]] || bad 'unexpected kernel'
grep -aq 'liontron,rk3588-d3588' "$root/compatible" || bad 'wrong board'
[[ -z $(ls -A /sys/kernel/config/device-tree/overlays 2>/dev/null) ]] || bad 'runtime overlay present'
for v in /sys/class/video4linux/video*/name;do echo "${v%/name}: $(cat "$v")";done
for c in 38 40; do
 n=video-codec@fdc${c}000; m=iommu@fdc${c}700
 if [[ $mode == R* ]]; then
  checkpair "$n" "$m"
  [[ -L /sys/bus/platform/devices/fdc${c}700.iommu/driver ]] || bad "$m not bound"
  if [[ $mode == R2 ]]; then
   pool=0; if [[ $c == 40 ]];then pool=78000;fi
   cmp -s "$root/$n/sram" "$root/sram@ff001000/codec-sram@$pool/phandle" || bad 'wrong SRAM pool'
  elif [[ -e $root/$n/sram ]];then bad 'unexpected SRAM';fi
 elif [[ -e $root/$n || -e $root/$m ]];then bad "unexpected $n or $m";fi
done
if [[ $mode == R* ]];then grep -qx rkvdec /sys/class/video4linux/video*/name || bad 'rkvdec absent';fi
if [[ $mode == A1 ]];then
 checkpair video-codec@fdc70000 iommu@fdca0000
 [[ -L /sys/bus/platform/devices/fdca0000.iommu/driver ]] || bad 'AV1 IOMMU not bound'
 [[ -L /sys/bus/platform/devices/fdc70000.video-codec/iommu_group ]] || bad 'AV1 outside IOMMU group'
elif [[ -e $root/video-codec@fdc70000/iommus || -e $root/iommu@fdca0000 ]]; then bad 'unexpected AV1 changes';fi
grep -E 'fdc(38100|40100|70000).video-codec' /proc/interrupts || :
if systemctl is-active --quiet d3588-atv || systemctl is-active --quiet waydroid-container;then bad 'TV active: not an isolated baseline';fi
if [[ $fail == 0 ]];then echo 'PASS: structure only; no decoding or stability test.';fi
exit "$fail"
