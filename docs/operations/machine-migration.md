<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# 换机数据迁移 — 什么必须搬、怎么搬

系统层由 `./apply.scm init`/`guix-center rebuild` 复刻，用户态由 `guix-center home` 与 `guix-center mutable-stow deploy package=all` 复刻。**剩下的都不在配置里**：密钥、登录态、唯一副本数据。本文把它们分成三类，给每条可执行命令。

配套：[`machine-provision.md`](machine-provision.md)（从裸盘到可登录）、[`../systems/secrets.md`](../systems/secrets.md)（密文管理）。

## 0. 三类清单

| 类别 | 判据 | 处理方式 |
| ---- | ---- | -------- |
| **必须搬** | 丢了不可再生：密钥、唯一副本数据、未推送仓库 | 迁移前一次性打包/推送 |
| **建议搬** | 可再生但重建成本高：登录态、游戏存档、容器卷 | 按需 rsync |
| **不搬** | 缓存与可重下载物：`~/.cache`、steamapps、flatpak 应用本体、工具链 | 新机重新生成 |

## 1. 迁移前：旧机收尾

```sh
# 1) 仓库本身必须是完整副本（当前仓库常有未推送提交）
cd <Guix-configs> && git status -sb && git log --oneline @{u}..HEAD

# 2) 所有个人仓库盘点未推送提交（在 ~/Projects 下逐个检查）
for d in ~/Projects/*/*/.git ~/Projects/*/.git; do
  repo="${d%/.git}"
  [ -d "$repo" ] || continue
  n=$(git -C "$repo" rev-list --count @{u}..HEAD 2>/dev/null || echo "no-upstream")
  [ "$n" != "0" ] && printf '%s: %s\n' "$repo" "$n"
done

# 3) 知识库补远程（kb-backup 配了远程会自动推）
git -C ~/Documents/Org remote add origin <私有仓库地址>
git -C ~/Documents/Org push -u origin main
```

## 2. 密钥：一个口令包

```sh
# 旧机（会提示设置口令；口令与文件分开保存）
secrets export-keyring ~/keyring-$(hostname -s).tar.age

# 新机（先 guix-center mutable-stow deploy package=tools/secrets，再导入）
secrets import-keyring ~/keyring-<host>.tar.age
secrets list                      # 验证 age 公钥就位
secrets decrypt oo7-keyring >/dev/null && echo "私钥可用"
```

包内容：`~/.local/share/keys/age`、`~/.ssh`、`~/.gnupg`、`~/.android/adbkey*`、`~/.local/share/atuin/key`、`~/.windows-serial`、`~/.authinfo.gpg`、`~/.mylogin.cnf`、`~/.local/share/secrets`。

冲突处理：默认拒绝覆盖并列出冲突项；确认后加 `--force`，脚本会先备份到 `~/.keyring-backup-<时间戳>/`。

> **age 私钥是单点**：仓库里全部 `.age` 密文（oo7 钥匙环、sudo 密码、WiFi 信任名单、WiFi 热点凭据等）都只能用它解。导出后把口令包放进与口令分离的介质（如 KeePass 经 Syncthing 同步到手机）。

## 3. WiFi：首次开机即联网

```sh
# 旧机（需要 root 读 NM 连接文件）
sudo secrets wifi-capture                      # 生成 wifi-connections.age
git add dotfiles/mutable/tools/secrets/.local/share/secrets-encrypted/wifi-connections.age

# 装机时（Live 环境，对目标盘渲染连接）
SECRETS_PRIVATE_KEY=/path/to/age \
  secrets wifi-render /mnt/etc/NetworkManager/system-connections
```

渲染出的 `.nmconnection` 为 600；新机首次开机由 NetworkManager 自动读取，无需 `nmtui` 手输。

## 4. 数据：按清单 rsync

路径以本机实际布局为准，`--info=progress2` 便于观察进度。

| 数据 | 路径 | 体量参考 | 说明 |
| ---- | ---- | -------- | ---- |
| 知识库 | `~/Documents/Org` | 小 | 优先走 git，不要 rsync 整个目录 |
| 个人仓库 | `~/Projects` | 大 | 先全部 `git push`；未推送的再 rsync |
| Windows VM | `/var/lib/libvirt/images/*.qcow2` | 4.9G+ | 唯一副本，只能整盘拷贝 |
| Waydroid | `/var/lib/waydroid`、`~/.local/share/waydroid` | GB 级 | 应用与 GApps 状态在里面 |
| Wine/Bottles | `~/.local/share/wine`、`~/.var/app/com.usebottles.bottles` | GB 级 | 游戏存档在 `drive_c` |
| Minecraft | `~/.local/share/PrismLauncher/instances` | GB 级 | 存档不可重下，mod 可重下 |
| 游戏本体 | `/data/Games` | 大 | 免安装/汉化类通常带存档 |
| 微信文件 | `~/Documents/xwechat_files` | GB 级 | 聊天记录在 Flatpak 沙箱内 |
| 文档与媒体 | `~/Documents`、`~/Pictures`、`~/Videos`、`~/Music` | 大 | 排除缓存与 `.Trash-*` |

示例：

```sh
rsync -aH --info=progress2 \
  --exclude '.Trash-*' --exclude 'node_modules' --exclude '.cache' \
  ~/Documents/ ~/Pictures/ user@newhost:/data/DATA/Home/Guix/
```

## 5. 登录态：重登还是整搬

| 应用 | 建议 | 理由 |
| ---- | ---- | ---- |
| QQ / 微信 / 飞书 / 钉钉 / Telegram | 扫码重登 | 设备绑定，整搬常触发风控 |
| 浏览器（Chromium/Zen） | 整搬 profile | 书签、扩展、密码库都在；cookies 部分失效需重登 |
| Steam | 重登 | 游戏可重下，云存档自动同步 |
| Minecraft | 整搬 `accounts.json` | 正版 token 与实例绑定 |
| Syncthing | 重新授权 | 设备身份由协议生成，不能拷贝 |

Flatpak 应用本体不要搬：新机按 `files/flatpak/README.md` 从 `files/flatpak/apps.list` 批量安装，登录态在 `~/.var/app/` 下按需搬。

## 6. 验收

迁移完成后按 [`machine-provision.md`](machine-provision.md) §8 逐条勾选，另外补三条：

- [ ] `secrets list` 与 `secrets decrypt oo7-keyring` 正常
- [ ] 旧机 `git rev-list --count @{u}..HEAD` 全部为 0（没有只存在于旧机的提交）
- [ ] 抽查三个唯一副本数据：VM 能启动、游戏存档能读、知识库最新提交在新机可见
