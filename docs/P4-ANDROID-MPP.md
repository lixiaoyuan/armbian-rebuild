# P4 · Android TV 硬解实验

[路线图](../ROADMAP.md) · [Linux 验收](HARDWARE.md) · [Waydroid](WAYDROID.md)

2026-12-18，Liontron D-3588，现有 eMMC，Debian 13，`6.1.172-vendor-rk35xx`，Waydroid Android TV 16 arm64。这里只记录探索结果，独立 SD 卡上的 P3 验收仍待完成。

## 原版 MediaCodec

使用 [Probe.java](../tools/android/Probe.java) 和 [run-probe.sh](../tools/android/run-probe.sh)，输入与 Linux 相同的 [H.264 样片](../tools/linux/clips/libx264.mp4)，SHA-256 为 `850007c0654f84721ea6fd3ebcd3b9dbea4a478519d4d1137d91ad5a464aa9d0`。

三次默认选择均为 `c2.ffmpeg.h264.decoder`，640×360，送入 24 帧、输出 24 帧、收到 EOS。包含进程启动的用时分别为 0.626、0.576、0.578 秒。宿主 RKVDEC 总中断维持 24，RGA 维持 1。探针使用 PRIVATE ImageReader Surface，释放输出时没有请求渲染。这里测的是解码输出计数，不能据此判断电视画面或持续播放性能。

`android.hardware.media.c2-ffmpeg-service` 的 SHA-256 为 `379c881ce3f3f103da31ac92062a92360b80f9ebe95123b40cc37f1995c7359d`。服务 UID 1046、GID 1006、附加组 1026 和 1031，Seccomp 2。已加载 `libavcodec.so` 和 `libffmpeg_utils.so`，未观察到 MPP。容器可见 `system`、`system-uncached`、`reserved` 三个 DMA heap 和 `renderD129`，默认没有 `/dev/mpp_service` 和 `/dev/rga`。宿主 MPP 为 `240:0 root:video 0660`，服务没有 video 组 44。

## 独立 ARM64 实验的复现条件

使用 Google NDK r27c、CMake、Ninja 和 [Rockchip MPP 的固定版本](https://github.com/rockchip-linux/mpp/tree/9b56348cc61393c84662e6d6dd78feae67773a36)。将 `ANDROID_NDK_HOME` 指向 NDK，在 MPP 源码目录执行以下命令。

```sh
cmake -S . -B out -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake" \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DANDROID_ABI=arm64-v8a \
  -DANDROID_PLATFORM=android-34 -DANDROID_STL=system -DCMAKE_BUILD_TYPE=Release \
  -DMPP_PROJECT_NAME=mpp -DVPU_PROJECT_NAME=vpu -DBUILD_TEST=ON
cmake --build out --target mpi_dec_test
```

将 `mpi_dec_test`、`libmpp.so` 和该 NDK sysroot 中 aarch64 的 `libc++_shared.so` 放在同一个临时目录。宿主使用 P3 的 FFmpeg 生成 Annex B 和软件参考。

```sh
ffmpeg -i libx264.mp4 -c:v copy -bsf:v h264_mp4toannexb -f h264 clip.h264
ffmpeg -hwaccel none -c:v h264 -i clip.h264 -fps_mode passthrough -pix_fmt nv12 -f rawvideo ref.nv12
```

`clip.h264` 的 SHA-256 为 `e2ecbe3936ec5f5edd02e79fa3cf1347089dab38426c4e5173bfa313c5fc29c8`。参考 NV12 每帧 345600 字节，共 8294400 字节，SHA-256 为 `7fefacb170a0e5439c4d3a8fb0b9e4e74b0c50f3cff9ee6c43429a8d9cdc5b95`。比较时只取有效像素，排除 stride 填充。

> [!WARNING]
> 本机使用 `lxc-device` 热插拔后出现 `root:root 0640` 节点，容器内 `/dev/null` 打开报 EPERM，删除节点后仍未恢复。重启 `d3588-atv` 后确认 `/dev/null` 可写、Android 启动完成、Mali-G610 正常。不要在运行中的 ATV 上重复热插拔。

## 设备接入和判据

本轮只在停止 ATV 并确认 `waydroid-container` inactive 后，向已备份的 LXC 配置临时加入 `lxc.mount.entry = /dev/mpp_service dev/mpp_service none bind,create=file 0 0`。容器启动后仍为 `240:0 root:44 0660`。独立测试进程 UID 2000、GID 44、无附加组。此身份与原 Codec2 服务有区别。实验退出时停止 ATV，恢复配置并检查原 SHA-256，再启动验证。

在具备上述设备访问条件的 Android 临时目录运行，输入和动态库放在当前目录。

```sh
LD_LIBRARY_PATH="$PWD" ./mpi_dec_test -t 7 -i clip.h264 -o out.nv12 -n 24
```

宿主在解码前后采样，期间保持其他播放器关闭。以下命令从项目根目录执行，先准备好软件参考，解码完成后再取回输出。本机 `lxc-attach` 会改变宿主重定向文件的属主。先将二进制输出写入专用临时文件，再由有权限的用户读取并另存，避免覆盖原始参考文件。

```sh
before=$(python3 -I tools/linux/media.py irq mpp </proc/interrupts)
# 在 Android 内执行上面的解码命令
python3 -I tools/linux/media.py irq mpp "$before" </proc/interrupts
# 取回 out.nv12 后核对固定参考与完整帧序列
echo '7fefacb170a0e5439c4d3a8fb0b9e4e74b0c50f3cff9ee6c43429a8d9cdc5b95  ref.nv12' | sha256sum -c - && cmp ref.nv12 out.nv12
```

## 实测结果与恢复

| 检查项 | 实测 |
| --- | --- |
| 独立 Android MPP | 640×360 H.264，24 帧 NV12，共 8294400 字节。`cmp` 与软件参考完全一致，SHA-256 同上 |
| 宿主 RKVDEC | 48 → 72，增加 24 次 |
| 用时 | 0.092 秒，包含容器命令启动和文件输出。与 Java 探针计时范围不同，不能计算加速比 |
| 日志 | 解码前后宿主内核 `SYSLOG_FACILITY=0` 新增 0 行。采集 Android logcat 的 sudo 管道认证失败，缺少该轮应用日志 |
| 回滚 | LXC 配置 SHA-256 恢复，实验目录和 MPP 挂载已移除。ATV、Waydroid、Weston 均 active，启动完成，`/dev/null` 可写，GLES 为 Mali-G610 MC4 |
| 恢复后复测 | `c2.ffmpeg.h264.decoder` 输出 24 帧并收到 EOS，0.677 秒，RKVDEC 72 → 72，RGA 1 → 1 |

## Codec2 接入决策

[归档的 vendor 清单](archive/P2.4-VENDOR.md)同时声明 HIDL 和 AIDL。恢复后实机 `lshal` 列出 FFmpeg 的 HIDL `IComponentStore/ffmpeg` 1.0、1.1、1.2，`service list` 在 AIDL 下只列出 `IComponentStore/software`。三个 DMA heap 节点均为 `root:44 0777`。优先核对 HIDL 1.2 的服务接口和 Android 16 构建依赖，不能从清单推断 AIDL FFmpeg 已注册。

优先试验可显式选择的独立 AVC 组件，保留原 FFmpeg 服务和默认排序。先核对 vendor 可用的 Codec2 接口、服务注册、设备授权和沙箱约束。仅挂载设备无法给现有服务提供 video 组权限。原服务依赖 `libffmpeg_utils.so` 和配套的 `libavcodec.so`，扩展原组件需先证明 ABI、缓冲区所有权与软件回退兼容。

独立进程输出紧密排列的 NV12 文件只能验证像素。下一步先验证带 stride 的图形缓冲区、DMA-BUF 导入、同步栅栏和 Surface 显示，覆盖 flush、EOS 和重启。最后用普通播放器核对默认组件、实际画面和 IRQ，并在禁用实验组件后复核软件回退。HEVC、VP9 分别验收。
