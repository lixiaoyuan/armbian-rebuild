"""Local D3588 build driver. Run from the project root via build-local.sh."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import subprocess as sp
import sys
import tempfile
import time

ROOT = Path.cwd()
BASE = ROOT / 'build'
STATE = BASE / 'local'
CONFIG = STATE / 'state.json'
PROXY = STATE / 'proxy.txt'
DIST = ROOT / 'dist'
REPOS = ('build', 'os')
HELP = '''D3588 本地构建 | bash build-local.sh 命令
  atv / server           使用固定版本和共享缓存构建（无参数默认 server）
  resume                 继续最近未完成的任务；编译阶段重新调用框架
  cancel                 放弃未完成任务记录，不删除文件，不停止运行中的进程
  status                 查看版本、缓存、任务、磁盘、最近镜像
  proxy URL|off|env      保存代理地址 / 关闭 / 恢复继承终端环境
  fetch uboot            预取或修复 U-Boot Git 包，支持断点续传
  fetch kernel|shallow   预取完整内核或 6.18 浅历史（按实际需要选择）
  update                 获取上游 main，更新下次构建版本，不启动编译
  rollback               选择最近一次成功使用的上游版本
  clean                  仅清理旧配置快照和临时文件，保留下载分片、镜像和缓存
  adopt 目录名           接管 build/ 下已有的成功工作区（仅首次）
  help / -h / --help     显示本说明；详见 docs/local-build.md
'''


def fail(msg):
    raise SystemExit(msg)


def run(*args, cwd=ROOT, read=False, env=None):
    result = sp.run(args, cwd=cwd, check=True, text=True, env=env,
                    stdout=sp.PIPE if read else None)
    return result.stdout.strip() if read else None


def write(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, mode='w', delete=False) as f:
        f.write(data + '\n')
    os.replace(f.name, path)


def save():
    write(CONFIG, json.dumps(state, indent=2))


def git(repo, *args):
    return run('git', *args, cwd=repos[repo], read=True)


def versions():
    return {r: git(r, 'rev-parse', 'HEAD') for r in REPOS}


def proxy(value):
    if value == 'env':
        return
    if value != 'off' and (not re.fullmatch(r'https?://[a-zA-Z0-9.-]+:[0-9]{1,5}', value)
                           or not 1 <= int(value.rsplit(':', 1)[1]) <= 65535):
        fail('代理格式：http://主机:端口，不含密码')
    for name in ('http_proxy', 'https_proxy', 'all_proxy', 'ftp_proxy'):
        for key in (name, name.upper()):
            os.environ.pop(key, None)
            if value != 'off' and name in ('http_proxy', 'https_proxy'):
                os.environ[key] = value
    no = os.getenv('no_proxy') or os.getenv('NO_PROXY') or 'localhost,127.0.0.1'
    os.environ.update(no_proxy=no, NO_PROXY=no)


def status():
    print('框架:', fw, '\nOS:', repos['os'], '\n代理:', mode, '\n任务:', state.get('task', '无'))
    for key in ('pins', 'success'):
        print('下次构建' if key == 'pins' else '成功版本', state.get(key, '尚未记录'))
    print('可用空间: %.1f GiB' % (shutil.disk_usage(ROOT).free / 2**30))
    for path in (fw/'cache', fw/'output/debs', STATE/'downloads', DIST):
        if path.is_dir():
            du = sp.run(['du', '-sh', path], capture_output=True, text=True)
            print(du.stdout.strip(), '（仅可读部分）' if du.returncode else '')
    print('U-Boot Git 树:', '就绪' if marker.is_file() else '未检测到完成标记')
    images = sorted(DIST.glob('*/*.img.xz'), key=lambda p: p.stat().st_mtime)
    if images:
        print('最近镜像:', images[-1])


def init():
    if 'pins' in state:
        return
    work.mkdir(exist_ok=True)
    for repo in REPOS:
        dest = repos[repo]
        if not dest.exists():
            tmp = Path(tempfile.mkdtemp(prefix='clone-', dir=scratch))
            run('git', 'clone', '--depth', '1', '--branch', 'main',
                f'https://github.com/armbian/{repo}.git', tmp)
            tmp.rename(dest)
    state['workspace'] = str(work.relative_to(BASE))
    state['pins'] = versions()
    keep(state['pins'])
    save()


def keep(pins):
    # Keep detached commits reachable even after fetch and git gc.
    for repo, sha in pins.items():
        git(repo, 'update-ref', 'refs/d3588/'+sha, sha)


def checkout():
    for repo in REPOS:
        if git(repo, 'status', '--porcelain', '--untracked-files=no'):
            fail(f'{repo} 有本地修改，先备份并处理后再试')
        pin = state['pins'][repo]
        if git(repo, 'rev-parse', 'HEAD') != pin:
            git(repo, 'checkout', '--detach', pin)


def fetch(kind):
    if kind == 'uboot' and marker.is_file():
        print('U-Boot Git 树已就绪，跳过下载')
        return
    run(sys.executable, '-I', 'tools/local/gitball.py', kind, fw, STATE/'downloads')


def stage(task):
    run('bash', 'tools/ci/test.sh')
    tmp = Path(tempfile.mkdtemp(prefix='stage-', dir=scratch))
    (tmp/'compile.sh').touch()
    patches = tmp/'userpatches'
    run('rsync', '-a', str(repos['os']/'userpatches')+'/', str(patches)+'/')
    profile = tmp/'profile.txt'
    run('bash', 'tools/ci/prepare.sh', task['variant'], tmp,
        env=dict(os.environ, GITHUB_OUTPUT=str(profile)))
    ext = next(x.split('=', 1)[1] for x in profile.read_text().splitlines() if x.startswith('extensions='))
    images = fw/'output/images'
    if images.is_symlink() or (fw/'userpatches').is_symlink():
        fail('拒绝替换符号链接')
    if images.exists() and any(images.iterdir()):
        backup = STATE/'previous-images'/str(time.time_ns())
        backup.parent.mkdir(exist_ok=True)
        images.rename(backup)
    images.mkdir(parents=True, exist_ok=True)
    if (fw/'userpatches').exists():
        original = STATE/'original-userpatches'
        (fw/'userpatches').rename(tmp/'previous' if original.exists() else original)
    patches.rename(fw/'userpatches')
    task.update(extensions=ext, phase='compile')
    save()


def build(task):
    init()
    checkout()
    if task['phase'] == 'prepare':
        if not state.get('ready'):
            run('sudo', './compile.sh', 'requirements', cwd=fw)
            state['ready'] = True
            save()
        stage(task)
    if task['phase'] == 'compile':
        fetch('uboot')
        run('./compile.sh', 'build', 'opi5plus', 'BOARD=orangepi5-plus', 'BRANCH=current',
            'RELEASE=trixie', 'KERNEL_CONFIGURE=no', 'BUILD_DESKTOP=no', 'BUILD_MINIMAL=no',
            'EXPERT=yes', 'SHARE_LOG=no', 'ENABLE_EXTENSIONS='+task['extensions'],
            'COMPRESS_OUTPUTIMAGE=sha,img,xz', cwd=fw)
        task['phase'] = 'package'
        save()
    DIST.mkdir(exist_ok=True)
    out = DIST / (task['variant']+'-'+task['id'])
    images = fw/'output/images'
    if out.exists():
        # package.sh may already have moved the xz before an interruption.
        files = list(out.glob('*.img.xz'))
        if not any(out.iterdir()):
            out.rmdir()
        elif len(files) == 1 and not list(images.glob('*.img.xz')):
            run('xz', '-t', files[0])
            check = Path(str(files[0])+'.sha256')
            if not check.exists() or not check.stat().st_size:
                write(check, run('sha256sum', files[0].name, cwd=out, read=True))
            run('sha256sum', '-c', check.name, cwd=out)
        else:
            fail(f'请先检查已有产物：{out}')
    if not out.exists():
        run('bash', 'tools/ci/package.sh', task['variant'], images, out,
            env=dict(os.environ, GITHUB_SHA=task['sha'], GITHUB_RUN_ID=task['id'],
                     GITHUB_RUN_ATTEMPT='1', GITHUB_OUTPUT=str(STATE/'packages.txt')))
    state.update(success=versions(), last=task['variant'])
    del state['task']
    save()
    print('构建完成:', out)


parser = argparse.ArgumentParser(add_help=False, usage='bash build-local.sh help')
parser.add_argument('cmd', nargs='?', default='server', choices='server atv status resume cancel clean proxy fetch adopt update rollback'.split())
parser.add_argument('arg', nargs='?')
if sys.argv[1:] in (['help'], ['-h'], ['--help']):
    print(HELP)
    sys.exit()
args = parser.parse_args()
cmd, arg = args.cmd, args.arg
if (cmd in ('adopt', 'proxy', 'fetch')) != (arg is not None):
    parser.error('参数错误，使用 help 查看命令')
if cmd == 'fetch' and arg not in ('uboot', 'kernel', 'shallow'):
    parser.error('fetch uboot|kernel|shallow')
if os.geteuid() == 0 and cmd != 'status':
    fail('请使用普通用户运行，不要 sudo 整个脚本')
STATE.mkdir(parents=True, exist_ok=True)
lock = (STATE/'lock').open('a')
try:
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    if cmd != 'status':
        fail('另一项本地操作正在运行')
    print('后台任务正在运行')
state = json.loads(CONFIG.read_text()) if CONFIG.exists() else {}
mode = PROXY.read_text().strip() if PROXY.exists() else 'env'
if cmd == 'proxy':
    proxy(arg)
    write(PROXY, arg)
    print('代理模式:', arg)
    sys.exit()
proxy(mode)
name = arg if cmd == 'adopt' else state.get('workspace', 'local/work' if (STATE/'work/build/.git').is_dir() else '.')
if cmd == 'adopt' and (state or not re.fullmatch(r'(atv|server)-[\w.-]+', name)):
    fail('只能首次接管 build/ 下的 atv-* 或 server-* 工作区')
work = BASE / name
if not work.resolve().is_relative_to(BASE.resolve()) or work.is_symlink():
    fail('工作区路径异常')
# Keep upstream Git names in state.json; only their local paths differ.
repos = {'build': work/('armbian' if work == BASE else 'build'), 'os': work/'os'}
fw = repos['build']
if any(p.is_symlink() for p in repos.values()):
    fail('仓库目录不能是符号链接')
if cmd == 'adopt' and ((BASE/'armbian').exists() or (BASE/'os').exists()):
    fail('已存在固定工作区，不能重复接管')
marker = fw/'cache/git-bare/u-boot/.git/armbian-bare-tree-done-oras'
scratch = STATE/'scratch'
scratch.mkdir(exist_ok=True)
try:
    if cmd == 'status':
        status()
    elif cmd == 'adopt':
        if not (fw/'compile.sh').is_file() or not (repos['os']/'userpatches').is_dir():
            fail('没有找到完整的 build 和 os')
        pins = versions()
        keep(pins)
        state.update(workspace=name, pins=pins, success=pins, ready=True, last=name.split('-')[0])
        save()
        status()
    elif cmd == 'fetch':
        init()
        fetch(arg)
    elif cmd == 'resume':
        if not state.get('task'):
            fail('没有未完成任务，请使用 atv 或 server 开始新构建')
        build(state['task'])
    elif cmd == 'cancel':
        state.pop('task', None)
        save()
        print('已清除未完成任务记录，文件保留')
    elif state.get('task'):
        fail('存在未完成任务，请先 resume；放弃任务请使用 cancel（保留缓存）')
    elif cmd == 'clean':
        for item in scratch.iterdir():
            if item.name.startswith(('stage-', 'clone-')) and not item.is_symlink():
                shutil.rmtree(item)
        print('已清理临时目录；缓存和镜像未删除')
    elif cmd == 'update':
        init()
        pins = {}
        for repo in REPOS:
            git(repo, 'fetch', '--depth=1', 'origin', 'main')
            pins[repo] = git(repo, 'rev-parse', 'FETCH_HEAD')
        keep(pins)
        state.update(pins=pins, ready=False)
        save()
        print('下次使用:', pins)
    elif cmd == 'rollback':
        if not state.get('success'):
            fail('暂无成功版本')
        state.update(pins=state['success'], ready=False)
        save()
        print('下次使用:', state['pins'])
    else:
        sha = run('git', 'rev-parse', 'HEAD', read=True)
        state['task'] = dict(variant=cmd, id=str(time.time_ns()), sha=sha, phase='prepare')
        save()
        build(state['task'])
except KeyboardInterrupt:
    fail('已中断。运行 status 检查进度，使用 resume 恢复未完成构建。')
except (OSError, sp.CalledProcessError) as err:
    fail(f'操作失败：{err}；请用 status 检查状态')
