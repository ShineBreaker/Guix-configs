# stow 常用操作

## stow 常用操作

```bash
blue stow <pkg>                # 部署：建软链
blue stow --restow <pkg>       # 重建软链（新增文件到已有包后必跑）
blue stow --delete <pkg>       # 撤销 $HOME 侧软链，仓库源文件保留
blue stow-all --restow         # 扫描所有包并刷新软链
```

- **修改已有文件**：直接编辑仓库源文件，保存即时生效，Git 提交留痕。
- **向已有包添加新文件**：放入源目录对应路径 → `blue stow --restow <pkg>` → 确认软链就绪再提交。
- **误删源文件恢复**：`git checkout HEAD -- <pkg>/` 检出后 `blue stow --restow <pkg>`。
- **新增包骨架**：`mkdir -p dotfiles/mutable/<pkg>/.config/<app>` + `touch dotfiles/mutable/<pkg>/.stow-package` → 把 `~/.config/<app>` 下的配置移入源目录 → 按需写 `.stow-local-ignore` 排除日志/缓存 → `blue stow <pkg>` → 提交。pnpm 系 agent 的安装清单另放 `.local/share/agents/<pkg>/`，见「Agent 运行时安装根」。
