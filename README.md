# D3588｜ATV 刷机后安装 Android TV

GitHub Actions 只提供 `server` 和 `atv`。以下步骤适用于刚刷好的 **`atv` 镜像**。它已预装 Waydroid 和 `atv` 管理工具，只缺 Android TV 的 system 和 vendor 镜像。无需再用 `apt` 安装，也不用手动执行 `waydroid init`。

## 1. 在板子上准备接收目录

接好 HDMI，完成 Armbian 首次设置，用第一个普通用户登录。运行：

```bash
id
hostname -I
df -h "$HOME" /etc
mkdir -p "$HOME/atv"
sudo atv status
```

记下用户名和局域网 IP。确认 `id` 显示 UID 为 `1000`，用户属于 `video`、`render` 和 `audio` 组。两个 ZIP 共约 1 GiB，上传后 `/etc` 所在分区还需至少 4 GiB 空闲空间，另留空间给 Android 数据。

看到 `Not initialized` 就继续。已初始化的板子不用重新上传或导入，直接启动即可。

## 2. 在 Windows PowerShell 上传两个 ZIP

把示例中的 `armbian` 和 `192.168.5.132` 换成上一步的用户名和 IP。保留两个 ZIP 的原文件名，**不要解压**。

```powershell
Set-Location 'D:\Github\armbian-rebuild'
$board = 'armbian@192.168.5.132'
scp .\lineage-23.2-20260313-MAINLINE-waydroid_tv_arm64-vendor.zip .\lineage-23.2-20260315-GAPPS-waydroid_tv_arm64-system.zip "${board}:atv/"
```

按提示输入板子用户的密码。等两个文件都传完，再回到板子终端。无需开启 root SSH。

## 3. 在板子上导入并启动

用刚才接收文件的同一用户执行：

```bash
sudo atv import "$HOME/atv" && sudo atv start
sudo atv status
```

`atv import` 会校验两个 ZIP、解压镜像并离线初始化 Waydroid。看到 `Container: RUNNING` 后，在电视上完成 Android TV 首次设置。

默认手动启动。以后重启板子只需执行 `sudo atv start`，无需再次导入。若启动失败，用 `sudo atv log` 查看日志。
