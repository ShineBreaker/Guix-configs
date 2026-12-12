# 新增 pnpm 系 agent

## Agent 运行时安装根（`~/.local/share/agents/`）

pnpm 安装的 agent（CLI 本体）统一把**安装树**——pnpm 项目（`package.json` + `pnpm-lock.yaml` + `node_modules`）——放在 `~/.local/share/agents/<pkg>/`（`AGENTS_ROOT` 环境变量可覆盖），与 pnpm 全局 store（`~/.local/share/pnpm`）同层。**配置与运行时状态不搬家**：各 agent 的 home（`~/.local/share/dsh`）与 `~/.config/<pkg>/` 原地不动。

两条决策依据：**整目录迁移而非只搬 `node_modules`**（pnpm 要求两者同目录，且 `.modules.yaml` 的 `virtualStoreDir` 是相对路径、`storeDir` 指向全局内容寻址 store，整目录 `mv` 后无需重装）；**不并进 `pnpm add -g`**（会把所有 agent 揉进同一依赖图，hoisted 平铺劫持全局解析的事故在 dsh 有前科，还丢掉每 agent 的 git 锁文件、更新粒度变粗）。

### 新增 pnpm 系 agent 的完整配方

范本：`tools/secrets`（单一入口分发 + 自定位源目录）。下文 `<pkg>` 为通配。

**0. 先判断走不走这条路**

| agent 形态                             | 去处                                             |
| -------------------------------------- | ------------------------------------------------ |
| npm 包、要版本锁定进 git               | 本配方                                           |
| Guix 频道已有                          | `packages/home-*.scm` 的包集合，不走本配方 |
| 非 node 生态（git checkout + venv 等） | 不走本配方，agent home 自持                      |

**1. 建包与安装清单**

```bash
PKG=<pkg>
mkdir -p dotfiles/mutable/agents/$PKG/.local/share/agents/$PKG
touch dotfiles/mutable/agents/$PKG/.stow-package
cp dotfiles/mutable/tools/secrets/.stow-local-ignore dotfiles/mutable/agents/$PKG/
```

在 `.local/share/agents/$PKG/package.json` 写死首个目标版本（精确值不用 `^`）。同目录按需配 `pnpm-workspace.yaml`（stow 软链，两个高频坑必读）：`minimumReleaseAge: 0`——pnpm 12 默认 24h 供应链冷却，**发布不满一天的新版本会被静默排除出解析**；`allowBuilds: {<pkg>: true}`——依赖原生模块（better-sqlite3 等）时不批 build scripts 会装得上但跑不了，pnpm 安装输出的 `Ignored build scripts:` 名单照抄进即可（范本见 dsh）。**lockfile 不手写**，首装后由回源机制生成进仓库。

**2. 入口 wrapper**（一包一入口；更新逻辑先做 `<pkg> --install`，复杂化再学 dsh 分发到 libexec；上游有多个 bin 时在主入口 case 分发，不占第二个 `~/.local/bin` 文件）

```bash
#!/usr/bin/env bash
# <pkg> — <一句话用途>。安装树在 $AGENTS_ROOT/<pkg>，首跑自动 pnpm install，
# manifest 与 lockfile 回源。文档：docs/scripts/agents/<pkg>.md
set -euo pipefail

: "${AGENTS_ROOT:=${XDG_DATA_HOME:-$HOME/.local/share}/agents}"
export AGENTS_ROOT
_proj="$AGENTS_ROOT/<pkg>"

install_cli() { (cd "$_proj" && pnpm install); }

# 断链自愈 + 回源：package.json / pnpm-workspace.yaml 被 pnpm 原子写（临时
# 文件 + rename）换成实体文件后，内容归源并重建 stow 软链；lockfile 只回拷
# 内容且仓库副本缺失时新建（pnpm 拒写软链 lockfile，仓库副本经
# .stow-local-ignore 剪枝防误链）。源目录从 $0 的 stow 软链反推，不从部署侧
# 链接推导——pnpm 覆写后链接随时不在。cmp 有差才动。
sync_to_source() {
  local src f
  src="$(dirname "$(dirname "$(readlink -f "$0")")")/share/agents/<pkg>"
  [[ -d "$src" ]] || return 0
  for f in package.json pnpm-workspace.yaml pnpm-lock.yaml; do
    [[ -f "$_proj/$f" ]] || continue
    if [[ -f "$src/$f" ]] && cmp -s "$_proj/$f" "$src/$f"; then continue; fi
    cp "$_proj/$f" "$src/$f"
    printf '<pkg>: %s 已同步回仓库源\n' "$f" >&2
  done
  for f in package.json pnpm-workspace.yaml; do
    [[ -f "$src/$f" && ! -L "$_proj/$f" ]] || continue
    ln -sfn "$src/$f" "$_proj/$f"
    printf '<pkg>: %s 软链已重建\n' "$f" >&2
  done
}

[[ "${1:-}" == "--install" ]] && { install_cli && sync_to_source; exit 0; }

if [[ ! -x "$_proj/node_modules/.bin/<bin>" ]]; then
  command -v pnpm >/dev/null || { echo "pnpm is not installed." >&2; exit 1; }
  install_cli && sync_to_source
fi

# 尾部统一回源：CLI 运行期若自举改写 manifest/lockfile（插件安装、自更新），
# 下次调用即归源；cmp 短路，无漂移时零开销
set +e
"$_proj/node_modules/.bin/<bin>" "$@"
rc=$?
set -e
sync_to_source
exit "$rc"
```

三条不变量（dsh/pi 踩坑换来的）：部署路径只从 `AGENTS_ROOT` 推导、仓库源路径从 `$0`（stow 软链）`readlink -f` 反推，都不依赖部署侧软链存活（pnpm 原子写会随时把它覆写成实体文件）；`package.json`/`pnpm-workspace.yaml` 回源 = 拷内容 + 重建软链，`pnpm-lock.yaml` 只回拷内容、仓库副本缺失时新建并加进 `.stow-local-ignore`（否则 stow 链出去，pnpm 立刻拒写）；回源要**每次调用/每次更新都做**（cmp 有差才动），只挂 update 脚本会漏掉手动安装路径——dsh 曾因此仓库 lockfile 落后一个 minor。

**3. 部署与首装**

```bash
guix-center mutable-stow deploy package=agents/<pkg>
<pkg> --install                # 无人值守首装（交互环境首跑任意子命令也会触发）
guix-center mutable-stow restow package=agents/<pkg>    # 确认幂等、无绝对软链/实体文件冲突
```

**4. 登记（同一次改动内）**

- `docs/scripts/agents/<pkg>.md` 手册 + `docs/scripts/README.md` 登记一行
- 本文件「纳管软件包列表」加一行（部署目标写全：安装树 + 配置 + 入口）
- 新增 `~/.local/bin` 命令要配 fish 补全 `dotfiles/immutable/terminal/.config/fish/completions/<pkg>.fish`

**5. 验证**

```bash
<pkg> --version                       # 版本正确 = node_modules 完好
find ~/.local/share/agents/<pkg> -xtype l    # 无断链
git status --short                    # package.json / lockfile 已回源，只含预期文件
```
