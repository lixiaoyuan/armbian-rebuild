# Android 16 vendor 组件

在 Linux x86_64 编译虚拟机的 `packages/` 目录运行。需要 Python 3、GNU Make、Git、CMake、Ninja、Google NDK r27c 和已能完成 `lunch` 的 Waydroid Android TV 16 源码树。产品必须同时支持 arm64 与 32 位 ARM。请使用专用工作树，图形构建会在其中应用并保留补丁。

## 配置

在 `config.local.mk` 中按虚拟机实际位置填写，建议使用绝对路径。`ANDROID_LUNCH` 填写该树实际可用的完整产品组合。下面的路径与产品名均为占位示例。

```make
ANDROID_NDK_HOME := /opt/android-ndk-r27c
ANDROID_TOP := /work/waydroid
ANDROID_LUNCH := your-product-release-userdebug
C2_CXX := /work/toolchain/bin/clang++
C2_FLAGS := /work/codec2/android16-arm64.rsp
# MINIGBM_SRC := $(ANDROID_TOP)/external/minigbm
# WAYDROID_HWC_SRC := $(ANDROID_TOP)/hardware/waydroid
# MPP_SRC := $(CURDIR)/downloads/mpp
# ANDROID_BUILD_SCRIPT := /work/codec2/build-service.sh
```

```sh
make doctor-android
make download-android
make android JOBS=8
```

`doctor-android` 检查命令及路径是否存在，不能验证平台 ABI、编译参数或产品组合。`download-android` 只缓存 [Rockchip MPP](https://github.com/rockchip-linux/mpp/tree/9b56348cc61393c84662e6d6dd78feae67773a36)，复用时要求 HEAD 为 `9b56348cc61393c84662e6d6dd78feae67773a36`。已有检出不会自动重置。Android 平台、NDK 和图形源码由虚拟机提供。

## 分项编译

| 命令 | 输入与输出 |
| --- | --- |
| `make mpp` | 用 NDK `arm64-v8a`、API 34 和 CMake/Ninja 构建 `mpi_dec_test` 及其依赖，将生成的 `libmpp.so` 与同一 NDK 的 `libc++_shared.so` 放入 `lib64/`。 |
| `make c2-rkmpp` | 依赖 `mpp`。编译 `lib64/libcodec2_rkmpp.so` 及 `bin/hw/android.hardware.media.c2-rkmpp-service`，安装本仓库的 init、VINTF 和媒体 XML 配置，共五项。 |
| `make minigbm` | 在 [WayDroid-ATV/android_external_minigbm](https://github.com/WayDroid-ATV/android_external_minigbm/tree/lineage-23.2) 的 `lineage-23.2` 源码根目录应用 [NV15 补丁](minigbm/patches/minigbm-nv15.patch)，运行 `m libminigbm_gralloc_gbm_mesa`，收集 `lib/` 和 `lib64/` 两个版本。 |
| `make waydroid-hwc` | 在 [waydroid/android_hardware_waydroid](https://github.com/waydroid/android_hardware_waydroid/tree/ce61fbc895d1) 的 `ce61fbc895d1` 源码根目录应用 [HWC 补丁](waydroid-hwc/patches/waydroid-hwc-nv15.patch)，运行 `m hwcomposer.waydroid`，收集 `lib64/hw/hwcomposer.waydroid.so`。 |

两个图形目录须分别是 `ANDROID_TOP` 下产品实际使用的 Git 仓库根目录。脚本先检查补丁是否已经完整应用，遇到旧补丁或冲突会停止，需自行处理工作树。两个 Soong 构建会串行运行。若产品输出目录或模块名不同，请先核对当前产品与上述源码版本。

## Codec2 平台参数

默认入口使用 [android.py](mk/android.py) 的 `build_codec2`。`C2_FLAGS` 是由 Clang 读取的响应文件，工作目录是 [c2-rkmpp](c2-rkmpp/)。请从匹配的 Android 16 arm64 vendor 编译环境提取目标三元组、sysroot、平台宏、系统头文件与生成头文件目录、平台库搜索目录及 libc++ 运行时选项。只提供 NDK 无法解析 `SimpleC2Component.h`、`C2AllocatorGralloc.h` 等平台私有头。请勿在响应文件写入 `-c`、源文件、`-o` 或其他构建的对象文件。内置命令负责指定 MPP 头、项目源码、共享库依赖和输出位置。

若已有专用 VM 编译脚本，可配置可执行文件 `ANDROID_BUILD_SCRIPT` 替代 `C2_CXX` 和 `C2_FLAGS`。调用约定如下。

```sh
"$ANDROID_BUILD_SCRIPT" c2-rkmpp "$C2_SOURCE" "$MPP_SRC" "$VENDOR" "$STAGE"
```

第 2 至第 5 个参数均为绝对路径。脚本需使用第 2 个参数内的 `Component.cpp`、`Copy.cpp`、`Decoder.cpp` 构建组件库，使用 `Service.cpp`、`Store.cpp` 构建服务。MPP 头位于第 3 个参数下的 `inc/`，新编译的库位于第 4 个参数下的 `lib64/libmpp.so`。脚本须在本次新建的第 5 个目录内写入 `lib64/libcodec2_rkmpp.so` 和 `bin/hw/android.hardware.media.c2-rkmpp-service`，失败时返回非零。配置文件由外层安装。

`make android` 汇总十项文件至 `dist/android/vendor/`。每个目标先检查自身输出完整性与 ARM ELF 架构，再写入该目录。更换平台或工具链后先清理旧构建目录。构建过程不读取镜像中的旧覆盖包。[Service.cpp](c2-rkmpp/Service.cpp) 依赖 Android 16 的 HIDL 1.2 对象布局，编译成功后仍需在目标系统验证服务注册和解码，参见 [NV15 验收说明](../docs/P4-NATIVE-10BIT-NV15.md)。
