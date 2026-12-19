# D-3588 组件构建

镜像只使用 `userpatches/extensions/` 中已发布的运行包。首次切换时已有 Android 包，可以只生成 Weston。以下命令均从仓库根目录运行。

```sh
make -C packages doctor-linux
make -C packages release-linux
```

首次生成前请阅读 [Linux 构建要求](LINUX.md)。发布完成后将 `userpatches/extensions/rkx-graphics/` 下的 `weston-nv15-arm64.tgz` 和 `weston-nv15-arm64.tgz.sha256` 一起提交，Server 和 ATV 就能复用。缺少任一文件会停止镜像安装。此流程只移除了 Weston 源码编译，Armbian 和系统软件包仍有各自的下载需求。

## 常用命令

| `make -C packages` 后接 | 作用 |
|---|---|
| `help`、`doctor` | 列出命令、检查两侧环境。也可分别使用 `doctor-linux` 和 `doctor-android` |
| `download` | 缓存 Weston 和 MPP 源码。单独下载用 `download-linux` 或 `download-android` |
| `mpp`、`c2-rkmpp`、`minigbm`、`waydroid-hwc`、`weston-nv15` | 编译指定组件。Codec2 依赖 MPP |
| `android`、`linux`、`all` | 编译到 `dist/android/vendor/` 或 `dist/linux/opt/weston-nv15/` |
| `pack` | 使用两侧已有输出生成 `dist/release/` 中的两个包和配套 SHA-256 文件 |
| `verify` | 复核两个包的摘要、目录结构、关键文件、ELF 架构和 Android XML |
| `deploy` | 验证两包后按文件替换到扩展目录，内容相同则跳过。不会触发编译或改写板端 |
| `release-linux`、`release-android` | 单独构建、打包、校验和部署一侧，保持另一侧不变 |
| `release` | 构建并发布两侧。Android 默认使用固定输入的独立交叉编译，无需完整 AOSP 或 `config.local.mk`，见 [Android 构建要求](ANDROID.md) |
| `test` | 使用现有 Android 包和模拟 Weston 文件做离线回归，不改实际发布目录 |
| `clean`、`distclean` | 删除 `packages/build/` 和 `packages/dist/`。后者还会清除 `packages/downloads/` |

## 虚拟机与宿主机分开使用

若虚拟机挂载同一个仓库，运行 `release-linux` 或 `release` 即可。若是独立检出，运行 `all` 再运行 `pack`，将整个 `packages/dist/release/` 拷回相同版本的仓库，运行 `make -C packages deploy`。只传 Weston 时可复制 `release-linux` 已经更新的两个扩展文件。`config.local.mk` 是可选覆盖，下载缓存、编译中间目录和 `dist/` 均不入库。

| 来源 | 镜像输入 | 生效时机 |
|---|---|---|
| [Weston 补丁](weston-nv15/patches/weston-14-nv15.patch) | `rkx-graphics/weston-nv15-arm64.tgz` | [镜像安装](../userpatches/extensions/rkx-graphics/install-weston-nv15.py)时校验并解压到 `/opt/weston-nv15` |
| [Codec2](c2-rkmpp/)、MPP、[minigbm](minigbm/patches/)、[HWC](waydroid-hwc/patches/) | `rkx-atv/vendor-nv15-overlay.tgz` | 构建时校验和预置，首次 `sudo atv import DIR` 时写入 Waydroid overlay |

打包和部署不验证真实设备的驱动、Android 平台 ABI 或 HDMI 输出。发布新组合前按 [P4 实机记录](../docs/P4-NATIVE-10BIT-NV15.md) 复测，保留能配套工作的 HWC 和 Weston 版本。
