"""Build deterministic runtime bundles and check them before replacing image inputs."""
import argparse
import gzip
import hashlib
import io
import os
from pathlib import Path, PurePosixPath
import tarfile
import tempfile
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]
BUNDLES = {
    'android': ('d3588-atv', 'vendor-nv15-overlay.tgz'),
    'linux': ('d3588-graphics', 'weston-nv15-arm64.tgz'),
}
VENDOR = {
    'vendor/bin/hw/android.hardware.media.c2-rkmpp-service',
    'vendor/etc/init/android.hardware.media.c2-rkmpp-service.rc',
    'vendor/etc/vintf/manifest/manifest_media_c2_rkmpp.xml',
    'vendor/etc/media_codecs_rkmpp.xml',
    'vendor/lib64/libmpp.so', 'vendor/lib64/libc++_shared.so',
    'vendor/lib64/libcodec2_rkmpp.so', 'vendor/lib64/hw/hwcomposer.waydroid.so',
    'vendor/lib64/libminigbm_gralloc_gbm_mesa.so',
    'vendor/lib/libminigbm_gralloc_gbm_mesa.so',
}
PREFIX = 'opt/weston-nv15/'
LIB = PREFIX + 'lib/aarch64-linux-gnu/'
WESTON = {PREFIX + 'bin/weston', PREFIX + 'bin/modetest', LIB + 'libweston-14.so.0',
          LIB + 'libweston-14/drm-backend.so', LIB + 'libweston-14/gl-renderer.so',
          LIB + 'weston/kiosk-shell.so'}


def validate(kind, data):
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as archive:
        members = archive.getmembers()
        files = {m.name: m for m in members}
        if len(files) != len(members):
            raise ValueError('duplicate archive member')
        if kind == 'android' and files.keys() != VENDOR:
            raise ValueError(f'wrong vendor file list: {files.keys() ^ VENDOR}')
        if kind == 'linux' and not WESTON <= files.keys():
            raise ValueError(f'missing Weston files: {WESTON - files.keys()}')
        for name, member in files.items():
            path = PurePosixPath(name)
            if kind == 'linux' and (not name.startswith(PREFIX) or '..' in path.parts or path.as_posix() != name):
                raise ValueError(f'invalid runtime path: {name}')
            if member.issym() and kind == 'linux':
                target = member.linkname
                dest = files.get(str(path.parent / target))
                if '/' in target or not dest or not dest.isfile():
                    raise ValueError(f'invalid library link: {name} -> {target}')
                continue
            if not member.isfile() or not member.size:
                raise ValueError(f'invalid file: {name}')
            if '/bin/' in name and not member.mode & 0o111:
                raise ValueError(f'not executable: {name}')
            content = archive.extractfile(member)
            if name.endswith('.xml'):
                ElementTree.parse(content)
            elif '/bin/' in name or '.so' in path.name:
                header = content.read(64)
                bits, machine = (1, 40) if name.startswith('vendor/lib/') else (2, 183)
                if (len(header) != 64 or header[:6] != b'\x7fELF' + bytes([bits, 1])
                        or int.from_bytes(header[18:20], 'little') != machine):
                    raise ValueError(f'wrong ARM ELF architecture: {name}')


def pack(kind, base):
    tree = base / ('vendor' if kind == 'android' else PREFIX)
    if not tree.is_dir() or tree.is_symlink():
        raise ValueError(f'missing build output: {tree}')
    buf = io.BytesIO()
    with gzip.GzipFile(fileobj=buf, mode='wb', mtime=0) as stream, tarfile.open(
            fileobj=stream, mode='w', format=tarfile.GNU_FORMAT) as archive:
        for path in sorted(tree.rglob('*')):
            name = path.relative_to(base).as_posix()
            info = tarfile.TarInfo(name)
            if path.is_symlink():
                info.type = tarfile.SYMTYPE
                info.linkname = os.readlink(path)
                archive.addfile(info)
            elif path.is_file():
                info.size = path.stat().st_size
                info.mode = 0o755 if '/bin/' in name else 0o644
                with path.open('rb') as src:
                    archive.addfile(info, src)
            elif not path.is_dir():
                raise ValueError(f'unsupported source: {path}')
    return buf.getvalue()


def replace(path, data):
    if path.is_file() and path.read_bytes() == data:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
        staged = Path(tmp) / path.name
        staged.write_bytes(data)
        staged.chmod(0o644)
        staged.replace(path)
    print('Updated', path)


def process(action, kinds, dist, extensions):
    pending = {}
    for kind in kinds:
        folder, name = BUNDLES[kind]
        release = dist / 'release'
        data = pack(kind, dist / kind) if action == 'pack' else (release / name).read_bytes()
        checksum = f'{hashlib.sha256(data).hexdigest()}  {name}\n'.encode()
        if action != 'pack' and (release / (name + '.sha256')).read_bytes() != checksum:
            raise ValueError(f'checksum mismatch: {name}')
        validate(kind, data)
        if action != 'verify':
            out = release if action == 'pack' else extensions / folder
            pending[out / name] = data
            pending[out / (name + '.sha256')] = checksum
    for path, data in pending.items():
        replace(path, data)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['pack', 'verify', 'deploy'])
    parser.add_argument('kinds', nargs='+', choices=BUNDLES)
    args = parser.parse_args()
    try:
        process(args.action, args.kinds, ROOT / 'dist', ROOT.parent / 'userpatches/extensions')
    except (ValueError, OSError, tarfile.TarError, ElementTree.ParseError) as error:
        parser.error(str(error))
