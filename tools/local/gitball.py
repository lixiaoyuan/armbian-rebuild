"""Prefetch verified GHCR git tarballs into the Linux bind-mounted Armbian cache."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess as sp
import sys
import time

kind, framework, cache = sys.argv[1:]
repo, folder, filename = {
    'uboot': ('u-boot-git', 'u-boot', 'u-boot-complete.git.tar'),
    'kernel': ('kernel-git', 'kernel', 'linux-complete.git.tar'),
    'shallow': ('kernel-git-shallow-6.18', 'kernel', 'linux-shallow-6.18.git.tar'),
}[kind]
name = 'armbian/shallow/' + repo
url = 'https://ghcr.io/v2/' + name
curl = ['curl', '-q', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
        '-fsSL', '--connect-timeout', '15', '--speed-time', '45', '--speed-limit', '1024']


def get_json(endpoint, *options):
    return json.loads(sp.check_output(curl + ['--retry', '3', '--max-time', '45', *options, endpoint]))


def auth():
    key = get_json('https://ghcr.io/token?service=ghcr.io&scope=repository:'+name+':pull')['token']
    return ['-H', 'Authorization: Bearer ' + key]


def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for buf in iter(lambda: f.read(1024*1024), b''):
            h.update(buf)
    return h.hexdigest()


manifest = get_json(url+'/manifests/latest', *auth(), '-H', 'Accept: application/vnd.oci.image.manifest.v1+json')
layer, = [x for x in manifest['layers'] if x.get('annotations', {}).get('org.opencontainers.image.title') == filename]
sha = layer['digest'].removeprefix('sha256:')
size = int(layer['size'])
if not re.fullmatch('[a-f0-9]{64}', sha) or size <= 0:
    sys.exit('GHCR 清单无效')
parts = Path(cache) / sha
parts.mkdir(parents=True, exist_ok=True)
target = Path(framework)/'cache/git-bundles'/folder/filename
chunk = 8 * 1024**2
count = (size + chunk - 1)//chunk
print(f'{filename}: {size} bytes; sha256:{sha}', flush=True)
if target.exists():
    if target.is_symlink() or digest(target) != sha:
        sys.exit(f'现有 tar 与清单不匹配，未覆盖。请先将 {target} 移出缓存再重试')
    print('已有完整 tar，校验通过')
    sys.exit()


def download(i):
    start = i * chunk
    length = min(size-start, chunk)
    path = parts/str(i)
    path.touch()
    for attempt in range(7):
        pos = path.stat().st_size
        if pos == length:
            return
        if pos > length:
            raise ValueError('分段超长：'+str(path))
        header = parts/f'{i}.header'
        with path.open('ab') as f:
            result = sp.run(curl + auth() + ['-D', str(header), '--max-time', '350',
                            '--max-filesize', str(length-pos), '-r', f'{start+pos}-{start+length-1}',
                            url+'/blobs/sha256:'+sha], stdout=f)
        expected = f'content-range: bytes {start+pos}-{start+length-1}/{size}'
        if expected not in header.read_text('latin1').lower().splitlines():
            os.truncate(path, pos)
        header.unlink(missing_ok=True)
        if path.stat().st_size == length:
            print(f'分片 {i+1}/{count} 完成', flush=True)
            return
        if result.returncode:
            time.sleep(min(2**attempt, 15))
    raise RuntimeError(f'分片 {i} 下载未完成，保留断点，请重试')


archive = parts/'archive.tmp'
if not archive.exists() or digest(archive) != sha:
    with ThreadPoolExecutor(max_workers=5) as pool:
        list(pool.map(download, range(count)))
    with archive.open('wb') as out:
        for i in range(count):
            out.write((parts/str(i)).read_bytes())
    if digest(archive) != sha:
        parts.rename(parts.with_name(sha+'.bad-'+str(time.time_ns())))
        sys.exit('SHA256 不符，分片已隔离，请重试')
sp.run(['tar', '-tf', archive], stdout=sp.DEVNULL, check=True)
# Docker may have created the bundle directory as root. Never change the cache owner.
if not target.parent.exists():
    try:
        target.parent.mkdir(parents=True)
    except PermissionError:
        sp.run(['sudo', 'mkdir', '-p', target.parent], check=True)
archive.chmod(0o644)
try:
    os.link(archive, target)
except PermissionError:
    sp.run(['sudo', 'ln', archive, target], check=True)
if digest(target) != sha:
    sys.exit('缓存校验失败')
archive.unlink()
for i in range(count):
    (parts/str(i)).unlink(missing_ok=True)
print('已校验并写入:', target)
