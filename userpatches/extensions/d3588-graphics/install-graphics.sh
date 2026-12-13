#!/bin/bash
# Executed inside the Trixie image, never on first boot.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
[[ $(dpkg --print-architecture) == arm64 ]] || exit 1
# Use the image's signed repositories. Only the Mesa family tracks backports.
apt-get -o Acquire::Retries=3 update
# Some Armbian rootfs caches do not enable backports until the first boot.
if ! apt-cache madison mesa-libgallium | grep 'trixie-backports/' >/dev/null; then
    source_file=$(mktemp /etc/apt/sources.list.d/d3588-XXXXXX.list)
    trap 'rm -f -- "$source_file"' EXIT
    printf '%s\n' 'deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] https://deb.debian.org/debian trixie-backports main' > "$source_file"
    apt-get -o Acquire::Retries=3 update
fi
mesa=(mesa-libgallium libglx-mesa0 libgl1-mesa-dri libegl-mesa0 libgbm1 mesa-vulkan-drivers)
targets=()
for pkg in "${mesa[@]}"; do targets+=("$pkg/trixie-backports"); done
apt-get -y --no-install-recommends --no-remove -o Acquire::Retries=3 install \
    weston mesa-utils vulkan-tools libgles2 "${targets[@]}"

# Reject a mixed or older graphics stack; log exact versions in the build output.
version=$(dpkg-query -W -f='${Version}' mesa-libgallium)
dpkg --compare-versions "$version" ge '26.1.6~' || { echo "Unsupported Mesa: $version" >&2; exit 1; }
for pkg in "${mesa[@]}"; do
    [[ $(dpkg-query -W -f='${Version}' "$pkg") == "$version" ]] || { echo "Mesa version mismatch: $pkg" >&2; exit 1; }
done
dpkg-query -W weston "${mesa[@]}"
test -f /usr/lib/aarch64-linux-gnu/weston/kiosk-shell.so
test -f /usr/share/vulkan/icd.d/panfrost_icd.json
test -x /usr/bin/weston-simple-egl
