# nosdshell 用户配置

`~/.config/nosdshell/` 的用户偏好源。nosdshell 是桌面壳层，本包只纳管应由人书写、需要跨机器恢复的两个文件；其余条目都是程序运行期写出的状态或下载物，不入库。

## 部署模型

- **stow 包，整目录折叠**：`~/.config/nosdshell` 是指向 `dotfiles/mutable/nosdshell/.config/nosdshell/` 的软链（`.stow-package` + `.stow-folding`）。
- **必须折叠的理由**：nosdshell 保存配置走 Quickshell `FileView` 的 `writeAdapter`，底层是「临时文件 + rename」的原子写。逐文件软链形态下，rename 会把 `$HOME` 侧软链替换成实体文件，仓库副本静默失效；折叠后目录本身指向仓库，原子写的落地位置就是仓库源，保存即入库。这与 `mutable/wu` 的处理方式一致。
- **首次纳管**：`$HOME` 侧现有实体文件会与软链冲突，先整体让位再部署：
  ```sh
  mv ~/.config/nosdshell ~/.config/nosdshell.pre-stow
  guix-center mutable-stow deploy package=nosdshell
  ```
  部署后 `~/.config/nosdshell` 是指向本包的软链；运行期状态（`colors.json`、`plugins.json`、`plugins/`、`colorschemes/`）由壳层重新生成，无需从 `.pre-stow` 搬回。
- **生效方式**：保存即生效，无需 `guix-center home`。折叠目录下程序写出的文件由同目录 `.gitignore` 挡在 Git 之外。
- **删除注意事项**：`~/.config/nosdshell` 是目录软链，`rm -rf` 会穿透删除仓库内容；需要变更挂载形态时用 `guix-center mutable-stow retract package=nosdshell`。

## 纳管文件

| 文件                  | 作用                                                                                                                                                                   |
| --------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `settings.json`       | 全部界面与行为偏好：状态栏、dock、壁纸目录与切换方式、配色方案（`Kanagawa`、`tonal-spot`）、启用的模板列表、通知、锁屏、快捷键等；`settingsVersion` 随壳层升级参与迁移 |
| `user-templates.toml` | 用户自定义模板图（`[templates.*]` 的输入/输出路径与 `post_hook`）；当前 `enableUserTheming = false`，文件中只有注释示例                                                |

两者的内容都由人决定：`settings.json` 会被壳层在每次界面改动时整份改写（这正是折叠部署的理由），`user-templates.toml` 仅在缺失或为空时由程序补一份骨架。`settings.json` 内的壁纸目录、头像等是 `$HOME` 绝对路径，换机器时用户名须一致。

## 明确排除

| 条目                      | 理由                                                                                                   |
| ------------------------- | ------------------------------------------------------------------------------------------------------ |
| `colors.json`             | 派生状态：每次启动由 `AppThemeService.generate()` 按当前壁纸或 `predefinedScheme` 重算并写盘，不是输入 |
| `plugins.json`            | 插件注册表（启用状态与来源），程序按需创建并在安装/启停时改写；当前为空表，无恢复价值                  |
| `plugins/`                | 第三方插件代码的下载落点，程序 `mkdir` 并写入，不入库                                                  |
| `colorschemes/`           | 从上游配色仓库下载的方案文件，同样由程序写入                                                           |
| `settings.json.bak-*`     | 旧版本迁移留下的备份残骸，不是当前状态                                                                 |
| `settings.json.corrupt-*` | 损坏恢复时由 `handleCorruptSettings` 重命名生成，属故障现场，列在 `.gitignore` 中                      |

配色方案的选择记在 `settings.json` 的 `colorSchemes` 段，配色由它和壁纸重算；恢复配色只需恢复 `settings.json`，不需要 `colors.json`。
