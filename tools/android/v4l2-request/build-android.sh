#!/usr/bin/env bash
# Cross-compile FFmpeg 7.0.3 + Kwiboo V4L2 Request (libudev-free) and the
# standalone v4l2req_decode verifier for Android ARM64 (API 34).
#
# Run on a Linux x86_64 host with git, curl/wget, unzip, make, pkg-config.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"

API_LEVEL="${API_LEVEL:-34}"
NDK_VERSION="${NDK_VERSION:-r27c}"
LIBDRM_VERSION="${LIBDRM_VERSION:-2.4.123}"
WORKDIR="${WORKDIR:-$REPO_ROOT/.build-android-v4l2req}"
OUTDIR="${OUTDIR:-$WORKDIR/dist}"
JOBS="${JOBS:-$(nproc)}"

FFMPEG_BASE_COMMIT="083443d67cb159ce469e5d902346b8d0c2cd1c93"   # n7.0
FFMPEG_TARGET_COMMIT="eaddd1d7140bab19e5a4403d3c0f61fe5f59cb75" # n7.0.3
KWIBOO_FORK_COMMIT="1a69a73323b92cc6de182900a6e1cb238e725c95"   # v4l2-request-n7.0

mkdir -p "$WORKDIR" "$OUTDIR/bin" "$OUTDIR/lib"

# 1. Locate or download Android NDK
if [[ -z "${ANDROID_NDK_HOME:-}" ]]; then
    if [[ -d "/opt/android-ndk-${NDK_VERSION}" ]]; then
        ANDROID_NDK_HOME="/opt/android-ndk-${NDK_VERSION}"
    elif [[ -d "$WORKDIR/android-ndk-${NDK_VERSION}" ]]; then
        ANDROID_NDK_HOME="$WORKDIR/android-ndk-${NDK_VERSION}"
    else
        NDK_ZIP="$WORKDIR/android-ndk-${NDK_VERSION}-linux.zip"
        NDK_URL="https://dl.google.com/android/repository/android-ndk-${NDK_VERSION}-linux.zip"
        echo "[1/6] Downloading Android NDK ${NDK_VERSION}..."
        curl -fL --retry 3 -o "$NDK_ZIP" "$NDK_URL"
        unzip -q "$NDK_ZIP" -d "$WORKDIR"
        rm -f "$NDK_ZIP"
        ANDROID_NDK_HOME="$WORKDIR/android-ndk-${NDK_VERSION}"
    fi
fi

TOOLCHAIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64"
CC="$TOOLCHAIN/bin/aarch64-linux-android${API_LEVEL}-clang"
CXX="$TOOLCHAIN/bin/aarch64-linux-android${API_LEVEL}-clang++"
AR="$TOOLCHAIN/bin/llvm-ar"
NM="$TOOLCHAIN/bin/llvm-nm"
RANLIB="$TOOLCHAIN/bin/llvm-ranlib"
STRIP="$TOOLCHAIN/bin/llvm-strip"
READELF="$TOOLCHAIN/bin/llvm-readelf"

[[ -x "$CC" ]] || { echo "ERROR: NDK compiler not found: $CC" >&2; exit 1; }
echo "[1/6] Using Android NDK: $ANDROID_NDK_HOME (API $API_LEVEL)"

# 2. Build minimal Android ARM64 libdrm (headers + libdrm.so + pkg-config)
SYSROOT_EXT="$WORKDIR/sysroot-arm64"
mkdir -p "$SYSROOT_EXT/include/libdrm" "$SYSROOT_EXT/lib/pkgconfig"

if [[ ! -f "$SYSROOT_EXT/lib/libdrm.so" ]]; then
    echo "[2/6] Building libdrm ${LIBDRM_VERSION} for Android ARM64..."
    LIBDRM_TAR="$WORKDIR/libdrm-${LIBDRM_VERSION}.tar.xz"
    LIBDRM_SRC="$WORKDIR/libdrm-${LIBDRM_VERSION}"
    if [[ ! -d "$LIBDRM_SRC" ]]; then
        curl -fL --retry 3 -o "$LIBDRM_TAR" \
            "https://dri.freedesktop.org/libdrm/libdrm-${LIBDRM_VERSION}.tar.xz"
        tar -xf "$LIBDRM_TAR" -C "$WORKDIR"
        rm -f "$LIBDRM_TAR"
    fi

    LIBDRM_BUILD="$WORKDIR/build-libdrm"
    mkdir -p "$LIBDRM_BUILD"
    cat >"$LIBDRM_BUILD/config.h" <<'EOF'
#pragma once
#define HAVE_ALLOCA_H 1
#define HAVE_SYS_MKDEV_H 0
#define HAVE_SYS_SELECT_H 1
#define HAVE_SYS_SYSCTL_H 0
#define HAVE_VISIBILITY 1
#define UDEV 0
#define MAJOR_IN_SYSMACROS 1
#define HAVE_SYS_SYSMACROS_H 1
#include <sys/sysmacros.h>
EOF

    python3 "$LIBDRM_SRC/gen_table_fourcc.py" \
        "$LIBDRM_SRC/include/drm/drm_fourcc.h" \
        "$LIBDRM_BUILD/generated_static_table_fourcc.h"

    for cfile in xf86drm.c xf86drmHash.c xf86drmRandom.c xf86drmSL.c xf86drmMode.c; do
        "$CC" -O2 -fPIC -D_GNU_SOURCE -DHAVE_CONFIG_H \
            -include "$LIBDRM_BUILD/config.h" \
            -I"$LIBDRM_BUILD" \
            -I"$LIBDRM_SRC" \
            -I"$LIBDRM_SRC/include/drm" \
            -c "$LIBDRM_SRC/$cfile" -o "$LIBDRM_BUILD/${cfile%.c}.o"
    done

    "$CC" -shared -Wl,-soname,libdrm.so \
        "$LIBDRM_BUILD"/*.o -lm \
        -o "$SYSROOT_EXT/lib/libdrm.so"

    cp "$LIBDRM_SRC/xf86drm.h" "$LIBDRM_SRC/xf86drmMode.h" "$SYSROOT_EXT/include/"
    cp "$LIBDRM_SRC/include/drm/"*.h "$SYSROOT_EXT/include/libdrm/"

    cat >"$SYSROOT_EXT/lib/pkgconfig/libdrm.pc" <<EOF
prefix=$SYSROOT_EXT
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: libdrm
Description: Userspace interface to kernel DRM services (Android ARM64)
Version: ${LIBDRM_VERSION}
Libs: -L\${libdir} -ldrm
Cflags: -I\${includedir} -I\${includedir}/libdrm
EOF
else
    echo "[2/6] Reusing built libdrm in $SYSROOT_EXT"
fi

# 3. Fetch FFmpeg n7.0.3 + Kwiboo v4l2-request-n7.0 and apply patches
FFMPEG_SRC="$WORKDIR/ffmpeg-src"
if [[ ! -d "$FFMPEG_SRC/.git" ]]; then
    echo "[3/6] Fetching FFmpeg n7.0.3 and Kwiboo v4l2-request-n7.0..."
    mkdir -p "$FFMPEG_SRC"
    git -C "$FFMPEG_SRC" init -q
    git -C "$FFMPEG_SRC" fetch --no-tags --depth=1 https://github.com/FFmpeg/FFmpeg.git \
        refs/tags/n7.0:refs/tags/n7.0 \
        refs/tags/n7.0.3:refs/tags/n7.0.3
    git -C "$FFMPEG_SRC" fetch --no-tags --depth=1 https://github.com/Kwiboo/FFmpeg.git \
        refs/heads/v4l2-request-n7.0:refs/heads/kwiboo-n7.0
fi

# Verify exact pinned commits
[[ "$(git -C "$FFMPEG_SRC" rev-parse 'refs/tags/n7.0^{commit}')" == "$FFMPEG_BASE_COMMIT" ]]
[[ "$(git -C "$FFMPEG_SRC" rev-parse 'refs/tags/n7.0.3^{commit}')" == "$FFMPEG_TARGET_COMMIT" ]]
[[ "$(git -C "$FFMPEG_SRC" rev-parse 'refs/heads/kwiboo-n7.0^{commit}')" == "$KWIBOO_FORK_COMMIT" ]]

echo "[3/6] Resetting FFmpeg worktree to n7.0.3 and applying patches..."
git -C "$FFMPEG_SRC" checkout -f -q "$FFMPEG_TARGET_COMMIT"
git -C "$FFMPEG_SRC" clean -fdx -q
git -C "$FFMPEG_SRC" diff --binary --full-index "$FFMPEG_BASE_COMMIT" "$KWIBOO_FORK_COMMIT" >"$WORKDIR/kwiboo-n7.0.patch"
git -C "$FFMPEG_SRC" apply "$WORKDIR/kwiboo-n7.0.patch"
git -C "$FFMPEG_SRC" apply "$SCRIPT_DIR/patches/0001-v4l2-request-optional-libudev.patch"

# 4. Configure and build FFmpeg for Android ARM64
FFMPEG_BUILD="$WORKDIR/build-ffmpeg"
rm -rf "$FFMPEG_BUILD"
mkdir -p "$FFMPEG_BUILD"

PKG_CONFIG_WRAPPER="$WORKDIR/pkg-config-android.sh"
cat >"$PKG_CONFIG_WRAPPER" <<EOF
#!/usr/bin/env bash
export PKG_CONFIG_LIBDIR="$SYSROOT_EXT/lib/pkgconfig"
export PKG_CONFIG_PATH=""
exec pkg-config "\$@"
EOF
chmod +x "$PKG_CONFIG_WRAPPER"

echo "[4/6] Configuring FFmpeg 7.0.3 + V4L2 Request (without libudev)..."
(
    cd "$FFMPEG_BUILD"
    "$FFMPEG_SRC/configure" \
        --prefix="$WORKDIR/ffmpeg-install" \
        --arch=aarch64 \
        --cpu=armv8-a \
        --target-os=android \
        --enable-cross-compile \
        --cc="$CC" \
        --cxx="$CXX" \
        --ar="$AR" \
        --nm="$NM" \
        --ranlib="$RANLIB" \
        --strip="$STRIP" \
        --pkg-config="$PKG_CONFIG_WRAPPER" \
        --extra-cflags="-I$SYSROOT_EXT/include -I$SYSROOT_EXT/include/libdrm" \
        --extra-ldflags="-L$SYSROOT_EXT/lib" \
        --enable-shared \
        --disable-static \
        --disable-symver \
        --enable-pic \
        --disable-doc \
        --disable-programs \
        --disable-avdevice \
        --disable-avfilter \
        --disable-swscale \
        --disable-postproc \
        --disable-network \
        --disable-everything \
        --enable-zlib \
        --enable-libdrm \
        --enable-v4l2-request \
        --enable-protocol=file \
        --enable-demuxer=mov,matroska,h264,hevc,ivf \
        --enable-parser=h264,hevc,vp9 \
        --enable-bsf=h264_mp4toannexb,hevc_mp4toannexb \
        --enable-decoder=h264,hevc,vp9 \
        --enable-hwaccel=h264_v4l2request,hevc_v4l2request,vp9_v4l2request
)

# Assert critical config flags before compiling
for sym in \
    "CONFIG_LIBDRM 1" \
    "CONFIG_LIBUDEV 0" \
    "CONFIG_V4L2_REQUEST 1"; do
    if ! grep -q "#define ${sym}$" "$FFMPEG_BUILD/config.h"; then
        echo "ERROR: expected '#define ${sym}' in $FFMPEG_BUILD/config.h" >&2
        grep -E 'V4L2_REQUEST|LIBDRM|LIBUDEV' "$FFMPEG_BUILD/config.h" >&2 || true
        exit 1
    fi
done

for sym in \
    "CONFIG_H264_V4L2REQUEST_HWACCEL 1" \
    "CONFIG_HEVC_V4L2REQUEST_HWACCEL 1" \
    "CONFIG_VP9_V4L2REQUEST_HWACCEL 1"; do
    if ! grep -q "#define ${sym}$" "$FFMPEG_BUILD/config_components.h"; then
        echo "ERROR: expected '#define ${sym}' in $FFMPEG_BUILD/config_components.h" >&2
        grep -E 'V4L2REQUEST' "$FFMPEG_BUILD/config_components.h" >&2 || true
        exit 1
    fi
done

echo "[4/6] Compiling FFmpeg libraries (-j$JOBS)..."
make -C "$FFMPEG_BUILD" -j"$JOBS"
make -C "$FFMPEG_BUILD" install

# 5. Compile standalone Android ARM64 test binaries
echo "[5/6] Compiling v4l2req_decode and request-probe..."
"$CC" -O2 -Wall -Wextra -std=c11 \
    -I"$WORKDIR/ffmpeg-install/include" \
    "$SCRIPT_DIR/v4l2req_decode.c" \
    -L"$WORKDIR/ffmpeg-install/lib" \
    -L"$SYSROOT_EXT/lib" \
    -Wl,-rpath,'$ORIGIN/../lib' \
    -lavformat -lavcodec -lavutil \
    -o "$OUTDIR/bin/v4l2req_decode"

cp "$WORKDIR/ffmpeg-install/lib/"lib*.so "$OUTDIR/lib/"
cp "$SYSROOT_EXT/lib/libdrm.so" "$OUTDIR/lib/"

# Also build a standard libc version of request-probe if tools/linux/request-probe.c exists
if [[ -f "$REPO_ROOT/tools/linux/request-probe.c" ]]; then
    "$CC" -O2 -nostartfiles "$REPO_ROOT/tools/linux/request-probe.c" -lc -o "$OUTDIR/bin/request-probe" || \
        echo "WARN: request-probe build skipped (custom _start)"
fi

# 6. Verify ELF architecture, symbols, and absence of libudev
echo "[6/6] Verifying ARM64 ELF artifacts..."
for bin in "$OUTDIR/bin/v4l2req_decode" "$OUTDIR/lib/libavcodec.so" "$OUTDIR/lib/libavutil.so" "$OUTDIR/lib/libavformat.so"; do
    "$READELF" -h "$bin" | grep 'Machine:.*AArch64' >/dev/null || { echo "ERROR: not AArch64: $bin" >&2; exit 1; }
    if "$READELF" -d "$bin" | grep -i 'udev' >/dev/null; then
        echo "ERROR: unexpected libudev dependency in $bin" >&2
        exit 1
    fi
done

"$READELF" --dyn-syms --wide "$OUTDIR/lib/libavutil.so" | grep -E ' av_buffer_pool_flush(@@|$)' >/dev/null || {
    echo "ERROR: av_buffer_pool_flush not exported by libavutil.so" >&2
    exit 1
}
"$READELF" --dyn-syms --wide "$OUTDIR/lib/libavcodec.so" | grep -E ' avcodec_get_hw_config(@@|$)' >/dev/null || {
    echo "ERROR: avcodec_get_hw_config missing in libavcodec.so" >&2
    exit 1
}
strings "$OUTDIR/lib/libavcodec.so" | grep 'FFMPEG_V4L2_REQUEST_MEDIA' >/dev/null || {
    echo "ERROR: Android libudev-free path missing in libavcodec.so" >&2
    exit 1
}

if [[ -d "$REPO_ROOT/tools/linux/clips" ]]; then
    mkdir -p "$OUTDIR/clips"
    cp "$REPO_ROOT/tools/linux/clips/"*.mp4 "$OUTDIR/clips/"
fi

cat >"$OUTDIR/run-on-android.sh" <<'EOF'
#!/system/bin/sh
# Run inside Waydroid Android container as root (or mediacodec) after copying
# this directory to /data/local/tmp/v4l2req.
# Example:
#   sh /data/local/tmp/v4l2req/run-on-android.sh --sw /data/local/tmp/v4l2req/clips/libx264.mp4
#   sh /data/local/tmp/v4l2req/run-on-android.sh --hw /data/local/tmp/v4l2req/clips/libx264.mp4
set -eu
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
export LD_LIBRARY_PATH="$DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$DIR/bin/v4l2req_decode" "$@"
EOF
chmod +x "$OUTDIR/run-on-android.sh"

TARBALL="$WORKDIR/p24-android-v4l2req-arm64.tar.gz"
tar -C "$OUTDIR" -czf "$TARBALL" .
sha256sum "$TARBALL" >"${TARBALL}.sha256"

echo "Build and verification succeeded! Output directory: $OUTDIR"
echo "Offline bundle: $TARBALL"
cat "${TARBALL}.sha256"
ls -lh "$OUTDIR/bin" "$OUTDIR/lib"
