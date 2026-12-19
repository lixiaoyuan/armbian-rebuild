# D3588 本地构建命令

> Server 和 ATV 共用[预编译 Weston](../packages/README.md)。首次构建前确认图形扩展已有 `weston-nv15-arm64.tgz` 和同名 `.sha256`。缺少时先在 Linux 虚拟机执行 `make -C packages release-linux`，或使用独立的 Prebuild Weston NV15 工作流。镜像构建不会下载 Weston 源码。

在 Linux x86_64 主机上，用有 sudo 权限的普通用户进入项目根目录。不要对整个脚本使用 sudo。旧版已接管的机器直接使用下面的命令，不再运行旧目录中的 `resume-atv.sh`。本地入口不上传镜像，也不触发 GitHub Actions。

```bash
cd ~/armbian-rebuild
bash build-local.sh help
bash build-local.sh status
bash build-local.sh atv    # 或 bash build-local.sh server，只选一个
```

## 命令速查

以下命令都接在 `bash build-local.sh` 后面。在 Linux 已设置执行权限时也可用 `./build-local.sh`。

| 命令 | 作用 |
|---|---|
| `help`、`-h`、`--help` | 显示中文帮助，不需要联网。 |
| `status` | 查看接管路径、代理模式、上游版本、当前阶段、缓存占用、磁盘余量和最近镜像。 |
| `atv` | 使用当前项目补丁构建带 ATV 扩展的镜像。 |
| `server` | 构建不启用 ATV 扩展的镜像。无参数默认此项。 |
| `resume` | 恢复未完成任务。准备阶段会重做准备；编译阶段复用已准备的配置并重新调用框架；打包阶段只重试打包。不是逐指令续跑。 |
| `cancel` | 放弃中断任务的记录，保留文件。不会停止运行中的进程；需要先在原终端中断并等待清理完成。 |
| `proxy http://主机:端口` | 保存本机代理，后续命令自动加载。不要在地址内写密码。 |
| `proxy off` / `proxy env` | 清除本地入口进程的代理变量 / 恢复继承终端变量。不会修改系统、Docker 守护进程或全局 Git 配置。 |
| `fetch uboot` | 检查 U-Boot 源码树标记；未就绪则预取 Git tar。构建前会自动检查此项。 |
| `fetch kernel` / `fetch shallow` | 分别预取完整内核 Git 包或 6.1 浅历史包。只在框架请求对应文件时使用，不必都下。 |
| `update` | 拉取 `armbian/os` 的 main，保持 `armbian/build` 固定。不更新本项目，不启动编译。 |
| `rollback` | 恢复最近成功构建使用的 `armbian/os` 提交。框架和本项目保持当前版本。 |
| `clean` | 只清理包装脚本的临时克隆和旧配置暂存目录。不删除原始配置备份、下载分片、框架缓存、日志、镜像或任务记录。 |
| `adopt 目录名` | 仅首次使用，接管 `build/` 下已有成功工作区；传目录名而非绝对路径。该目录被当作成功基线，不会重新验证是否能启动。 |

## 新机器或迁移

从主线 6.18.67 切到 BSP 时，先确认本项目已包含迁移提交 `ec2eb20`，再执行 `bash build-local.sh status`。若仍有旧任务，等原进程停止后用 `bash build-local.sh cancel` 清除记录，重新运行 `server` 或 `atv`。`update` 和 `rollback` 只调整 `armbian/os`，不能切换本项目的内核路线，也不操作板上的系统。刷机与回退见[迁移说明](../README.md#迁移与后续计划)。

建议使用 Ubuntu 24.04 或已具备 Docker 的 Debian 12，预留约 100 GB 空间，使用 Python 3.10+。Debian 12 上应确保当前用户可以执行 `docker ps`。首次构建可能通过 `sudo ./compile.sh requirements` 安装依赖，需能访问软件源、GitHub 和 GHCR。

```bash
sudo apt update
sudo apt install -y git sudo rsync device-tree-compiler xz-utils python3 curl wget ca-certificates tar
```

全新环境直接执行 `atv` 或 `server`。两个版本使用同一套固定目录：

```text
build/
├── armbian/           官方 armbian/build，编译入口 compile.sh
│   ├── cache/         官方缓存，含 Git 源码树、rootfs、ccache 等
│   ├── output/        官方输出，含 debs、images 和 logs
│   └── userpatches/   每次新构建生成的配置
├── os/                官方 armbian/os，提供基础配置
└── local/             本地状态、代理、下载分片及备份
dist/                  项目最终镜像和 SHA256 校验文件
```

`state.json` 的 `workspace` 相对 `build/` 解析，`.` 表示上述固定布局。`pins.build` 在新构建时自动迁移到 [与 CI 一致的 Armbian 框架](https://github.com/armbian/build/commit/fd4edc24285d3374fc99206a52dd77239f78fa8a)。旧任务或项目提交、配置、构建脚本已变化时，`resume` 会拒绝续建。先用 `cancel` 清除任务记录，再运行 `server` 或 `atv`。

旧版兼容：已接管的旧工作区仍按原路径使用。仅在没有固定工作区、也没有任务记录时，才可用 `bash build-local.sh adopt atv-时间戳.随机串` 原地接管旧版成功目录（不搬迁）。切勿让旧脚本和新入口并行操作同一目录。

## 缓存和恢复

两版共用一套上游 checkout、源码、rootfs、deb 与编译缓存，串行执行。每次新构建从 `os/userpatches` 和项目 `userpatches` 重新生成配置，使用相同的 CI 测试、扩展选择与打包规则。第一次替换的配置保存在 `build/local/original-userpatches`，残留输出移到 `build/local/previous-images/`。修改项目配置后应开始新构建；已有中断任务先 `cancel`。不要把需要保留的改动只写在框架生成目录里。

如果网络中断，先 `status`，再 `resume`。如果日志点名 `linux-complete.git.tar`，先 `fetch kernel`；若是 `linux-shallow-6.1.git.tar`，先 `fetch shallow`。预取使用 HTTP/1.1、5 路并发、8 MiB 分片，按官方清单 SHA256 区分断点，校验整包和 tar 后再写入缓存。若清单变化，旧分片不能拼到新版里。该功能只覆盖上述 Git 包，不接管所有 APT、Docker 或 ORAS 下载。下载和缓存需在同一文件系统。

本地固定构建框架和 OS 配置，内核跟随 `armbian/linux-rockchip` 的 `rk-6.1-rkr7.2` 分支。容器、软件源和 GHCR 的 latest 仍可能变化。框架可能直接复用预编译包，不保证每次都执行内核增量编译。升级上游失败时，先 `cancel` 放弃失败任务，再 `rollback`，然后重新发起构建。

最终文件位于 `dist/版本-任务号/`，包含 `.img.xz` 与 `.img.xz.sha256`。在对应目录执行 `sha256sum -c *.sha256` 校验。仅接受 `vendor` 6.1.x，补丁号取自实际镜像名。脚本状态与代理只保存在被 Git 忽略的 `build/local/` 中。
