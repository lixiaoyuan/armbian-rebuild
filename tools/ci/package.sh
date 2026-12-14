#!/usr/bin/env bash
set -euo pipefail
variant=${1:?variant}
images=${2:?image dir}
out=${3:?new package dir}
case "$variant" in
    server) label=Server;;
    atv) label=ATV;;
    experimental-R1|experimental-R2|experimental-A1) label=Experimental-${variant#experimental-};;
    *) exit 2;;
esac
[[ ${GITHUB_SHA:?} =~ ^[0-9a-f]{40}$ && ${GITHUB_RUN_ID:?} =~ ^[0-9]+$ && ${GITHUB_RUN_ATTEMPT:?} =~ ^[0-9]+$ ]]
shopt -s nullglob
files=("$images"/*.img.xz)
(( ${#files[@]} == 1 )) || { echo "Expected one .img.xz, found ${#files[@]}" >&2; exit 1; }
image=${files[0]}
[[ -s $image && ! -L $image ]]
[[ ${image##*/} =~ _6\.18\.67([_-]|\.img\.xz$) ]] || { echo "Unexpected kernel in $image" >&2; exit 1; }
xz -t -- "$image"
prefix="D3588-Trixie-${label}-6.18.67"
# Keep the artifact/tag unique even when multiple builds share a date.
artifact="$prefix-${GITHUB_SHA:0:8}-${GITHUB_RUN_ID}.${GITHUB_RUN_ATTEMPT}"
name="$prefix-$(TZ=Asia/Shanghai date +%Y%m%d)"
mkdir -- "$out"
mv -- "$image" "$out/$name.img.xz"
# Never publish upstream checksums referring to an obsolete basename.
(cd "$out" && sha256sum "$name.img.xz" > "$name.img.xz.sha256" && sha256sum -c "$name.img.xz.sha256")
echo "name=$artifact" >>"${GITHUB_OUTPUT:?}"
