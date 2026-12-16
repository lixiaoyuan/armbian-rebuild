"""D3588 本地构建。阅读顺序为 main() → dispatch() → LocalBuild.build()。"""
import argparse
import fcntl
import hashlib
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
BUILD_REV = 'fd4edc24285d3374fc99206a52dd77239f78fa8a'
HELP = '''D3588 本地构建 | bash build-local.sh 命令
  atv / server           使用固定版本和共享缓存构建（无参数默认 server）
  resume                 继续最近未完成的任务；编译阶段重新调用框架
  cancel                 放弃未完成任务记录，不删除文件，不停止运行中的进程
  status                 查看版本、缓存、任务、磁盘、最近镜像
  proxy URL|off|env      保存代理地址 / 关闭 / 恢复继承终端环境
  fetch uboot            预取或修复 U-Boot Git 包，支持断点续传
  fetch kernel|shallow   预取完整内核或 6.1 浅历史（按实际需要选择）
  update                 更新 armbian/os 的 main，保持框架锁定
  rollback               恢复最近成功的 OS 配置，保持框架锁定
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


def profile_digest():
    """工作树可能有未提交的补丁，不能只检查 HEAD。"""
    digest = hashlib.sha256(BUILD_REV.encode())
    for directory in ('userpatches', 'tools/ci', 'tools/local', 'dts'):
        for path in sorted((ROOT / directory).rglob('*')):
            if path.is_file() and '__pycache__' not in path.parts:
                digest.update(str(path.relative_to(ROOT)).encode() + b'\0')
                digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


class LocalBuild:
    """一次命令使用的工作区。state 持久化到磁盘，task 是其中尚未完成的任务。"""

    def __init__(self, state, name):
        self.state = state
        self.workspace = BASE / name
        if not self.workspace.resolve().is_relative_to(BASE.resolve()) or self.workspace.is_symlink():
            fail('工作区路径异常')

        # 默认目录叫 armbian，旧工作区叫 build。状态文件统一使用上游仓库名 build。
        self.framework = self.workspace / ('armbian' if self.workspace == BASE else 'build')
        self.repos = {'build': self.framework, 'os': self.workspace / 'os'}
        if any(path.is_symlink() for path in self.repos.values()):
            fail('仓库目录不能是符号链接')
        self.uboot_marker = self.framework / 'cache/git-bare/u-boot/.git/armbian-bare-tree-done-oras'
        self.scratch = STATE / 'scratch'
        self.scratch.mkdir(exist_ok=True)

    def save(self):
        write(CONFIG, json.dumps(self.state, indent=2))

    def start(self, variant):
        sha = run('git', 'rev-parse', 'HEAD', read=True)
        task = dict(variant=variant, id=str(time.time_ns()), sha=sha, phase='prepare', profile=profile_digest())
        self.state['task'] = task
        self.save()
        self.build(task)

    def build(self, task):
        if task.get('profile') != profile_digest() or task['sha'] != run('git', 'rev-parse', 'HEAD', read=True):
            fail('旧任务或项目配置已变化，请 cancel 后重新构建')
        self.init_repositories()
        self.checkout_pinned_versions()

        # phase 记录下一步。每步成功后才保存，连续的 if 让新任务能一次跑完。
        if task['phase'] == 'prepare':
            task['extensions'] = self.prepare_build(task['variant'])
            task['phase'] = 'compile'
            self.save()

        if task['phase'] == 'compile':
            self.compile_image(task['extensions'])
            task['phase'] = 'package'
            self.save()

        if task['phase'] != 'package':
            fail(f"未知构建阶段：{task['phase']}")
        output = self.package_image(task)
        self.finish_build(task, output)

    def prepare_build(self, variant):
        """复用 CI 的配置脚本，先在临时目录生成补丁，再替换工作区配置。"""
        if not self.state.get('ready'):
            run('sudo', './compile.sh', 'requirements', cwd=self.framework)
            self.state['ready'] = True
            self.save()
        run('bash', 'tools/ci/test.sh')
        staging_dir = Path(tempfile.mkdtemp(prefix='stage-', dir=self.scratch))
        (staging_dir/'compile.sh').touch()
        patches = staging_dir/'userpatches'
        run('rsync', '-a', str(self.repos['os']/'userpatches')+'/', str(patches)+'/')
        profile = staging_dir/'profile.txt'
        run('bash', 'tools/ci/prepare.sh', variant, staging_dir,
            env=dict(os.environ, GITHUB_OUTPUT=str(profile)))
        extensions = next(
            line.removeprefix('extensions=')
            for line in profile.read_text().splitlines() if line.startswith('extensions=')
        )
        self.install_patches(patches, staging_dir)
        return extensions

    def install_patches(self, patches, staging_dir):
        if (self.framework/'userpatches').is_symlink():
            fail('拒绝替换符号链接')
        if (self.framework/'userpatches').exists():
            original = STATE/'original-userpatches'
            (self.framework/'userpatches').rename(staging_dir/'previous' if original.exists() else original)
        patches.rename(self.framework/'userpatches')

    def compile_image(self, extensions):
        # 编译中断后重新调用框架，由框架决定哪些缓存可以复用。
        # 每次进入编译阶段（含续建）都移开旧镜像，避免打包时混入残留产物。
        images = self.framework/'output/images'
        if images.is_symlink():
            fail('拒绝替换符号链接')
        if images.exists() and any(images.iterdir()):
            backup = STATE/'previous-images'/str(time.time_ns())
            backup.parent.mkdir(exist_ok=True)
            images.rename(backup)
        images.mkdir(parents=True, exist_ok=True)
        self.fetch('uboot')
        run('./compile.sh', 'build', 'opi5plus', 'BOARD=orangepi5-plus', 'BRANCH=vendor',
            'RELEASE=trixie', 'KERNEL_CONFIGURE=no', 'BUILD_DESKTOP=no', 'BUILD_MINIMAL=no',
            'EXPERT=yes', 'SHARE_LOG=no', 'ENABLE_EXTENSIONS='+extensions,
            'COMPRESS_OUTPUTIMAGE=sha,img,xz', cwd=self.framework)

    def package_image(self, task):
        DIST.mkdir(exist_ok=True)
        output = DIST / (task['variant']+'-'+task['id'])
        images = self.framework/'output/images'
        if output.exists():
            self.recover_package(output, images, task['variant'])
        if not output.exists():
            run('bash', 'tools/ci/package.sh', task['variant'], images, output,
                env=dict(os.environ, GITHUB_SHA=task['sha'], GITHUB_RUN_ID=task['id'],
                         GITHUB_RUN_ATTEMPT='1', GITHUB_OUTPUT=str(STATE/'packages.txt')))
        return output

    def recover_package(self, output, images, variant):
        """打包中断时镜像可能已经移走。只在产物唯一时补全并验证校验文件。"""
        files = list(output.glob('*.img.xz'))
        if not any(output.iterdir()):
            output.rmdir()
        elif len(files) == 1 and not list(images.glob('*.img.xz')):
            label = 'Server' if variant == 'server' else 'ATV'
            if files[0].is_symlink() or not re.fullmatch(rf'D3588-Trixie-{label}-6\.1\.\d+-\d{{8}}\.img\.xz', files[0].name):
                fail(f'与当前 BSP 任务不匹配：{files[0]}')
            run('xz', '-t', files[0])
            check = Path(str(files[0])+'.sha256')
            if not check.exists() or not check.stat().st_size:
                write(check, run('sha256sum', files[0].name, cwd=output, read=True))
            run('sha256sum', '-c', check.name, cwd=output)
        else:
            fail(f'请先检查已有产物：{output}')

    def finish_build(self, task, output):
        self.state.update(success=self.versions(), last=task['variant'])
        del self.state['task']
        self.save()
        print('构建完成:', output)

    def git(self, repo, *args):
        return run('git', *args, cwd=self.repos[repo], read=True)

    def versions(self):
        return {r: self.git(r, 'rev-parse', 'HEAD') for r in REPOS}

    def init_repositories(self):
        if 'pins' in self.state:
            self.pin_framework()
            return
        self.workspace.mkdir(exist_ok=True)
        for repo in REPOS:
            dest = self.repos[repo]
            if not dest.exists():
                clone_dir = Path(tempfile.mkdtemp(prefix='clone-', dir=self.scratch))
                run('git', 'clone', '--depth', '1', '--branch', 'main',
                    f'https://github.com/armbian/{repo}.git', clone_dir)
                clone_dir.rename(dest)
        self.state['workspace'] = str(self.workspace.relative_to(BASE))
        self.state['pins'] = self.versions()
        self.pin_framework()
        self.keep_versions(self.state['pins'])
        self.save()

    def pin_framework(self):
        if self.state['pins']['build'] == BUILD_REV:
            return
        self.git('build', 'fetch', '--depth=1', 'origin', BUILD_REV)
        self.keep_versions({'build': BUILD_REV})
        self.state['pins']['build'] = BUILD_REV
        self.state['ready'] = False
        self.save()

    def keep_versions(self, pins):
        # 为固定版本保留引用，避免 Git 垃圾回收后无法回退。
        for repo, sha in pins.items():
            self.git(repo, 'update-ref', 'refs/d3588/'+sha, sha)

    def checkout_pinned_versions(self):
        for repo in REPOS:
            if self.git(repo, 'status', '--porcelain', '--untracked-files=no'):
                fail(f'{repo} 有本地修改，先备份并处理后再试')
            pin = self.state['pins'][repo]
            if self.git(repo, 'rev-parse', 'HEAD') != pin:
                self.git(repo, 'checkout', '--detach', pin)

    def fetch(self, kind):
        if kind == 'uboot' and self.uboot_marker.is_file():
            print('U-Boot Git 树已就绪，跳过下载')
            return
        run(sys.executable, '-I', 'tools/local/gitball.py', kind, self.framework, STATE/'downloads')

    def status(self, mode):
        print('目标: vendor 6.1.x / armbian/build', BUILD_REV)
        print('框架:', self.framework, '\nOS:', self.repos['os'], '\n代理:', mode, '\n任务:', self.state.get('task', '无'))
        for key in ('pins', 'success'):
            print('下次构建' if key == 'pins' else '成功版本', self.state.get(key, '尚未记录'))
        print('可用空间: %.1f GiB' % (shutil.disk_usage(ROOT).free / 2**30))
        for path in (self.framework/'cache', self.framework/'output/debs', STATE/'downloads', DIST):
            if path.is_dir():
                du = sp.run(['du', '-sh', path], capture_output=True, text=True)
                print(du.stdout.strip(), '（仅可读部分）' if du.returncode else '')
        print('U-Boot Git 树:', '就绪' if self.uboot_marker.is_file() else '未检测到完成标记')
        images = sorted(DIST.glob('*/*.img.xz'), key=lambda p: p.stat().st_mtime)
        if images:
            print('最近镜像:', images[-1])

    def adopt(self, name):
        if not (self.framework/'compile.sh').is_file() or not (self.repos['os']/'userpatches').is_dir():
            fail('没有找到完整的 build 和 os')
        pins = self.versions()
        self.keep_versions(pins)
        self.state.update(workspace=name, pins=pins.copy(), success=pins, ready=True, last=name.split('-')[0])
        self.pin_framework()
        self.save()

    def update(self):
        # pins 决定下一次构建的版本，success 保留最近成功版本供 rollback 使用。
        self.init_repositories()
        self.git('os', 'fetch', '--depth=1', 'origin', 'main')
        pins = {'build': BUILD_REV, 'os': self.git('os', 'rev-parse', 'FETCH_HEAD')}
        self.keep_versions(pins)
        self.state.update(pins=pins, ready=False)
        self.save()
        print('下次使用:', pins)

    def rollback(self):
        if not self.state.get('success'):
            fail('暂无成功版本')
        self.init_repositories()
        self.state.update(pins={'build': BUILD_REV, 'os': self.state['success']['os']}, ready=False)
        self.save()
        print('下次使用:', self.state['pins'])

    def clean(self):
        for item in self.scratch.iterdir():
            if item.name.startswith(('stage-', 'clone-')) and not item.is_symlink():
                shutil.rmtree(item)
        print('已清理临时目录；缓存和镜像未删除')


def dispatch(cmd, arg):
    state = json.loads(CONFIG.read_text()) if CONFIG.exists() else {}
    mode = PROXY.read_text().strip() if PROXY.exists() else 'env'
    if cmd == 'proxy':
        proxy(arg)
        write(PROXY, arg)
        print('代理模式:', arg)
        return
    proxy(mode)
    # 兼容旧版工作区；新构建默认直接使用 build 目录。
    default_workspace = 'local/work' if (STATE / 'work/build/.git').is_dir() else '.'
    name = arg if cmd == 'adopt' else state.get('workspace', default_workspace)
    if cmd == 'adopt' and (state or not re.fullmatch(r'(atv|server)-[\w.-]+', name)):
        fail('只能首次接管 build/ 下的 atv-* 或 server-* 工作区')
    if cmd == 'adopt' and ((BASE/'armbian').exists() or (BASE/'os').exists()):
        fail('已存在固定工作区，不能重复接管')
    local = LocalBuild(state, name)
    if cmd == 'status':
        local.status(mode)
    elif cmd == 'adopt':
        local.adopt(name)
        local.status(mode)
    elif cmd == 'fetch':
        local.init_repositories()
        local.fetch(arg)
    elif cmd == 'resume':
        if not state.get('task'):
            fail('没有未完成任务，请使用 atv 或 server 开始新构建')
        local.build(state['task'])
    elif cmd == 'cancel':
        state.pop('task', None)
        local.save()
        print('已清除未完成任务记录，文件保留')
    elif state.get('task'):
        fail('存在未完成任务，请先 resume；放弃任务请使用 cancel（保留缓存）')
    elif cmd == 'clean':
        local.clean()
    elif cmd == 'update':
        local.update()
    elif cmd == 'rollback':
        local.rollback()
    else:
        local.start(cmd)


def parse_args():
    parser = argparse.ArgumentParser(add_help=False, usage='bash build-local.sh help')
    parser.add_argument('cmd', nargs='?', default='server', choices='server atv status resume cancel clean proxy fetch adopt update rollback'.split())
    parser.add_argument('arg', nargs='?')
    if sys.argv[1:] in (['help'], ['-h'], ['--help']):
        print(HELP)
        sys.exit()
    args = parser.parse_args()
    cmd, arg = args.cmd, args.arg
    needs_argument = cmd in ('adopt', 'proxy', 'fetch')
    if needs_argument != (arg is not None):
        parser.error('参数错误，使用 help 查看命令')
    if cmd == 'fetch' and arg not in ('uboot', 'kernel', 'shallow'):
        parser.error('fetch uboot|kernel|shallow')
    if os.geteuid() == 0 and cmd != 'status':
        fail('请使用普通用户运行，不要 sudo 整个脚本')
    return cmd, arg


def main():
    cmd, arg = parse_args()
    STATE.mkdir(parents=True, exist_ok=True)
    # 整条命令持有锁，只有 status 允许在另一个任务运行时读取状态。
    with (STATE / 'lock').open('a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            if cmd != 'status':
                fail('另一项本地操作正在运行')
            print('后台任务正在运行')
        try:
            dispatch(cmd, arg)
        except KeyboardInterrupt:
            fail('已中断。运行 status 检查进度，使用 resume 恢复未完成构建。')
        except (OSError, sp.CalledProcessError) as err:
            fail(f'操作失败：{err}；请用 status 检查状态')


if __name__ == '__main__':
    main()
