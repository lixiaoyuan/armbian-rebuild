"""Verify the two pinned local ZIPs; initialize a fresh ATV system only."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
MANIFEST = json.loads((HERE / 'manifest.json').read_text())
WORK = Path('/var/lib/waydroid')
ROOT = Path('/etc/waydroid-extra')
IMAGES = ROOT / 'images'
CODECS = WORK / 'overlay/vendor/etc/media_codecs.xml'
MARK = ROOT / '.d3588-pending'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def unpack(source, target=None):
    for key in ('system', 'vendor'):
        info = MANIFEST[key]
        name = key + '.img'
        src = source / info['file']
        require(src.is_file() and not src.is_symlink(), f'Missing regular file: {src}')

        # 散列和解压使用同一份临时副本，避免校验后源文件被替换。
        with tempfile.TemporaryFile(dir=target) as snapshot, src.open('rb') as stream:
            digest = hashlib.sha256()
            while chunk := stream.read(1024 * 1024):
                digest.update(chunk)
                snapshot.write(chunk)
            require(digest.hexdigest() == info['sha256'], f'Incorrect SHA-256: {src}')

            snapshot.seek(0)
            with zipfile.ZipFile(snapshot) as archive:
                require(archive.namelist() == [name], 'Unexpected ZIP members')
                entry = archive.getinfo(name)
                require(
                    entry.file_size == info['size']
                    and not stat.S_ISLNK(entry.external_attr >> 16),
                    name,
                )
                with archive.open(entry) as image:
                    if target is None:
                        # 仅校验时也要读到末尾，才能触发 ZIP 的 CRC 检查。
                        while image.read(1024 * 1024):
                            pass
                    else:
                        with (target / name).open('xb') as out:
                            shutil.copyfileobj(image, out, 1024 * 1024)
            print(f'{name}: SHA-256, size and CRC OK')


def initialize():
    # --resume 只接续已放好两份镜像的导入，初始化完成前保留标记。
    require(MARK.is_file(), 'Not a pending D3588 import')
    for key in ('system', 'vendor'):
        require((IMAGES / (key + '.img')).stat().st_size == MANIFEST[key]['size'], 'Incomplete image set')
    subprocess.run(['waydroid', 'init', '-i', str(IMAGES), '-s', 'GAPPS'], check=True)
    require((WORK / 'waydroid.cfg').is_file(), 'Waydroid did not initialize')

    # 重试时允许复用内容相同的覆盖文件，避免覆盖用户修改。
    CODECS.parent.mkdir(parents=True, exist_ok=True)
    if CODECS.exists():
        require(CODECS.read_bytes() == (HERE / CODECS.name).read_bytes(), 'Existing codec overlay differs')
    else:
        with CODECS.open('xb') as out:
            out.write((HERE / CODECS.name).read_bytes())
        CODECS.chmod(0o644)
    MARK.unlink()
    print('Ready. Connect HDMI and run sudo atv start. Autostart stays off.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path, nargs='?')
    parser.add_argument('--verify', action='store_true')
    parser.add_argument('--resume', action='store_true')
    args = parser.parse_args()
    require(
        args.resume != bool(args.directory) and not (args.resume and args.verify),
        'Supply a ZIP directory OR --resume',
    )
    if args.verify:
        return unpack(args.directory)

    # 仅校验无需提权。写入镜像前先排除并发导入和正在运行的服务。
    # 仅 Linux 板端写入流程需要文件锁，离线校验可在构建机运行。
    import fcntl

    require(os.geteuid() == 0, 'Run with sudo')
    os.environ['PATH'] = '/usr/sbin:/usr/bin:/sbin:/bin'
    with open('/run/d3588-import.lock', 'a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        for unit in ('d3588-atv', 'waydroid-container'):
            state = subprocess.check_output(
                ['systemctl', 'show', '-p', 'ActiveState', '--value', unit],
                text=True,
            ).strip()
            require(state in ('inactive', 'failed'), 'Stop ' + unit + ' before import')

        if args.resume:
            return initialize()

        for p in (IMAGES, WORK / 'waydroid.cfg', CODECS, MARK):
            require(not os.path.lexists(p), f'Refusing to overwrite {p}')
        ROOT.mkdir(exist_ok=True)
        require(shutil.disk_usage(ROOT).free >= 4 * 1024**3, 'Need 4 GiB free for import, plus Android data')

        # 在同一文件系统内暂存，两个 ZIP 都通过校验后再一次性重命名目录。
        with tempfile.TemporaryDirectory(dir=ROOT) as tmp:
            stage = Path(tmp) / 'images'
            stage.mkdir(mode=0o700)
            unpack(args.directory, stage)
            stage.rename(IMAGES)
        MARK.touch(exist_ok=False)
        initialize()


if __name__ == '__main__':
    main()
