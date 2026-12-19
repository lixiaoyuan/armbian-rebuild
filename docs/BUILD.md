# D3588 Armbian 构建与发布

> Server 和 ATV 共用[预编译 Weston](../packages/README.md)。首次构建前确认图形扩展已有 `weston-nv15-arm64.tgz` 和同名 `.sha256`。缺少时先在 Linux 虚拟机执行 `make -C packages release-linux`，或使用独立的 Prebuild Weston NV15 工作流。镜像构建不会下载 Weston 源码。

在 GitHub Actions → D3588 Armbian → Run workflow 中每次选择一个变体。`server` 提供 CLI，`atv` 额外安装 Waydroid，刷机后按[首次安装说明](../README.md)上传并导入两个 ZIP。两者均使用 Debian 13 Trixie、Rockchip vendor 6.1.x 和 `rk3588-lz-d3588-bsp61.dtb`，DTB 直接启用 Panthor。回退需要刷回完整旧镜像。

CI 和[本地构建](local-build.md)使用同一个 [Armbian 构建框架提交](https://github.com/armbian/build/commit/fd4edc24285d3374fc99206a52dd77239f78fa8a)。框架为 `orangepi5-plus` 选择 `armbian/linux-rockchip` 的 `rk-6.1-rkr7.2`，内核补丁号随分支更新。配置启用 headers 和 `armbian-firmware-full`，供 AIC8800 DKMS 与 Panthor CSF 固件使用。板端用 `uname -r` 核对内核（例如 `6.1.172-vendor-rk35xx`），用 `cat /boot/d3588-kernel-commit` 核对源码提交。

构建前在项目根目录运行 `bash tools/ci/test.sh`。离线检查需要 Linux、Bash、Python 3、rsync、xz-utils、device-tree-compiler（含 `dtc`）。该检查使用临时目录和小型模拟镜像，完整镜像编译及[真机验收](HARDWARE.md)需另行执行。

打包只接收一个匹配 `_Orangepi5-plus_trixie_vendor_6.1.x.img.xz` 的镜像。Armbian 在镜像名里单列 `vendor`，版本号来自内核包的 `Source` 字段。工作流检查 xz 完整性，按北京时间生成如 `D3588-Trixie-Server-6.1.172-20261216.img.xz` 的文件，并在发布前复核 SHA-256。下载镜像与同名 `.sha256` 后，在同一目录运行 `sha256sum -c *.img.xz.sha256`。
