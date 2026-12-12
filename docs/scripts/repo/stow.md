<!-- SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com> -->
<!-- SPDX-License-Identifier: MIT -->

# mutable-stow — 用 GNU Stow 管理可变 dotfiles

`guix-center/plugins/mutable-stow/` · 仓库插件（guix-center 动作） · 把 `dotfiles/mutable/` 直链到 `$HOME`

## 用法

有 guix-center 时：

```bash
guix-center mutable-stow deploy package=<pkg>   # 部署：建软链
guix-center mutable-stow restow package=<pkg>   # 重建软链（新增文件到已有包后必跑）
guix-center mutable-stow retract package=<pkg>  # 撤销 $HOME 侧软链，仓库源文件保留
guix-center mutable-stow adopt package=<pkg>    # 把 $HOME 下已有文件移入包源，再建软链
guix-center mutable-stow deploy package=all     # 对全部包执行同一动作
```

包名支持一层分组，如 `tools/secrets`、`agents/skills`。用 `guix-center/plugins/mutable-stow/scan` 列出包及其链接状态（JSON）。`package=all` 按包名排序逐个执行，遇第一个错误即停。

没有 guix-center（1.0.0 无 CLI）时直接跑插件目录里的入口，必须带 `--direct` 显式进入直接模式；`--repo=PATH` 省略时从插件目录向上推导仓库根：

```bash
guix-center/plugins/mutable-stow/deploy --direct package=tools/secrets
guix-center/plugins/mutable-stow/restow --direct --repo=/path/to/repo package=agents/skills
```

## 包规则

- `dotfiles/mutable/<pkg>/.stow-package` 是包身份声明；没有标记的目录只当分组容器，下钻一层收集带标记的子包。
- 默认 `--no-folding`：目标目录保持真实目录，stow 只对单个文件建软链，应用运行时产物（日志、状态库、会话目录）不会写回仓库。
- 包根放 `.stow-folding` 改为整目录折叠。
- 包根的 `.stow-local-ignore` 完全替换忽略清单；三个标记文件本身永不部署。
- 一个文件的 `$HOME` 状态由 scan 记为 linked / broken / conflicted / missing 之一。

## 常用操作

- **修改已有文件**：直接编辑仓库源文件，保存即时生效，Git 提交留痕。
- **向已有包添加新文件**：放入源目录对应路径 → `restow` → 确认软链就绪再提交。
- **误删源文件恢复**：`git checkout HEAD -- <pkg>/` 检出后 `restow`。
- **新增包骨架**：`mkdir -p dotfiles/mutable/<pkg>/.config/<app>` + `touch dotfiles/mutable/<pkg>/.stow-package` → 把 `~/.config/<app>` 下的配置移入源目录 → 按需写 `.stow-local-ignore` 排除日志/缓存 → `deploy` → 提交。pnpm 系 agent 的安装清单另放 `.local/share/agents/<pkg>/`，见「Agent 运行时安装根」。

## 测试

```bash
python3 guix-center/plugins/mutable-stow/test.py
```

用例使用临时仓库与临时 `HOME`，覆盖包发现、忽略规则、链接状态以及 deploy / retract / restow / adopt / `package=all` 的闭环；需要 `PATH` 里有 GNU Stow。
