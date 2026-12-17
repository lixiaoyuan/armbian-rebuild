# 改动记录

## 2026-12-17 · 本地 ATV 打包记录

已核对 `D3588-Trixie-ATV-6.1.172-20261217.img.xz` 与随包校验文件，SHA-256 为 `bcd39672cbf780358c20ab31bd2e50c74540427f827c7d9aae39815c198c76b7`。该摘要仅对应这一次本地打包。Server 构建结果和两版真机验收均需单独记录。

## 2026-12-16 · 迁移到 Rockchip BSP 6.1

- `ec2eb20` 将两版从 `current` 6.18.67 改为 `vendor` 6.1.x，保留 Trixie 和 Waydroid ATV 16。构建校验内核配置、Panthor 模块、CSF 固件和 BSP DTB，并记录内核源码提交。
- 两版改用 `rk3588-lz-d3588-bsp61.dtb`。跨版本切换和回退使用完整镜像，见[迁移与后续计划](README.md#迁移与后续计划)。
- Linux 视频检查改为 MPP 解码和 RGA 缩放。Android 保留原 FFmpeg 组件和 AVC/HEVC 注册覆盖，未接入 MPP。

## 迁移前 · 主线 6.18.67

早期 R1/R2/A1 为实验候选，后续默认使用 R1。旧版的 [Linux 短片](docs/archive/P2-R1.md)和 [Android 软解](docs/archive/P2.3-ANDROID16.md)结果仅适用于当时环境。P2.4 已交叉编译 Request 独立测试包，未完成板端验证。
