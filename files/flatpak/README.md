<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# Flatpak 应用清单

`apps.list` 记录本机全部用户级 flatpak 应用，`21` 个，全部来自 `flathub`（上海交大镜像）。新机按清单逐条安装即可复刻应用层。本目录不参与部署：未被 `home-files-service-type` 登记，也不含 `$$bin/foo$$` 占位符，它是清单与说明的存档位。

系统侧的 flatpak 本体由 `packages/system.scm` 提供（`flatpak`、`flatpak-xdg-utils`），本目录只管应用层。

## 清单范围

- 只列应用（`flatpak list --app`），不列 runtime 与扩展。本机当前 `61` 条 runtime，安装应用时由 flatpak 按 metadata 里的 `runtime=` 自动解析下载，手写进清单只会带来版本漂移。
- 只列 app id，不写版本、分支与 remote，默认走 `flathub` 的主分支。
- 分组（通讯 / 办公 / 创作 / 开发 / 游戏 / 系统工具）只决定行的位置与 diff 范围，不参与安装。分类按应用的主要用途，不追求唯一正确。
- `~/.local/share/flatpak/overrides/` 里的手工权限改写不属于清单内容，见下文 §overrides。

## 新机安装

本机的 `flathub` 指向上海交大镜像，不是官方 `dl.flathub.org`：

```sh
flatpak remote-add --user --if-not-exists flathub https://mirror.sjtu.edu.cn/flathub/
grep -vE '^(#|$)' files/flatpak/apps.list | xargs flatpak install --user -y flathub
```

- remote 必须显式加 `--user`：本机 21 个应用都在 user 安装，系统安装（`/var/lib/flatpak`）是空的。
- 命令里的 `flathub` 是「从哪个 remote 装」，不可省。本机有三个 remote（`flathub`、`flatpark`、`navicat`），不指定时 flatpak 可能在多个来源间要求交互选择。
- 校验数量：`flatpak list --app --columns=application | wc -l` 应输出 `21`；`flatpak list --app` 与清单逐行 diff 应无差异。装机验收清单里同一条见 [`docs/operations/machine-provision.md`](../../../docs/operations/machine-provision.md) §8。

## 其余两个 remote

| remote     | 地址                                   | 应用数 | 说明                                   |
| ---------- | -------------------------------------- | ------ | -------------------------------------- |
| `flathub`  | `https://mirror.sjtu.edu.cn/flathub/`  | 21     | 清单全部应用来自这里                   |
| `flatpark` | `https://dl.flatpark.org/`             | 0      | 第三方仓库，本机没有装自它的应用       |
| `navicat`  | `https://dn.navicat.com/flatpak/repo/` | 0      | Navicat 官方仓库，本机没有装自它的应用 |

按清单复刻只需 `flathub`。后两个留在这里是因为 `overrides/` 里还有它们的残留条目（见下）；不装对应应用时不需要添加。

## 更新

应用层更新由 `lib/home/services.scm` 的 `auto-update` 定时器（`flatpak-user-update`）负责：每周六 18:00 触发，仅在接通外接电源时执行 `flatpak update --user -y`。21 个应用都是 user 安装，这条定时器覆盖全部，不需要额外的 system 级定时器。

清单不参与更新。应用增删后手工改 `apps.list` 并提交，否则新机会漏装或多装。

## overrides

`~/.local/share/flatpak/overrides/<app-id>` 是 `flatpak override --user` 写出的权限与环境改写，**它不在清单里，新机不会自动重建**。清单装出来的应用是上游默认权限，与当前机器行为有差异，以下几项建议随清单一起迁移。

| override                 | 内容                                                           | 不迁移的后果                                               |
| ------------------------ | -------------------------------------------------------------- | ---------------------------------------------------------- |
| `global`                 | `filesystems=/gnu:ro;/run/current-system:ro`，三个 socket      | 沙箱内调不到宿主 Guix 程序的二进制，部分应用启动即报缺文件 |
| `com.qq.QQ`              | 关 `fallback-x11`，`CHROMIUM_FLAGS` 开 Wayland 与 IME          | Niri 下 QQ 输入法打不出中文，窗口走 XWayland               |
| `org.kde.krita`          | `QT_QPA_PLATFORM=` 置空                                        | KDE 应用可能按沙箱默认后端起窗失败                         |
| `org.kde.kdenlive`       | 清空 `QML2_IMPORT_PATH` / `QT_PLUGIN_PATH` / `QML_IMPORT_PATH` | 混用宿主 QML 路径导致启动崩溃                              |
| `com.usebottles.bottles` | `devices=dri`、`filesystems=home`                              | 无法用显卡跑 Wine 前缀                                     |

两种迁移方式，二选一：

```sh
# 1. 整目录搬运（含未安装应用的残留条目，最快）
cp -a ~/.local/share/flatpak/overrides ~/.local/share/flatpak/overrides.bak   # 先备份目标侧
rsync -a <旧机>:~/.local/share/flatpak/overrides/ ~/.local/share/flatpak/overrides/

# 2. 逐条重下（只保留上表五项，语义清楚）
flatpak override --user --filesystem=/gnu:ro --filesystem=/run/current-system:ro \
  --socket=session-bus --socket=wayland --socket=x11
flatpak override --user --nosocket=fallback-x11 \
  --env=CHROMIUM_FLAGS='--enable-features=UseOzonePlatform,WaylandWindowDecorations --ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3' \
  com.qq.QQ
flatpak override --user --env=QT_QPA_PLATFORM= org.kde.krita
flatpak override --user --unset-env=QML2_IMPORT_PATH --unset-env=QT_PLUGIN_PATH \
  --unset-env=QML_IMPORT_PATH org.kde.kdenlive
flatpak override --user --device=dri --filesystem=home com.usebottles.bottles
```

`overrides/` 里另有 `com.google.AndroidStudio`、`com.jetbrains.IntelliJ-IDEA-Community`、`com.jetbrains.IntelliJ-IDEA-Ultimate`、`com.navicat.premiumlite.cs`、`com.tencent.WorkBuddy`、`com.visualstudio.code`、`org.prismlauncher.PrismLauncher`、`sh.ppy.osu` 八个文件，对应应用都不在 `apps.list` 里。按清单复刻时用第一种方式会把它们一并带过去，是无害残留；想要干净环境就走第二种。

## user 安装与 system 安装

| 维度     | user（本机现状）                         | system                          |
| -------- | ---------------------------------------- | ------------------------------- |
| 落盘位置 | `~/.local/share/flatpak`                 | `/var/lib/flatpak`              |
| 权限     | 普通用户即可装、可改 overrides           | 装应用与改 override 都需要 root |
| 可见性   | 只对当前用户可见                         | 全机用户共享                    |
| 命令     | `flatpak install/update/override --user` | 省略 `--user` 或显式 `--system` |
| remote   | `flatpak remote-add --user`              | `flatpak remote-add --system`   |

本机是纯 user 布局：`/var/lib/flatpak/app` 不存在，`flatpak remotes` 三个 remote 都标 `user`。因此清单里的每条命令都带 `--user`，定时器亦然。混装两种安装会让 `flatpak list` 出现同 id 两行，更新时容易只更新到其中一份，不要在两处装同一个应用。

## 维护

1. 装或删应用后重新导出，确认只有预期变化：
   `flatpak list --app --columns=application | sort`
2. 按分组与字母序把增删落到 `apps.list`，组内不要留空组。
3. 有新增 override 时同步更新本文 §overrides 的表格。
4. 数量核对：清单非注释行数应等于 `flatpak list --app --columns=application | wc -l`。
