<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# 新机装机手册 — 从裸盘到可登录系统

本文是**手工步骤**清单，覆盖初始化到 `/mnt` 之前必须由人完成的磁盘准备，以及首次开机后的收尾。仓库不提供自动分区命令：分区与加密一旦写错即不可逆，命令由本文给出、由人执行并逐条核对。

装机分两段：

- **A 段（Live 环境，本文 §1–§5）**：分区 → LUKS → Btrfs 子卷 → 改写机器档案 → `./apply.scm init /mnt`
- **B 段（首次开机后，本文 §6–§8）**：密钥与数据导入 → `guix-center rebuild`、`guix-center home`、`guix-center mutable-stow deploy package=all` → 验收

配套只读检查脚本：`tools/provision-check.sh`（不写盘，只报告差异）。

## 0. 前提与约定

- 机器档案：硬件平台与行为开关在选择器 `machines.scm` 与每机档案 `machines/<host>.scm`；身份与磁盘拓扑在 `information.scm`。**换机改这两个位置，不改 `config.scm`。**
- 拓扑字段被 `tools/rescue-chroot.sh` 与 `tools/linux-setup` 以文本正则解析，必须保持 `(define %xxx "字面量")` 形式。
- 下文用 `<disk>` 表示整块盘（如 `/dev/nvme0n1`），`<esp>`/`<luks>`/`<swap>` 表示分区。每次 `lsblk` 确认后再执行。
- 目标布局与当前机器一致：GPT + ESP(vfat) + LUKS2(其余) + 明文 swap（休眠镜像）。若新机不需要休眠，可省 swap 分区，但要把内核 `resume=` 与档案的 `swap-uuid` 键一并处理。

## 1. 分区

```sh
lsblk -f                      # 确认目标盘与现有数据
sudo sgdisk --zap-all <disk>
sudo sgdisk -n 1:0:+1G   -t 1:ef00 -c 1:ESP  <disk>
sudo sgdisk -n 2:0:+64G  -t 2:8200 -c 2:swap <disk>
sudo sgdisk -n 3:0:0     -t 3:8309 -c 3:root <disk>
```

- ESP 1 GiB：Limine + 内核 + initrd 足够；不要小于 512 MiB。
- swap 大小 ≥ 内存容量才能整机休眠；不用休眠可改为 8–16 GiB 或直接省略。
- `8309` 是 Linux LUKS 分区类型码。

## 2. LUKS2 与文件系统

```sh
sudo cryptsetup luksFormat --type luks2 <luks>
sudo cryptsetup open <luks> root
sudo mkfs.btrfs -L Linux /dev/mapper/root
sudo mkfs.vfat -F32 <esp>
sudo mkswap <swap>
```

解锁名固定为 `root`（`information.scm` 的 `%luks-mapper`），Btrfs 卷标固定为 `Linux`（档案的 `btrfs-label` 键）。

## 3. Btrfs 子卷

子卷表以 `information.scm` 的 `%btrfs-subvolumes` 为唯一真源（17 条）。先挂根再批量创建：

```sh
sudo mount /dev/mapper/root /mnt
grep -A25 '%btrfs-subvolumes' information.scm   # 核对完整列表
```

按表中的左列逐个创建（父目录不存在时先 `mkdir -p`）：

```sh
for sub in \
  SYSTEM/Guix/@boot SYSTEM/Guix/@data SYSTEM/Guix/@gnu \
  SYSTEM/Guix/@persist/cache/root SYSTEM/Guix/@persist/cache/var \
  SYSTEM/Guix/@persist/db SYSTEM/Guix/@persist/guix \
  SYSTEM/Guix/@persist/log SYSTEM/Guix/@persist/tmp SYSTEM/Guix/@tmp \
  SYSTEM/Guix/@etc/guix SYSTEM/Guix/@etc/libvirt \
  SYSTEM/Guix/@etc/NetworkManager SYSTEM/Guix/@etc/ssh \
  DATA/Flatpak DATA/Home/Guix DATA/LibVirt ; do
  sudo mkdir -p "/mnt/$(dirname "$sub")"
  sudo btrfs subvolume create "/mnt/$sub"
done
```

> `@tmp` 必须单独存在：根是 tmpfs，`/tmp` 的持久化只靠这条子卷。

## 4. 抓取 UUID 并写入机器档案

```sh
sudo blkid <luks> <esp> <swap> /dev/mapper/root
```

`%luks-uuid` 写进 `information.scm`；另外三个是机器硬件事实，写进 `machines/<host>.scm` 的档案（消费点走 `(machine-required '<key>)`）：

| 变量         | 写进哪里                        | 来源                              |
| ------------ | ------------------------------- | --------------------------------- |
| `%luks-uuid` | `information.scm`        | `<luks>` 的 `UUID=`               |
| `esp-uuid`   | `machines/<host>.scm` 档案      | `<esp>` 的 `UUID=`（vfat 短格式） |
| `swap-uuid`  | `machines/<host>.scm` 档案      | `<swap>` 的 `UUID=`               |
| `btrfs-uuid` | `machines/<host>.scm` 档案      | `/dev/mapper/root` 的 `UUID=`（Btrfs 卷 UUID，非分区 UUID） |

再按新机改 `machines.scm` 的 `%machine-id`（指向新档案）与 `machines/<host>.scm`：`host-name`、`cpu-cores`/`microcode`、`kernel-hardware-arguments`、`tuned-profiles`、`ppd-ac`/`ppd-battery`、外设 `VID:PID`、`guix-http-proxy`、`btrfs-label`。

**首次装机时 `guix-http-proxy` 必须置 `#f`**：此时代理尚未配置（FlClash 订阅在桌面端手动导入），代理端口不存在会让所有 substitute 下载失败。首次开机后在 FlClash 中启用代理，再将 `machines/<host>.scm` 的 `guix-http-proxy` 改回 `"http://127.0.0.1:7890"`，rebuild 后生效。

运行检查脚本核对：

```sh
./tools/provision-check.sh /mnt
```

## 5. 初始化到 /mnt

Live 环境没有 guile，用 `guix shell` 提供；`init` 执行前逐条打印完整 argv 并要求 y/N 确认，确认后才提权。

```sh
guix shell guile -- ./apply.scm init /mnt
sudo install -d -m 700 /mnt/var/lib/accounts
openssl passwd -6 | sudo tee /mnt/var/lib/accounts/brokenshine.password-hash >/dev/null
sudo chmod 600 /mnt/var/lib/accounts/brokenshine.password-hash
```

密码哈希文件名必须与 `information.scm` 的 `username` 一致；未预置则首次开机后账户锁定（greetd 自动登录仍能进桌面，但 sudo 不可用）。

重启进新系统，在 Limine 里确认能引导。

## 6. 首次开机后的顺序

严格按此顺序，前一步不完成则后一步会静默降级：

1. **联网**：`nmtui` 连 WiFi。NM 连接持久化在 `SYSTEM/Guix/@etc/NetworkManager` 子卷，新盘是空的。
2. **导入 age 私钥**：`~/.local/share/keys/age`（600）。没有它，oo7 钥匙环、WiFi 信任名单与 WiFi 热点凭据全部解不开。`secrets list` 验证公钥就位。
3. **启用代理**：在 FlClash 应用中导入订阅并开启代理，确认 `curl -x http://127.0.0.1:7890 -I https://example.com` 通；把 `machines/<host>.scm` 的 `guix-http-proxy` 改回 `"http://127.0.0.1:7890"`（随步骤 4 的 rebuild 生效）。
4. **重构建**：`guix-center rebuild`（系统层）→ `guix-center home`（用户态）→ `guix-center mutable-stow deploy package=all`（可变层）。
5. **认证类收尾**：`tailscale login`、Syncthing 设备配对、`fprintd-enroll`、Flatpak/应用扫码登录。

## 7. 数据导入

唯一副本清单与 rsync 命令见 [`machine-migration.md`](machine-migration.md)。最小集：

- `~/.ssh`、`~/.gnupg`、`~/.local/share/keys/`
- `~/Documents/Org`（知识库）
- `~/Projects`（未推送仓库先 `git push`）
- `/var/lib/libvirt/images/*.qcow2`、waydroid data、游戏存档

## 8. 验收清单

逐条勾选，全部通过才算复刻完成：

- [ ] 配置预检通过：`python3 tools/check-scheme-comments.py` 零错误、`./apply.scm --print reconfigure` 的 argv 符合预期
- [ ] `herd status` 无 failed 服务
- [ ] `secrets list` 正常、`secrets decrypt oo7-keyring` 成功
- [ ] `curl -x http://127.0.0.1:7890 -I https://example.com` 返回 200/301
- [ ] `powerprofilesctl get` 与插拔电源联动（插电 balanced / 电池 power-saver）
- [ ] kanata 生效：`herd status kanata` active，且按 CapsLock 得 Ctrl
- [ ] `fcitx5` 中文输入可用（`Ctrl+Space` 切换）
- [ ] `flatpak list --app` 数量与本机档案清单一致
- [ ] `~/.local/bin` 下无断链：`find ~/.local/bin -xtype l`
- [ ] 浏览器、IM、Steam 登录态恢复
- [ ] 休眠一次并成功唤醒（`systemctl hibernate`，resume UUID 正确时才能回来）
