"""Verify and stage the local runtime on the image builder, before entering chroot."""
import hashlib
import io
import os
from pathlib import Path, PurePosixPath
import shutil
import sys
import tarfile
import tempfile


ARCHIVE = Path(__file__).with_name('weston-nv15-arm64.tgz')
PREFIX = PurePosixPath('opt/weston-nv15')


def install(root):
    data = ARCHIVE.read_bytes()
    expected = f'{hashlib.sha256(data).hexdigest()}  {ARCHIVE.name}\n'
    if Path(str(ARCHIVE) + '.sha256').read_text('ascii') != expected:
        raise ValueError(f'checksum mismatch for {ARCHIVE.name}')

    opt = root / 'opt'
    if opt.is_symlink():
        raise ValueError('refusing a linked /opt')
    opt.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=opt) as tmp, tarfile.open(
            fileobj=io.BytesIO(data), mode='r:gz') as archive:
        stage = Path(tmp) / PREFIX.name
        stage.mkdir()
        # Only allow links to regular files in the same directory, after writing all files.
        links = []
        for item in archive:
            name = PurePosixPath(item.name)
            if '..' in name.parts or not name.is_relative_to(PREFIX) or '\\' in item.name:
                raise ValueError(f'unexpected archive path {item.name}')
            dest = stage / name.relative_to(PREFIX)
            dest.parent.mkdir(parents=True, exist_ok=True)
            if item.isdir():
                dest.mkdir(exist_ok=True)
            elif item.isfile() and item.size:
                with dest.open('xb') as out:
                    shutil.copyfileobj(archive.extractfile(item), out)
                dest.chmod(0o755 if item.mode & 0o111 else 0o644)
            elif item.issym() and '/' not in item.linkname and '\\' not in item.linkname:
                links.append((dest, item.linkname))
            else:
                raise ValueError(f'invalid archive entry {item.name}')
        for dest, target in links:
            source = dest.parent / target
            if source.is_symlink() or not source.is_file():
                raise ValueError(f'invalid library link {dest}')
            dest.symlink_to(target)

        for exe in ('weston', 'modetest'):
            if not os.access(stage / 'bin' / exe, os.X_OK) or not (stage / 'bin' / exe).is_file():
                raise ValueError(f'missing executable {exe}')
        lib = stage / 'lib/aarch64-linux-gnu'
        for module in ('libweston-14.so.0', 'libweston-14/drm-backend.so',
                       'libweston-14/gl-renderer.so', 'weston/kiosk-shell.so'):
            if not (lib / module).is_file():
                raise ValueError(f'missing module {module}')
        target = root / PREFIX
        if target.exists():
            shutil.rmtree(target)
        stage.rename(target)


if __name__ == '__main__':
    try:
        install(Path(sys.argv[1]))
    except (OSError, ValueError, tarfile.TarError, EOFError) as error:
        sys.exit(f'Weston NV15 offline installation failed: {error}')
