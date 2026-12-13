# 构建 Armbian：选版本、下载、校验

[返回首页](../README.md) · [已装好？直接使用 Android TV](WAYDROID.md)

## 先选版本

只需要服务器就选 `server`。想接电视并运行 Android，就选 **`atv`**；它也保留服务器功能，但不含 Android 镜像本身。想一次拿到两种独立镜像才选 `both`。

| Actions 选项 | 下载时认准文件名中的 | 包含内容 |
|---|---|---|
| `server`（默认） | `-Server-` | CLI、Mesa、Weston 和 GPU 工具 |
| `atv` | `-ATV-` | Server 加 PipeWire、LXC、Waydroid 和 `atv` 命令 |
| `both` | `-Server-` 和 `-ATV-` | 两份镜像，**不是**双系统镜像，不含实验版 |

## 获取镜像

**已有 Release：** 在 GitHub 仓库的 Releases 页面，下载所需版本的 `.img.xz` 和对应的 `.img.xz.sha256`。日常使用不要选 `Experimental` 或预发布。

**自己构建：** 打开 GitHub → Actions → **D3588 Armbian** → Run workflow，选择分支和上表中的 `variant`，再点 Run workflow。成功后可在任务页 Artifacts 下载。若拿到的是 GitHub 外层 ZIP，先解出其中的 `.img.xz` 和 `.sha256`。`both` 中一项失败时，成功的那项仍可在 Artifacts 找到，待全部成功才发布 Release。

文件名格式为 `D3588-Trixie-<版本>-6.18.67-<提交前8位>-<run_id>.<attempt>.img.xz`。每个版本有单独的 Artifact 和 Release 标签。按文件名配对，不要混用其他构建的校验文件。

## 写入前先校验

在 Windows 下载目录用 PowerShell 执行，核对输出的 Hash 与对应 `.sha256` 文件第一列一致，大小写不影响结果。

```powershell
Get-FileHash .\*.img.xz -Algorithm SHA256
Get-Content .\*.img.xz.sha256
```

Linux 在同一目录执行 `sha256sum -c *.img.xz.sha256`。校验失败就停止。写入前备份已有系统，确认目标介质；本页不提供覆盖 eMMC 的命令。首次启动、完成 Armbian 用户设置后，转到 [硬件检查](HARDWARE.md)。电视版再看 [Android 首次导入](WAYDROID.md)。

---

## 维护者参考：实验版本与构建机制

`experimental-R1` 增加两组 RKVDEC 和 IOMMU，用 RAM 存放 RCB；`experimental-R2` 在 R1 上增加 SRAM 池；`experimental-A1` 仅在原树上补 AV1 IOMMU。三者各自生成预发布镜像，均不是稳定版，**没有自动回退**。不要刷入唯一 eMMC。先读 [实验边界与独立介质要求](../dts/D3588-P21-offline/README.md)。

[工作流](../.github/workflows/build-armbian.yml) 分别签出 `armbian/build` 的 main 和 `armbian/os`，合并 userpatches，以 `compile.sh build opi5plus` 构建。打包先检查 XZ 和内核名，再重命名和重算 SHA-256。发布作业单独使用 `contents: write`。上游和 Backports 会变化，不保证跨日期逐字节复现。

[构建参数](../userpatches/config-opi5plus.conf) 指向 `tag:v6.18.67`。[板级扩展](../userpatches/extensions/custom-lz-dtb/custom-lz-dtb.sh) 默认复制预编译 DTB。实验版只在一次性构建副本写入 `candidate.name` 和对应 DTB。升级内核或基线前检查 [校验报告](../dts/D3588-P21-offline/validation.txt)、`dts/STABLE.sha256`、符号引用、候选产物、`preflight.sh` 和命名规则。

Linux 仓库根目录运行 `bash tools/ci/test.sh`，需要 bash、rsync、xz、Python 3 和 coreutils。该测试不联网、不操作板子，覆盖版本选择、DTB 安装钩子、ATV 文件布局、模拟镜像命名和错误 ZIP 拒绝路径。它没有执行真实 chroot 安装或整机编译。
