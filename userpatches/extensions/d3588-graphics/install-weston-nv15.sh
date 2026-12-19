#!/bin/bash
# 构建时在 Trixie ARM64 镜像内编译补丁版 Weston 14.0.2 到 /opt/weston-nv15，
# 供 d3588-weston 优先启用线性 NV15 直通扫描与 HDMI 10-bit 输出；
# 所有编译依赖仅解压到临时目录，不污染最终镜像的 APT 包列表。
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
[[ $(dpkg --print-architecture) == arm64 ]] || exit 1

patch_file=/usr/local/libexec/d3588-weston-14-nv15.patch
[[ -s $patch_file ]] || { echo "Missing Weston NV15 patch: $patch_file" >&2; exit 1; }

work=$(mktemp -d /tmp/d3588-weston-nv15.XXXXXX)
trap 'rm -rf -- "$work"' EXIT

mkdir -p "$work/packages" "$work/dev"
cd "$work"

# 拉取与 Debian 13 对应的 Weston 14.0.2 源码包。
weston_url='https://deb.debian.org/debian/pool/main/w/weston/weston_14.0.2.orig.tar.xz'
if command -v curl >/dev/null 2>&1; then
    curl -fsSL --retry 3 -o weston.tar.xz "$weston_url"
elif command -v wget >/dev/null 2>&1; then
    wget -q --tries=3 -O weston.tar.xz "$weston_url"
else
    python3 -c "import urllib.request; urllib.request.urlretrieve('$weston_url', 'weston.tar.xz')"
fi

tar -xf weston.tar.xz
patch -p1 -d weston-14.0.2 < "$patch_file"

cd "$work/packages"
apt-get -o Acquire::Retries=3 download \
    meson ninja-build pkgconf-bin libpkgconf3 \
    libpixman-1-dev libseat-dev libinput-dev libevdev-dev libudev-dev \
    libxkbcommon-dev libgbm-dev libegl-dev libgles-dev libgl-dev libglx-dev \
    libdisplay-info-dev libpng-dev zlib1g-dev libexpat1-dev libffi-dev \
    liblcms2-dev libsystemd-dev libcap-dev libpam0g-dev libliftoff-dev \
    libxcb1-dev libx11-dev x11proto-dev libxcursor-dev libxfixes-dev \
    libxext-dev libxrender-dev libdrm-dev libwayland-dev libwayland-bin \
    wayland-protocols libcairo2-dev libfontconfig-dev libfreetype-dev \
    libbrotli-dev libbz2-dev libxcb-render0-dev libxcb-shm0-dev libxau-dev \
    libxdmcp-dev libx11-xcb-dev libxdamage-dev libxcomposite-dev \
    libxcb-xfixes0-dev libxcb-shape0-dev libxcb-composite-dev libxcb-xkb-dev \
    libjpeg62-turbo-dev libwebp-dev libxcb-cursor-dev libxcb-util-dev \
    libxcb-image0-dev libxcb-render-util0-dev libdrm-tests
for p in *.deb; do
    dpkg-deb -x "$p" "$work/dev"
done

cd "$work"
D="$work/dev"
for f in "$D"/usr/lib/aarch64-linux-gnu/*.so; do
    if [[ -L $f && ! -e $f && -e "/usr/lib/aarch64-linux-gnu/$(readlink "$f")" ]]; then
        ln -sf "/usr/lib/aarch64-linux-gnu/$(readlink "$f")" "$f"
    fi
done
sed -i "s|^prefix=/usr$|prefix=$D/usr|" \
    "$D"/usr/lib/aarch64-linux-gnu/pkgconfig/*.pc \
    "$D"/usr/share/pkgconfig/*.pc

export PATH="$D/usr/bin:$PATH"
export PYTHONPATH="$D/usr/lib/python3/dist-packages"
export LD_LIBRARY_PATH="$D/usr/lib/aarch64-linux-gnu"
export PKG_CONFIG="$D/usr/bin/pkgconf"
export PKG_CONFIG_PATH="$D/usr/lib/aarch64-linux-gnu/pkgconfig:$D/usr/share/pkgconfig"
export CFLAGS="-I$D/usr/include -I$D/usr/include/aarch64-linux-gnu"
export LDFLAGS="-L$D/usr/lib/aarch64-linux-gnu"

meson setup weston-build weston-14.0.2 --prefix=/opt/weston-nv15 \
    -Dbackend-drm-screencast-vaapi=false -Dbackend-headless=false -Dbackend-pipewire=false \
    -Dbackend-rdp=false -Dscreenshare=false -Dbackend-vnc=false -Dbackend-wayland=false \
    -Dbackend-x11=false -Dxwayland=false -Dsystemd=false -Dremoting=false -Dpipewire=false \
    -Dshell-desktop=false -Dshell-fullscreen=false -Dshell-ivi=false -Dcolor-management-lcms=false \
    -Dimage-jpeg=false -Dimage-webp=false -Dtools=[] -Ddemo-clients=false -Dsimple-clients=[] \
    -Dwcap-decode=false -Dtests=false -Ddoc=false

ninja -C weston-build -j"$(nproc)"
rm -rf /opt/weston-nv15
meson install -C weston-build
install -Dm0755 "$D/usr/bin/modetest" /opt/weston-nv15/bin/modetest

test -x /opt/weston-nv15/bin/weston
test -x /opt/weston-nv15/bin/modetest
test -f /opt/weston-nv15/lib/aarch64-linux-gnu/libweston-14/drm-backend.so
test -f /opt/weston-nv15/lib/aarch64-linux-gnu/weston/kiosk-shell.so
