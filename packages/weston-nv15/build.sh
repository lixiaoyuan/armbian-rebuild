#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
base=$PWD
archive=weston_14.0.2.orig.tar.xz
source_file=$base/downloads/$archive
# Debian weston_14.0.2-1.dsc, Checksums-Sha256
checksum=b47216b3530da76d02a3a1acbf1846a9cd41d24caa86448f9c46f78f20b6e0ac
verify() { printf '%s  %s\n' "$checksum" "$1" | sha256sum -c -; }

if [[ $1 == download ]]; then
    mkdir -p downloads
    if [[ -f $source_file ]] && verify "$source_file"; then exit 0; fi
    tmp=$(mktemp "$source_file.XXXXXX")
    trap 'rm -f -- "$tmp"' EXIT
    curl -fsSL --retry 3 "https://deb.debian.org/debian/pool/main/w/weston/$archive" -o "$tmp"
    verify "$tmp"
    mv -f "$tmp" "$source_file"
    exit 0
fi

native() (
    [[ -r /etc/os-release ]] || exit 1
    . /etc/os-release
    [[ $ID == debian && ${VERSION_ID:-} == 13 && $(dpkg --print-architecture) == arm64 ]]
)
mode=${WESTON_BUILDER:-auto}
if [[ $mode == auto ]]; then
    if native; then mode=native; else mode=docker; fi
fi
case $mode in
    docker) docker info >/dev/null ;;
    native)
        native || { echo 'Weston native builds require Debian 13 arm64' >&2; exit 1; }
        while read -r pkg; do
            [[ $(dpkg-query -W -f='${db:Status-Status}' "$pkg") == installed ]] || {
                echo "Missing $pkg (see packages/LINUX.md)" >&2; exit 1;
            }
        done < weston-nv15/dependencies.txt ;;
    *) echo 'WESTON_BUILDER must be auto, docker or native' >&2; exit 1 ;;
esac
if [[ $1 == doctor ]]; then
    command -v curl && command -v sha256sum || exit 1
    echo "Weston ARM64 builder: $mode"
    exit 0
fi
[[ $1 == build ]] || exit 2
# An unchanged source archive and build recipe can reuse the staged runtime.
stamp=$base/build/weston-inputs.sha256
inputs=$(sha256sum "downloads/$archive" weston-nv15/{Dockerfile,dependencies.txt,build.sh,patches/*.patch} | sha256sum)
if [[ -f $stamp && $(<"$stamp") == "$inputs" && -x dist/linux/opt/weston-nv15/bin/weston ]]; then
    echo 'Weston NV15 already built'
    exit 0
fi
if [[ $mode == docker ]]; then
    image=d3588-weston:14.0.2-trixie-arm64
    docker build --platform linux/arm64 -t "$image" weston-nv15
    exec docker run --rm --platform linux/arm64 --user "$(id -u):$(id -g)" \
        -e JOBS="${JOBS:-4}" -e HOME=/tmp -e WESTON_BUILDER=native -v "$base:/packages" "$image" bash weston-nv15/build.sh build
fi

verify "$source_file"
work=$base/build/weston-nv15
rm -rf -- "$work"
mkdir -p "$work"
cd "$work"
tar -xf "$source_file"
patch --batch --fuzz=0 -p1 -d weston-14.0.2 < "$base/weston-nv15/patches/weston-14-nv15.patch"
meson setup out weston-14.0.2 --libdir=lib/aarch64-linux-gnu --wrap-mode=nodownload --prefix=/opt/weston-nv15 \
    -Dbackend-drm-screencast-vaapi=false -Dbackend-headless=false -Dbackend-pipewire=false \
    -Dbackend-rdp=false -Dscreenshare=false -Dbackend-vnc=false -Dbackend-wayland=false \
    -Dbackend-x11=false -Dxwayland=false -Dsystemd=false -Dremoting=false -Dpipewire=false \
    -Dshell-desktop=false -Dshell-fullscreen=false -Dshell-ivi=false -Dcolor-management-lcms=false \
    -Dimage-jpeg=false -Dimage-webp=false -Dtools=[] -Ddemo-clients=false -Dsimple-clients=[] \
    -Dwcap-decode=false -Dtests=false -Ddoc=false
meson compile -C out -j "${JOBS:-4}"
meson install -C out --strip --destdir "$work/stage"
prefix=$work/stage/opt/weston-nv15
lib=$prefix/lib/aarch64-linux-gnu
install -m755 /usr/bin/modetest "$prefix/bin/"
rm -rf "$prefix/include" "$lib/pkgconfig" "$prefix/share/pkgconfig"
# Remove linker-only aliases, retaining runtime SONAME links.
find "$lib" -maxdepth 1 -type l -name '*.so' -delete
find "$lib/weston" -maxdepth 1 -type l -name 'libexec_weston.so' -delete
for module in libweston-14.so.0 libweston-14/drm-backend.so libweston-14/gl-renderer.so weston/kiosk-shell.so; do
    test -s "$lib/$module"
done
LD_LIBRARY_PATH="$lib:$lib/weston:$lib/libweston-14" "$prefix/bin/weston" --version
mkdir -p "$base/dist/linux/opt"
rm -rf -- "$base/dist/linux/opt/weston-nv15"
mv "$prefix" "$base/dist/linux/opt/"
printf '%s\n' "$inputs" > "$stamp"
