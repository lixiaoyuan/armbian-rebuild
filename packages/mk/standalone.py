"""Prepare and verify pinned Android build inputs on Linux x86_64."""
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
DOWNLOADS = ROOT / 'downloads'
BUILD = ROOT / 'build/android'
SDK = BUILD / 'sdk'
MANIFEST = ROOT.parent / 'userpatches/extensions/rkx-atv/manifest.json'
NDK = 'android-ndk-r27c'
NDK_SHA = '59c2f6dc96743b5daf5d1626684640b20a6bd2b1d85b13156b90333741bad5cc'
DEBUGFS = shutil.which('debugfs') or '/usr/sbin/debugfs'


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def text_digest(values):
    return hashlib.sha256('\0'.join(values).encode()).hexdigest()


def fetch(url, dest, sha256):
    dest = Path(dest)
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        if digest(dest) != sha256:
            raise ValueError(f'SHA256 mismatch: {dest}. Replace the damaged cache file.')
        return dest
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        file = Path(tmp) / 'download'
        subprocess.run(['curl', '-fLsS', '--retry', '3', '--connect-timeout', '30', url, '-o', file], check=True)
        if digest(file) != sha256:
            raise ValueError(f'SHA256 mismatch downloading {url}')
        file.replace(dest)
    return dest


def unpack(archive, dest, strip=1):
    dest.mkdir(parents=True, exist_ok=True)
    subprocess.run(['tar', 'xf', archive, '--no-same-owner', f'--strip-components={strip}', '-C', dest], check=True)
    return dest


def apply_patch(src, patch):
    patch = Path(patch).resolve()
    reverse = subprocess.run(['git', 'apply', '--reverse', '--check', str(patch)], cwd=src, capture_output=True)
    if reverse.returncode:
        subprocess.run(['git', 'apply', '--check', str(patch)], cwd=src, check=True)
        subprocess.run(['git', 'apply', str(patch)], cwd=src, check=True)


def ensure_ndk(ndk):
    if not ndk.exists() and ndk == DOWNLOADS / NDK:
        name = NDK + '-linux.zip'
        archive = fetch('https://dl.google.com/android/repository/' + name, DOWNLOADS / name, NDK_SHA)
        with tempfile.TemporaryDirectory(dir=DOWNLOADS) as tmp:
            subprocess.run(['unzip', '-q', archive, '-d', tmp], check=True)
            (Path(tmp) / NDK).rename(ndk)
    if not (ndk / 'build/cmake/android.toolchain.cmake').is_file():
        raise ValueError(f'Invalid ANDROID_NDK_HOME: {ndk}')


def image_zips(*kinds, verify=True):
    manifest = json.loads(MANIFEST.read_text())
    sources = {}
    errors = []
    for kind in kinds:
        entry = manifest[kind]
        key = 'ANDROID_' + kind.upper() + '_ZIP'
        override = os.getenv(key)
        local = ROOT.parent / entry['file']
        dest = DOWNLOADS / entry['file']
        source = Path(override).expanduser() if override else (local if local.is_file() else dest)
        if not source.is_file():
            reason = '缺少镜像'
        elif verify and digest(source) != entry['sha256']:
            reason = 'SHA256 校验失败'
        else:
            sources[kind] = source
            continue
        hint = f'（由 {key} 指定）' if override else ''
        errors.append(f"{reason}：{entry['file']}\n  下载：{entry['url']}\n  放置路径：{source}{hint}")
    if errors:
        raise ValueError('Android 镜像不会自动下载，请从本机上传或手动下载原始 ZIP 后重试。\n' + '\n'.join(errors))
    return sources


def extract_libs(kind, groups):
    # Read the ext4 image without mounting it or requiring root.
    import fcntl
    with tempfile.TemporaryDirectory(dir=BUILD) as tmp, zipfile.ZipFile(image_zips(kind)[kind]) as archive:
        image = Path(tmp) / (kind + '.img')
        with archive.open(image.name) as source, image.open('wb') as dest:
            shutil.copyfileobj(source, dest, 1024 * 1024)
        with Path(BUILD / 'extract.lock').open('a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            for folder, subdir, names in groups:
                folder.mkdir(parents=True, exist_ok=True)
                for name in names:
                    file = folder / (name + '.so')
                    with file.open('wb') as out:
                        result = subprocess.run([DEBUGFS, '-R', f'cat /{subdir}/{file.name}', image],
                                                stdout=out, stderr=subprocess.PIPE)
                    if result.returncode:
                        raise OSError(result.stderr.decode(errors='replace').strip())
                    bits, machine = (2, 183) if subdir.endswith('64') else (1, 40)
                    header = file.read_bytes()[:20]
                    if header[:6] != b'\x7fELF' + bytes((bits, 1)) or int.from_bytes(header[18:], 'little') != machine:
                        raise ValueError(f'Invalid {kind} library: {subdir}/{file.name}')


def ready(marker, expected, files):
    return (marker.exists() and marker.read_text() == expected
            and all(path.is_file() for path in files))


def finish(marker, expected):
    marker.parent.mkdir(parents=True, exist_ok=True)
    marker.write_text(expected)


def platform_libs(sdk, graphics):
    BUILD.mkdir(parents=True, exist_ok=True)
    vendor = json.loads(MANIFEST.read_text())['vendor']
    lab = sdk / 'lab/vendor'
    common = 'libbase libc++ libcodec2 libcodec2_hidl@1.2 libcodec2_soft_common libcodec2_vndk libcutils libhidlbase libstagefright_foundation libutils android.hardware.media.c2@1.2'.split()
    if not ready(BUILD / 'libs-common.sha256', vendor['sha256'], [lab / f'{n}.so' for n in common]):
        extract_libs('vendor', [(lab, 'lib64', common)])
        finish(BUILD / 'libs-common.sha256', vendor['sha256'])
    if graphics:
        system = json.loads(MANIFEST.read_text())['system']
        from graphics import WAYDROID
        arm, arm64 = sdk / 'vendor_libs32', sdk / 'vendor_libs'
        gfx = ['libdmabufheap', 'libdrm', 'libhardware', 'libui', 'android.hardware.graphics.common-V7-ndk']
        names64 = gfx + ['vendor.waydroid.' + n for n in WAYDROID]
        names32_system = 'android.hardware.graphics.common-V7-ndk libc++ libcutils libdmabufheap liblog libnativewindow libsync'.split()
        names32 = names32_system + ['libdrm']
        expected = text_digest([vendor['sha256'], system['sha256'], *WAYDROID])
        files = [arm64 / (n + '.so') for n in names64 + ['libsync']] + [arm / (n + '.so') for n in names32]
        if not ready(BUILD / 'libs-graphics.sha256', expected, files):
            extract_libs('vendor', [(arm64, 'lib64', names64), (arm, 'lib', ['libdrm'])])
            extract_libs('system', [(arm64, 'system/lib64', ['libsync']), (arm, 'system/lib', names32_system)])
            finish(BUILD / 'libs-graphics.sha256', expected)


def codec_flags(sdk):
    lab = sdk / 'lab'
    includes = [lab / 'c2' / folder / 'include' for folder in ('core', 'vndk', 'components/base')]
    includes += [lab / 'deps' / name for name in 'utils binderutils base cutils foundation graphics hardware headers log'.split()]
    args = ['--target=aarch64-linux-android34', '-include', str(lab / 'abi.h'), '-nostdlib++',
            f'-L{lab}/vendor', '-Wl,--as-needed', '-lc++', '-l:android.hardware.media.c2@1.2.so',
            '-fno-rtti', '-fno-exceptions', *(f'-I{p}' for p in [*includes, sdk / 'inc'])]
    sdk.mkdir(parents=True, exist_ok=True)
    rsp = sdk / 'android16-arm64.rsp'
    rsp.write_text(shlex.join(args) + '\n')
    return rsp
