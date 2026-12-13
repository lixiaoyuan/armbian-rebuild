# D-3588：无桌面 GPU 加速与 HDMI 全屏

`d3588-graphics` 为 Liontron D-3588 的 Debian 13（Trixie）ARM64 Server 镜像提供 Mesa 硬件加速（P1.1）和 Weston 全屏环境（P1.2）。不安装完整桌面、Waydroid 或 Android 镜像，不设置图形自启，也不修改内核或设备树。

## 构建

在 GitHub Actions 中手动运行 `Build Armbian for Orange Pi 5 Plus`，选择 `server` 或 `both`。只有 Server 任务加载此扩展；GNOME 任务保持原样。项目以 `orangepi5-plus` 为构建基板，D-3588 设备树由 `custom-lz-dtb` 提供。

扩展在目标根文件系统中安装 Weston、Mesa、EGL、GBM、OpenGL ES 和 Vulkan 检测工具。Mesa 组件统一从 `trixie-backports` 选取，以实测的 26.1.6 为版本基线，不锁死补丁版本。若构建环境缺少 Backports，安装脚本会临时添加 Debian 签名源，退出时删除该临时配置。实际版本以构建日志为准。

## 在板上启动

连接 HDMI-A-1，在本地活动 TTY 用普通用户登录，确认有权访问 `video` 和 `render` 设备，然后运行：

```sh
d3588-weston
```

启动器根据 `/dev/dri/by-path/platform-display-subsystem-card` 选择 Rockchip 显示控制器，不写死 `card1`。系统配置位于 `/etc/xdg/weston/waydroid.ini`，使用 kiosk-shell，目标模式为 1920×1080 @ 60 Hz。未启动客户端时可能只显示空白背景。

## 新镜像验收

保持 Weston 运行，用同一普通用户通过 SSH 执行：

```sh
export XDG_RUNTIME_DIR=/run/user/$(id -u)
export WAYLAND_DISPLAY=wayland-0
eglinfo -B -p wayland
vulkaninfo --summary
weston-simple-egl -f
```

Wayland 的 OpenGL ES 渲染器应显示 `Mali-G610 MC4 (Panfrost)`，Vulkan 应列出 `panvk`。同时列出 `llvmpipe` 并不表示当前正在使用软件渲染。观察 HDMI 全屏动画和帧率；按 Ctrl+C 停止测试，再在本地 TTY 按 Ctrl+C 退出 Weston。

这些检查只验证宿主机图形链路，不代表 Android 容器或视频硬件解码已通过验证。
