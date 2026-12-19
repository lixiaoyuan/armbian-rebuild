# Weston 14.0.2 ARM64 预编译

## 在 Linux 虚拟机生成

在仓库根目录运行。需要 GNU Make、Python 3.10+、Bash、curl 和 sha256sum。工具会自动选择以下环境。

- **Debian 13 ARM64** 直接在本机编译。先执行 `sudo apt-get update` 和 `xargs -a packages/weston-nv15/dependencies.txt sudo apt-get install -y`。
- **其他 Linux 主机** 使用 Docker 构建 Debian 13 ARM64 环境。x86_64 虚拟机需支持 ARM64 容器，先用 `docker run --rm --platform linux/arm64 debian:trixie-slim uname -m` 确认输出 `aarch64`。`doctor-linux` 只检查 Docker 服务与基础命令。

```sh
make -C packages doctor-linux
make -C packages release-linux JOBS=4
(cd userpatches/extensions/d3588-graphics && sha256sum -c weston-nv15-arm64.tgz.sha256)
```

首次运行下载 Debian 源码并按固定 SHA-256 校验，Docker 会准备开发依赖。后续复用 `packages/downloads/` 和 Docker 分层缓存。源码、补丁、构建脚本和依赖定义未变且上次产物仍在时跳过编译。若更换工具链，请先执行 `make -C packages clean`，它也会清除 Android 的本地输出。可在 `packages/config.local.mk` 指定 `WESTON_BUILDER := docker` 强制使用容器。

## 通过 GitHub Actions 生成

将代码放到支持 ARM64 Linux runner 的仓库，手动运行 [Prebuild Weston NV15](../.github/workflows/prebuild-weston.yml)。下载产物后把 ZIP 中的 `.tgz` 和 `.tgz.sha256` 两个文件解压到 `userpatches/extensions/d3588-graphics/`，在该目录执行 `sha256sum -c weston-nv15-arm64.tgz.sha256`，再将两者一起提交。该工作流只上传制品，不会推送到仓库。普通 Armbian 工作流不编译 Weston。
