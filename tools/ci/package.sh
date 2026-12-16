#!/usr/bin/env bash
# 用法：package.sh <server|atv> <镜像目录> <尚不存在的输出目录>
# 校验通过后，脚本会把原镜像移到输出目录，重命名并生成 SHA-256 校验文件。
set -euo pipefail

# ${参数:?提示} 在参数缺失或为空时会报错退出。
variant=${1:?variant}
images=${2:?image dir}
out=${3:?new package dir}
case "$variant" in
    server) label=Server;;
    atv) label=ATV;;
    *) exit 2;;
esac

# 这些值会拼进产物名，先检查提交哈希是 40 位十六进制数，运行 ID 和尝试次数是纯数字。
[[ ${GITHUB_SHA:?} =~ ^[0-9a-f]{40}$ && ${GITHUB_RUN_ID:?} =~ ^[0-9]+$ && ${GITHUB_RUN_ATTEMPT:?} =~ ^[0-9]+$ ]]

# 只接受一个镜像。开启 nullglob 后，没匹配到文件时数组为空，避免把通配符本身算作一个文件。
shopt -s nullglob
files=("$images"/*.img.xz)
(( ${#files[@]} == 1 )) || { echo "Expected one .img.xz, found ${#files[@]}" >&2; exit 1; }
image=${files[0]}

# 镜像必须非空，且不能是符号链接。
[[ -s $image && ! -L $image ]]
# 上游把 BRANCH 单列，内核版本取自 linux-image 的 Source 字段。
pattern='(^|_)Orangepi5-plus_trixie_vendor_(6\.1\.[0-9]+)\.img\.xz$'
[[ ${image##*/} =~ $pattern ]] || { echo "Unexpected BSP image: $image" >&2; exit 1; }
version=${BASH_REMATCH[2]}
# 测试压缩包的完整性，不写出解压后的镜像。
xz -t -- "$image"

prefix="D3588-Trixie-${label}-$version"
# CI 产物名和标签用提交哈希前 8 位、运行 ID 和尝试次数，区分同一天的多次构建和重跑。
artifact="$prefix-${GITHUB_SHA:0:8}-${GITHUB_RUN_ID}.${GITHUB_RUN_ATTEMPT}"
# 镜像文件名只在前缀后加北京时间的日期，例如 D3588-Trixie-Server-6.1.172-20261215。
name="$prefix-$(TZ=Asia/Shanghai date +%Y%m%d)"
mkdir -- "$out"
mv -- "$image" "$out/$name.img.xz"

# 校验文件里也记录了文件名，所以改名后要重新生成并验证。
# 在子 Shell 中切到输出目录，让校验文件只记录新文件名，下载后可在同一目录直接校验。
(cd "$out" && sha256sum "$name.img.xz" > "$name.img.xz.sha256" && sha256sum -c "$name.img.xz.sha256")

# 后续工作流步骤读取的 name 是 CI 产物名，对应上面的 $artifact。
echo "name=$artifact" >>"${GITHUB_OUTPUT:?}"
