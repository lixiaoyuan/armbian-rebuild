"""Build the Android graphics HALs with the Linux NDK and platform headers."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import tempfile


# Source groups and flags mirror the corresponding Android.bp modules.
MINIGBM = '''amdgpu.c backend_mock.c dri.c drv.c drv_array_helpers.c drv_helpers.c
    dumb_driver.c hbm.c i915.c mediatek.c msm.c nouveau.c rockchip.c vc4.c
    virtgpu.c virtgpu_cross_domain.c virtgpu_virgl.c vmwgfx.c xe.c
    cros_gralloc/cros_gralloc_buffer.cc cros_gralloc/cros_gralloc_helpers.cc
    cros_gralloc/cros_gralloc_driver.cc gbm_mesa_driver/gbm_mesa_internals.cpp
    gbm_mesa_driver/gbm_mesa_driver.cpp'''.split()
HWC = '''extension.cpp gralloc_handler.cpp hwcomposer.cpp wayland-hwc.cpp
    WaydroidClipboard.cpp WaydroidWindow.cpp egl-tools.cpp modes/waydroid_mode.cpp
    modes/closed.cpp modes/full-ui.cpp modes/multi-window.cpp modes/single-window.cpp'''.split()
WAYDROID = '''clipboard@1.0 display@1.0 display@1.1 display@1.2 task@1.0
    window@1.0 window@1.1 window@1.2'''.split()


def build(target, src, stage, ndk, sdk, jobs):
    tools = ndk / 'toolchains/llvm/prebuilt/linux-x86_64/bin'
    lab = sdk / 'lab'
    includes = [sdk / 'inc', sdk / 'drm', sdk / 'drm/libdrm']
    includes.extend(lab / 'deps' / name for name in (
        'utils', 'binderutils', 'base', 'cutils', 'graphics', 'hardware', 'headers',
        'log', 'hidl_base', 'hidl_trans', 'hwbinder'))
    if target == 'minigbm':
        sources = [src / name for name in MINIGBM]
        includes += [src, src / 'cros_gralloc']
        defines = ['-D_GNU_SOURCE=1', '-D_FILE_OFFSET_BITS=64', '-DANDROID_API_LEVEL=36',
                   '-DDRV_EXTERNAL', '-DHAS_DMABUF_SYSTEM_HEAP']
        libs = ['-lcutils', '-ldmabufheap', '-ldrm', '-lnativewindow', '-lsync', '-llog',
                '-l:android.hardware.graphics.common-V7-ndk.so']
        output = 'libminigbm_gralloc_gbm_mesa.so'
        cppflags = []
        arches = [('aarch64-linux-android34', 'lib64'), ('armv7a-linux-androideabi34', 'lib')]
    elif target == 'waydroid-hwc':
        sources = [src / 'hwcomposer' / name for name in HWC]
        sources += sorted((sdk / 'protocols').glob('*-client-protocol.c'))
        includes += [src / 'hwcomposer', sdk / 'minigbm', sdk / 'protocols', sdk / 'sysroot/include']
        defines = ['-DLOG_TAG="hwcomposer"']
        libs = ['-llog', '-lutils', '-lcutils', '-lhardware', '-lhidlbase', '-lsync',
                '-lui', '-ldrm', '-lEGL', '-lGLESv2']
        libs += [f'-l:vendor.waydroid.{name}.so' for name in WAYDROID]
        libs += [sdk / 'sysroot/lib' / f'lib{name}.a' for name in ('wayland-client', 'ffi', 'xkbcommon')]
        output = 'hw/hwcomposer.waydroid.so'
        cppflags = ['-fno-rtti', '-fno-exceptions']
        arches = [('aarch64-linux-android34', 'lib64')]
    else:
        raise ValueError(f'Unknown graphics target: {target}')

    for arch, folder in arches:
        vendor = sdk / ('vendor_libs32' if folder == 'lib' else 'vendor_libs')
        platform = vendor if folder == 'lib' else lab / 'vendor'
        dest = stage / folder / output
        triple = f'--target={arch}'
        flags = [triple, '-O2', '-fPIC', *defines, *(f'-I{p}' for p in includes)]
        with tempfile.TemporaryDirectory(dir=stage) as tmp:
            def compile_source(source):
                obj = Path(tmp) / (source.name + '.o')
                if source.suffix == '.c':
                    compiler = [tools / 'clang', '-std=gnu11']
                else:
                    # Vendor interfaces use the platform libc++ namespace (__1).
                    compiler = [tools / 'clang++', '-std=c++17', *cppflags,
                                '-include', lab / 'abi.h']
                subprocess.run([*compiler, *flags, '-c', source, '-o', obj], check=True)
                return obj

            with ThreadPoolExecutor(max_workers=jobs) as pool:
                objects = list(pool.map(compile_source, sources))
            subprocess.run([tools / 'clang++', triple, '-shared', '-nostdlib++', '-Wl,--no-undefined',
                            f'-Wl,-soname,{dest.name}', *objects, f'-L{vendor}', f'-L{platform}',
                            *libs, platform / 'libc++.so', '-o', dest], check=True)
