"""Build Android vendor components from pinned inputs, or an AOSP tree."""
import argparse
import fcntl
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

MK = Path(__file__).resolve().parent
ROOT = MK.parent
BUILD = ROOT / 'build/android'
VENDOR = ROOT / 'dist/android/vendor'
C2 = ROOT / 'c2-rkmpp'
DOWNLOADS = ROOT / 'downloads'
SDK = BUILD / 'sdk'
SERVICE = 'android.hardware.media.c2-rkmpp-service'
MPP_REV = '9b56348cc61393c84662e6d6dd78feae67773a36'
OUTPUTS = {
    'mpp': ['lib64/libmpp.so', 'lib64/libc++_shared.so'],
    'c2-rkmpp': ['lib64/libcodec2_rkmpp.so', 'bin/hw/' + SERVICE,
                 'etc/init/' + SERVICE + '.rc', 'etc/vintf/manifest/manifest_media_c2_rkmpp.xml',
                 'etc/media_codecs_rkmpp.xml'],
    'minigbm': ['lib64/libminigbm_gralloc_gbm_mesa.so', 'lib/libminigbm_gralloc_gbm_mesa.so'],
    'waydroid-hwc': ['lib64/hw/hwcomposer.waydroid.so'],
}
GRAPHICS = {'minigbm': ('MINIGBM_SRC', 'libminigbm_gralloc_gbm_mesa'),
            'waydroid-hwc': ('WAYDROID_HWC_SRC', 'hwcomposer.waydroid')}


def path(key, default=None):
    value = os.getenv(key) or default
    if not value:
        raise SystemExit(f'{key} is required')
    return Path(value).expanduser().resolve()


def legacy():
    return os.getenv('ANDROID_BUILDER', 'standalone') == 'soong'


def jobs():
    return int(os.getenv('JOBS', '4'))


def check_elf(file, bits):
    with file.open('rb') as stream:
        header = stream.read(64)
    abi = (2, 183) if bits == 64 else (1, 40)
    if (len(header) != 64 or header[:4] != b'\x7fELF' or header[5] != 1 or
            (header[4], int.from_bytes(header[18:20], 'little')) != abi):
        raise SystemExit(f'Expected ARM{bits} ELF: {file}')


def standalone_tools(targets):
    tools = {'git', 'curl', 'unzip', 'tar', 'make', 'cc'}
    if 'c2-rkmpp' in targets or GRAPHICS.keys() & set(targets) or 'download-android' in targets:
        tools.add('debugfs')
    if 'minigbm' in targets or 'waydroid-hwc' in targets or 'doctor-android' in targets:
        tools.update(('pkg-config', 'meson', 'ninja', 'bison'))
    if 'mpp' in targets or 'c2-rkmpp' in targets or 'doctor-android' in targets:
        tools.add('cmake')
    return tools


def check_env(targets):
    errors = []
    tools = {'git'}
    required = {}
    standalone = not legacy()
    if standalone:
        tools.update(standalone_tools(set(targets)))
        builder_script = os.getenv('ANDROID_BUILD_SCRIPT')
        if builder_script:
            required['ANDROID_BUILD_SCRIPT'] = ''
        default_ndk = (DOWNLOADS / 'android-ndk-r27c').resolve()
        if os.getenv('ANDROID_NDK_HOME'):
            ndk = path('ANDROID_NDK_HOME')
            if ndk != default_ndk or (ndk / 'build/cmake/android.toolchain.cmake').exists():
                required['ANDROID_NDK_HOME'] = 'build/cmake/android.toolchain.cmake'
        for key in ('C2_CXX', 'C2_FLAGS'):
            if os.getenv(key):
                required[key] = ''
        for key, part in required.items():
            if part is not None and not (path(key) / part).exists():
                errors.append(f'{key}: missing {path(key) / part}')
            elif key in ('ANDROID_BUILD_SCRIPT', 'C2_CXX') and not (path(key).is_file() and os.access(path(key), os.X_OK)):
                errors.append(f'{key} must be executable')
    else:
        if 'mpp' in targets:
            tools.update(('cmake', 'ninja'))
            required.update(ANDROID_NDK_HOME='build/cmake/android.toolchain.cmake', MPP_SRC=None)
        if 'c2-rkmpp' in targets:
            if os.getenv('ANDROID_BUILD_SCRIPT'):
                required['ANDROID_BUILD_SCRIPT'] = ''
            else:
                required.update(C2_CXX='', C2_FLAGS='')
        for target in GRAPHICS.keys() & set(targets):
            tools.add('bash')
            required.update(ANDROID_TOP='build/envsetup.sh', ANDROID_LUNCH=None)
            required[GRAPHICS[target][0]] = '.'
        for key, part in required.items():
            if not os.getenv(key):
                errors.append(f'{key} is required')
            elif part is not None and not (path(key) / part).exists():
                errors.append(f'{key}: missing {path(key) / part}')
            elif key in ('ANDROID_BUILD_SCRIPT', 'C2_CXX') and not (path(key).is_file() and os.access(path(key), os.X_OK)):
                errors.append(f'{key} must be executable')
    errors.extend(f'missing {tool}' for tool in sorted(tools)
                  if not (tool == 'debugfs' and Path('/usr/sbin/debugfs').is_file()) and not shutil.which(tool))
    if errors:
        raise SystemExit('\n'.join(errors + ['See packages/ANDROID.md']))


def download_mpp():
    src = path('MPP_SRC', str(DOWNLOADS / 'mpp'))
    if not src.exists():
        src.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(['git', 'clone', 'https://github.com/rockchip-linux/mpp.git', src], check=True)
        subprocess.run(['git', 'checkout', '--detach', MPP_REV], cwd=src, check=True)
    rev = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=src, text=True).strip()
    if rev != MPP_REV:
        raise SystemExit(f'MPP_SRC must be checked out at {MPP_REV}, found {rev}')
    print(f'MPP {rev} in {src}')


def download_standalone(targets):
    sys.path.insert(0, str(MK))
    import graphics_deps
    import headers
    import standalone
    standalone.ensure_ndk(path('ANDROID_NDK_HOME', str(DOWNLOADS / 'android-ndk-r27c')))
    if 'c2-rkmpp' in targets or 'mpp' in targets or 'doctor-android' in targets or 'download-android' in targets:
        if not os.getenv('ANDROID_BUILD_SCRIPT') or legacy():
            download_mpp()
    if 'c2-rkmpp' in targets or GRAPHICS.keys() & set(targets) or 'download-android' in targets or 'doctor-android' in targets:
        headers.download(DOWNLOADS)
    if GRAPHICS.keys() & set(targets) or 'download-android' in targets or 'doctor-android' in targets:
        graphics_deps.download(DOWNLOADS)


def build_mpp(stage):
    src = path('MPP_SRC', str(DOWNLOADS / 'mpp'))
    ndk = path('ANDROID_NDK_HOME')
    out = BUILD / 'mpp'
    subprocess.run(['cmake', '-S', src, '-B', out, '-G', 'Ninja',
                    f'-DCMAKE_TOOLCHAIN_FILE={ndk}/build/cmake/android.toolchain.cmake',
                    '-DCMAKE_POLICY_VERSION_MINIMUM=3.5', '-DANDROID_ABI=arm64-v8a',
                    '-DANDROID_PLATFORM=android-34', '-DANDROID_STL=system', '-DCMAKE_BUILD_TYPE=Release',
                    '-DMPP_PROJECT_NAME=mpp', '-DVPU_PROJECT_NAME=vpu', '-DBUILD_TEST=ON'], check=True)
    subprocess.run(['cmake', '--build', out, '--target', 'mpi_dec_test', '--parallel', str(jobs())], check=True)
    libs = list(out.rglob('libmpp.so'))
    if len(libs) != 1:
        raise SystemExit(f'Expected one libmpp.so in {out}, found {libs}')
    runtime = ndk / 'toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so'
    for lib in (libs[0], runtime):
        shutil.copyfile(lib, stage / 'lib64' / lib.name)


def build_codec2(stage):
    if os.getenv('ANDROID_BUILD_SCRIPT'):
        subprocess.run([path('ANDROID_BUILD_SCRIPT'), 'c2-rkmpp', C2, path('MPP_SRC'), VENDOR, stage], check=True)
        return
    ndk = path('ANDROID_NDK_HOME')
    if legacy():
        cxx, flags = path('C2_CXX'), path('C2_FLAGS')
    else:
        sys.path.insert(0, str(MK))
        import headers
        import standalone
        BUILD.mkdir(parents=True, exist_ok=True)
        with (BUILD / 'deps.lock').open('a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            headers.prepare(DOWNLOADS, SDK)
            standalone.platform_libs(SDK, graphics=False)
        cxx = path('C2_CXX') if os.getenv('C2_CXX') else ndk / 'toolchains/llvm/prebuilt/linux-x86_64/bin/clang++'
        flags = path('C2_FLAGS') if os.getenv('C2_FLAGS') else standalone.codec_flags(SDK)
    common = [cxx, '-I', path('MPP_SRC') / 'inc', '@' + str(flags),
              '-std=c++17', '-O2', '-fPIC', '-Wl,--no-undefined']
    libs = ['-lcodec2', '-lcodec2_vndk', '-lutils', '-llog']
    subprocess.run([*common, '-shared', '-Wl,-soname,libcodec2_rkmpp.so',
                    'Component.cpp', 'Copy.cpp', 'Decoder.cpp', VENDOR / 'lib64/libmpp.so', '-lcodec2_soft_common',
                    '-lstagefright_foundation', '-lcutils', '-lbase', *libs,
                    '-o', stage / OUTPUTS['c2-rkmpp'][0]], cwd=C2, check=True)
    subprocess.run([*common, '-fPIE', '-pie', 'Service.cpp', 'Store.cpp',
                    stage / OUTPUTS['c2-rkmpp'][0], '-lcodec2_hidl@1.2', '-lhidlbase', *libs,
                    '-o', stage / OUTPUTS['c2-rkmpp'][1]], cwd=C2, check=True)


def build_graphics(target, stage):
    ndk = path('ANDROID_NDK_HOME')
    if not legacy():
        sys.path.insert(0, str(MK))
        import graphics
        import graphics_deps
        import headers
        import standalone
        BUILD.mkdir(parents=True, exist_ok=True)
        with (BUILD / 'deps.lock').open('a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            mini, hwc = graphics_deps.prepare(DOWNLOADS, BUILD, ndk, SDK, str(jobs()))
            headers.prepare(DOWNLOADS, SDK)
            standalone.platform_libs(SDK, graphics=True)
        graphics.build(target, mini if target == 'minigbm' else hwc, stage, ndk, SDK, jobs())
        return
    key, module = GRAPHICS[target]
    src = path(key)
    top = path('ANDROID_TOP')
    if top not in src.parents:
        raise SystemExit(f'{key} must be in ANDROID_TOP')
    repo = subprocess.check_output(['git', 'rev-parse', '--show-toplevel'], cwd=src, text=True).strip()
    if Path(repo).resolve() != src:
        raise SystemExit(f'{key} must point to the root of its Git checkout')
    patch = ROOT / target / 'patches' / f'{target}-nv15.patch'
    # Concurrent Soong invocations share an output tree and scan both Android.bp files.
    with (BUILD / 'soong.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        reverse = subprocess.run(['git', 'apply', '--reverse', '--check', patch], cwd=src, capture_output=True)
        if reverse.returncode:
            subprocess.run(['git', 'apply', '--check', patch], cwd=src, check=True)
            subprocess.run(['git', 'apply', patch], cwd=src, check=True)
        command = '''set -e
source build/envsetup.sh
lunch "$ANDROID_LUNCH"
m -j"$JOBS" "$1"
product=$(get_build_var PRODUCT_OUT)
: "${product:?missing PRODUCT_OUT}"
stage=$2
shift 2
for file in "$@"; do cp "$product/vendor/$file" "$stage/$file"; done
'''
        subprocess.run(['bash', '-c', command, 'android', module, stage, *OUTPUTS[target]], cwd=top, check=True)


def build(target):
    BUILD.mkdir(parents=True, exist_ok=True)
    os.environ.setdefault('MPP_SRC', str(DOWNLOADS / 'mpp'))
    if not legacy():
        sys.path.insert(0, str(MK))
        import standalone
        standalone.ensure_ndk(path('ANDROID_NDK_HOME', str(DOWNLOADS / 'android-ndk-r27c')))
        if target in ('mpp', 'c2-rkmpp'):
            download_mpp()
    with tempfile.TemporaryDirectory(dir=BUILD) as folder:
        stage = Path(folder)
        for rel in OUTPUTS[target]:
            (stage / rel).parent.mkdir(parents=True, exist_ok=True)
        if target == 'mpp':
            build_mpp(stage)
        elif target == 'c2-rkmpp':
            build_codec2(stage)
            for rel in OUTPUTS[target][2:]:
                shutil.copyfile(C2 / Path(rel).name, stage / rel)
        else:
            build_graphics(target, stage)
        for rel in OUTPUTS[target]:
            file = stage / rel
            if file.is_symlink() or not file.is_file() or not file.stat().st_size:
                raise SystemExit(f'Missing or invalid output: {file}')
            if not rel.startswith('etc/'):
                check_elf(file, 32 if rel.startswith('lib/') else 64)
        for rel in OUTPUTS[target]:
            dest = VENDOR / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            (stage / rel).chmod(0o755 if rel.startswith('bin/') else 0o644)
            os.replace(stage / rel, dest)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('target', choices=[*OUTPUTS, 'doctor-android', 'download-android'])
    name = parser.parse_args().target
    try:
        if not legacy() and name != 'mpp':
            import standalone
            kinds = ('vendor',) if name == 'c2-rkmpp' else ('vendor', 'system')
            standalone.image_zips(*kinds, verify=name in ('download-android', 'doctor-android'))
        check_env(OUTPUTS if name in ('download-android', 'doctor-android') else [name])
        if name == 'download-android':
            if legacy():
                check_env(['mpp'])
                download_mpp()
            else:
                download_standalone(set(OUTPUTS))
            print('Android inputs prepared and verified')
        elif name == 'doctor-android':
            print('Android build tools found')
        else:
            build(name)
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error)) from error
