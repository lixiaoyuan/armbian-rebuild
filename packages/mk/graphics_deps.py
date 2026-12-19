"""Pinned graphics HAL sources and ARM64 static dependencies for the Linux NDK."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from standalone import apply_patch, digest, fetch, finish, ready, text_digest, unpack

TOOLS = ('cc', 'make', 'pkg-config', 'meson', 'ninja', 'bison', 'git')
DEBIAN = 'https://deb.debian.org/debian/pool/main/'
WAYDROID = 'https://codeload.github.com/waydroid/'
ARCHIVES = {
    'minigbm': (WAYDROID + 'android_external_minigbm/tar.gz/9b85c0b9fd28abfb5f801cb8032621eee9ed3e42',
                '577c703214eace3c96b3a81bc4d5369b0b6c9367127ac79c28cc56e2edb0dd9e'),
    'waydroid-hwc': (WAYDROID + 'android_hardware_waydroid/tar.gz/ce61fbc895d183279c304c1d1c516a710d587c7f',
                     'f326a56ea128cc22407b7a4b261cd5fe0c1b30b41672184df32e6d42d8ef51bd'),
    'libffi': (DEBIAN + 'libf/libffi/libffi_3.4.4.orig.tar.gz',
               'd66c56ad259a82cf2a9dfc408b32bf5da52371500b84745f7fb8b645712df676'),
    'libdrm': (DEBIAN + 'libd/libdrm/libdrm_2.4.114.orig.tar.xz',
               '3049cf843a47d12e5eeefbc3be3496d782fa09f42346bf0b7defe3d1e598d026'),
    'libxkbcommon': (DEBIAN + 'libx/libxkbcommon/libxkbcommon_1.5.0.orig.tar.xz',
                     '560f11c4bbbca10f495f3ef7d3a6aa4ca62b4f8fb0b52e7d459d18a26e46e017'),
    'wayland': (DEBIAN + 'w/wayland/wayland_1.23.0.orig.tar.gz',
                '5caf8a1c4150f06b418dc54695b10b0e2eeab917149c62d3a18a064826050662'),
    'wayland-protocols': (DEBIAN + 'w/wayland-protocols/wayland-protocols_1.31.orig.tar.xz',
                          'a07fa722ed87676ec020d867714bc9a2f24c464da73912f39706eeef5219e238'),
}
PROTOCOLS = '''fractional-scale-v1 idle-inhibit-unstable-v1 linux-dmabuf-unstable-v1
    pointer-constraints-unstable-v1 pointer-gestures-unstable-v1 presentation-time
    relative-pointer-unstable-v1 tablet-unstable-v2 viewporter xdg-activation-v1 xdg-shell'''.split()


def download(downloads):
    archives = {}
    for name, (url, digest) in ARCHIVES.items():
        ext = 'xz' if url.endswith('.xz') else 'gz'
        archives[name] = fetch(url, downloads / f'{name}-{digest[:12]}.tar.{ext}', digest)
    return archives


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def build_libraries(work, ndk, prefix, jobs):
    tools = ndk / 'toolchains/llvm/prebuilt/linux-x86_64/bin'
    cc = tools / 'aarch64-linux-android34-clang'
    ar = tools / 'llvm-ar'
    ffi = work / 'libffi'
    env = dict(os.environ, CC=str(cc), AR=str(ar), RANLIB=str(tools / 'llvm-ranlib'),
               CFLAGS='-O2 -fPIC -fexceptions')
    run(ffi / 'configure', '--host=aarch64-linux-android', f'--prefix={prefix}', '--enable-static',
        '--disable-shared', '--disable-docs', '--disable-exec-static-tramp', cwd=ffi, env=env)
    run('make', f'-j{jobs}', 'install', cwd=ffi)

    # Build the matching native scanner. Distribution scanners can be too old for wayland.xml.
    host = work / 'host'
    options = ['-Dtests=false', '-Ddocumentation=false', '-Ddtd_validation=false']
    run('meson', 'setup', work / 'scanner', work / 'wayland', f'--prefix={host}',
        '--libdir=lib', '-Dlibraries=false', *options)
    run('ninja', '-C', work / 'scanner', f'-j{jobs}', 'install')
    cross = work / 'android.ini'
    cross.write_text(f"""[binaries]
c = '{cc}'
ar = '{ar}'
strip = '{tools}/llvm-strip'
pkgconfig = 'pkg-config'
[properties]
pkg_config_libdir = '{prefix}/lib/pkgconfig'
[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'
""")
    env = dict(os.environ, PKG_CONFIG_PATH_FOR_BUILD=str(host / 'lib/pkgconfig'), PKG_CONFIG_PATH='')
    def configure(name, *flags):
        out = work / f'{name}-build'
        run('meson', 'setup', out, work / name, '--cross-file', cross, f'--prefix={prefix}',
            '--libdir=lib', '--default-library=static', '--buildtype=release', *flags, env=env)
        run('ninja', '-C', out, f'-j{jobs}', f'src/lib{name}-client.a' if name == 'wayland'
            else f'lib{name.removeprefix("lib")}.a', env=env)
        return out

    # Only the client is needed. The server requires Linux-specific interfaces.
    wl = configure('wayland', '-Dscanner=false', *options) / 'src'
    shutil.copy2(wl / 'libwayland-client.a', prefix / 'lib')
    for src in (wl / 'wayland-client-protocol.h', wl / 'wayland-version.h',
                *(work / 'wayland/src' / h for h in ('wayland-client.h', 'wayland-client-core.h', 'wayland-util.h'))):
        shutil.copy2(src, prefix / 'include')
    xkb = configure('libxkbcommon', '-Denable-x11=false', '-Denable-wayland=false',
                    '-Denable-docs=false', '-Denable-tools=false', '-Denable-xkbregistry=false')
    shutil.copy2(xkb / 'libxkbcommon.a', prefix / 'lib')
    shutil.copytree(work / 'libxkbcommon/include/xkbcommon', prefix / 'include/xkbcommon', dirs_exist_ok=True)
    return host / 'bin/wayland-scanner'


def generate_protocols(scanner, work, hwc, dest):
    dest.mkdir(parents=True, exist_ok=True)
    xmls = []
    for name in PROTOCOLS:
        xml, = (work / 'wayland-protocols').rglob(name + '.xml')
        xmls.append(xml)
    xmls.append(hwc / 'hwcomposer/wayland-android.xml')
    xmls.append(hwc / 'hwcomposer/weston-direct-display.xml')
    for xml in xmls:
        if not xml.is_file():
            raise ValueError(f'Missing protocol XML: {xml}')
        for mode, ext in [('client-header', 'h'), ('private-code', 'c')]:
            run(scanner, mode, xml, dest / f'{xml.stem}-client-protocol.{ext}')


def prepare(downloads, build, ndk, sdk, jobs):
    archives = download(downloads)
    mini, hwc = sdk / 'minigbm', sdk / 'waydroid-hwc'
    prefix = sdk / 'sysroot'
    protocols = sdk / 'protocols'
    patches = [Path(__file__).resolve().parents[1] / target / 'patches' / f'{target}-nv15.patch'
               for target in ('minigbm', 'waydroid-hwc')]
    expected = text_digest([Path(__file__).read_bytes().hex(), *(digest(p) for p in patches), *(digest(a) for a in archives.values())])
    marker = build / 'graphics-deps.sha256'
    outputs = [mini / 'Android.bp', hwc / 'hwcomposer/Android.bp', prefix / 'lib/libwayland-client.a',
               prefix / 'lib/libffi.a', prefix / 'lib/libxkbcommon.a',
               protocols / 'weston-direct-display-client-protocol.c', protocols / 'xdg-shell-client-protocol.h']
    if ready(marker, expected, outputs):
        return mini, hwc
    build.mkdir(parents=True, exist_ok=True)
    sdk.mkdir(parents=True, exist_ok=True)
    for directory in (mini, hwc, protocols):
        shutil.rmtree(directory, ignore_errors=True)
    mini = unpack(archives.pop('minigbm'), mini)
    hwc = unpack(archives.pop('waydroid-hwc'), hwc)
    apply_patch(mini, patches[0])
    apply_patch(hwc, patches[1])
    with tempfile.TemporaryDirectory(dir=build) as tmp:
        work = Path(tmp).resolve()
        for name, archive in archives.items():
            unpack(archive, work / name)
        drm = work / 'libdrm'
        shutil.rmtree(sdk / 'drm', ignore_errors=True)
        shutil.copytree(drm / 'include', sdk / 'drm', dirs_exist_ok=True)
        for header in ('xf86drm.h', 'xf86drmMode.h'):
            shutil.copy2(drm / header, sdk / 'drm')
        shutil.copytree(drm / 'include/drm', sdk / 'drm/libdrm', dirs_exist_ok=True)
        scanner = build_libraries(work, ndk.resolve(), prefix.resolve(), jobs)
        generate_protocols(scanner, work, hwc, protocols)
    finish(marker, expected)
    return mini, hwc
