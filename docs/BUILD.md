# 构建与产物

[工作流](../.github/workflows/build-armbian.yml) 手动触发。构建阶段只读仓库，独立签出 `armbian/build` 的 main 和 `armbian/os`，合并上游与本项目的 userpatches，使用 `compile.sh build opi5plus`。采用显式步骤是为了在上传 Release 之前先改名并重算校验。构建完成后由单独的发布作业使用 `contents: write`。`both` 的一条构建失败时，已成功的一条可在 Actions 下载，等待构建全部成功再发布。

文件名格式是 `D3588-Trixie-<版本>-6.18.67-<提交前8位>-<run_id>.<attempt>.img.xz`。版本是 `Server`、`ATV`、`Experimental-R1`、`Experimental-R2` 或 `Experimental-A1`。每个版本独立 Artifact、独立 Release 标签和同名 `.img.xz.sha256`。下载 Actions 的 ZIP 后，先解出文件；在同一目录执行 `sha256sum -c *.img.xz.sha256`。Windows 可用 `Get-FileHash .\*.img.xz -Algorithm SHA256` 与对应校验文件比较。仅上传本次重命名的 XZ 和校验文件，不发布原始 Android、日志、构建目录或旧校验文件。

稳定模式只读取 `userpatches/extensions/custom-lz-dtb/rk3588-lz-d3588.dtb`。实验模式仅向该次框架工作副本写入 `candidate.name` 和所选完整 DTB，保留原 DTB，但**没有自动回退机制**。新增实验 DTB 前检查 [校验报告](../dts/D3588-P21-offline/validation.txt)。原 DTB 有意更新时，须重审 `dts/STABLE.sha256`、候选基线、符号引用及全部实验产物，不能只跳过校验。

内核配置指向 `tag:v6.18.67`。上游框架、包和 Backports 仍会变动，工作流记录上游提交和软件版本，不保证跨日期逐字节复现。输出文件数量不为一、内核名不符或 XZ 自检失败时停止打包。升级内核需同步调整脚本、板级适配、`preflight.sh` 和发布命名。

Linux 下从仓库根目录执行 `bash tools/ci/test.sh`。需要 bash、rsync、xz、Python 3 和 coreutils；该测试不联网，不操作板子。测试在临时目录检查五种构建选择、实际 DTB 安装钩子、ATV 文件布局、模拟镜像重命名和损坏 ZIP 拒绝路径。chroot 安装由桩替代，不是完整 Armbian 编译。真实 ARM64 运行和开机行为需另行验收。
