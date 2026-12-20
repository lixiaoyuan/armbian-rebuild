# Android 16 vendor 组件

在 Linux x86_64 构建机的 `packages/` 目录运行，**不需要完整 AOSP 源码树**。默认使用独立 NDK 交叉编译，所有源码、镜像和工具链均有固定版本及 SHA-256 校验。

## 主机依赖

Debian/Ubuntu 示例：

```sh
sudo apt-get install build-essential python3 make git curl unzip tar e2fsprogs \
  cmake ninja-build meson pkg-config bison libexpat1-dev docker.io
```

- `e2fsprogs` 提供 `debugfs`，用于只读提取已校验 Android 镜像中的平台库，无需 root 挂载。
- `docker` 仅用于 Weston；如本机为 Debian 13 arm64 可改用 `WESTON_BUILDER=native`。
- 无需创建 `config.local.mk`。需要限制并发、复用已有 NDK 或本地镜像时，参考 [config.local.mk.example](config.local.mk.example)。

## 准备本地镜像

默认独立构建只从本地读取以下两个 ZIP，缺失时会列出下载链接和放置路径并停止。已有文件可以直接复用，无需解压或提交 Git。

- [lineage-23.2-20260313-MAINLINE-waydroid_tv_arm64-vendor.zip](https://sourceforge.net/projects/waydroid-atv/files/images/vendor/waydroid_tv_arm64/lineage-23.2-20260313-MAINLINE-waydroid_tv_arm64-vendor.zip/download)
- [lineage-23.2-20260315-GAPPS-waydroid_tv_arm64-system.zip](https://sourceforge.net/projects/waydroid-atv/files/images/system/waydroid_tv_arm64/lineage-23.2-20260315-GAPPS-waydroid_tv_arm64-system.zip/download)

在虚拟机的仓库根目录执行 `mkdir -p packages/downloads`，将两份 ZIP 按原名上传到 `packages/downloads/`。本机仓库根目录已有的同名文件也可直接使用。每份镜像优先使用显式指定的 `ANDROID_VENDOR_ZIP` 或 `ANDROID_SYSTEM_ZIP`，未指定时依次查找仓库根目录、`packages/downloads/`。选中的文件必须通过清单中的 SHA-256 校验。单独构建 Weston 无需这两个文件。

## 一键构建

```sh
cd /path/to/armbian-rebuild
make -C packages release
```

首次执行会自动下载并校验 NDK、MPP 等其余依赖，在 `packages/build/` 编译，最后打包、校验并部署到 `userpatches/extensions/`。

也可分步执行：

```sh
make -C packages download    # 校验本地镜像并下载其余依赖
make -C packages doctor      # 检查主机工具与可选路径
make -C packages android     # MPP、Codec2、minigbm 32/64、Waydroid HWC
make -C packages linux       # Weston
make -C packages pack verify # 生成并校验发布包
make -C packages deploy      # 替换扩展目录中的发布包
```

## 固定输入

| 组件 | 来源与版本 |
|---|---|
| MPP | Rockchip MPP `9b56348cc61393c84662e6d6dd78feae67773a36`，`make mpp` 使用 NDK arm64 API 34 |
| Android NDK | Google NDK r27c，默认缓存于 `downloads/android-ndk-r27c` |
| Android 16 平台库与头文件 | `userpatches/extensions/rkx-atv/manifest.json` 指定的固定 vendor/system 镜像（提取）；仓库 `mk/aosp/` 内的精简 AOSP 头文件快照与 `mk/include/` 兼容声明 |
| Codec2 | 本仓库 `c2-rkmpp/`；编译参数根据 NDK、下载头文件和平台 ABI 自动生成 |
| minigbm | Waydroid `lineage-23.2` 固定提交，应用 `minigbm/patches/`，交叉编译 ARM64 与 ARM32 |
| Waydroid HWC | Waydroid `ce61fbc895d1` 固定提交，应用 `waydroid-hwc/patches/` |
| 图形静态依赖 | libffi 3.4.4、libdrm 2.4.114、libxkbcommon 1.5.0、Wayland 1.23.0、wayland-protocols 1.31，由主机工具交叉编译 |
| Weston | `weston_14.0.2.orig.tar.xz`，应用 `weston-nv15/patches/`，在容器中构建 |

`packages/mk/include/` 与 `packages/mk/aosp/` 仅保存编译所需的固定头文件与少量平台私有 ABI 兼容声明（如 Waydroid HIDL、Android 生成类）；平台动态库从校验镜像只读提取，不依赖构建机上残留的手工环境。

## `config.local.mk` 可选项

不创建该文件即可构建。常用覆盖项：

```makefile
JOBS := 8
# ANDROID_NDK_HOME := /opt/android-ndk-r27c
# ANDROID_VENDOR_ZIP := /path/to/vendor.zip
# ANDROID_SYSTEM_ZIP := /path/to/system.zip
# C2_CXX := /path/to/clang++
# C2_FLAGS := /path/to/android16-arm64.rsp
# ANDROID_BUILD_SCRIPT := /path/to/build-service.sh
```

若已有完整 Android 16 源码树，可显式设置 `ANDROID_BUILDER := soong` 并配置 `ANDROID_TOP`、`ANDROID_LUNCH`、`MINIGBM_SRC`、`WAYDROID_HWC_SRC`、`C2_CXX`、`C2_FLAGS`，沿用旧 Soong 路径；默认独立构建不受影响。

## 维护与缓存

- `make clean` 删除 `build/` 和 `dist/`，保留 `downloads/`。
- `make distclean` 会删除整个 `downloads/`，包括手动上传的 ZIP。请在本机保留原件。
- 校验失败时，镜像 ZIP 需手动替换。其他自动下载的缓存可删除后重新构建。
- 更换平台或工具链后先执行 `make clean`。构建成功只验证 ELF 架构、依赖和打包，不替代目标设备的注册与解码验收；参见 [NV15 验收说明](../docs/P4-NATIVE-10BIT-NV15.md)。
