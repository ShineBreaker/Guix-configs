# 迁移完成报告：org 文学化配置 → 程序原生结构

迁移分支 `migration/pure-scheme`，起点 `96be37d0`（配置迁入纯 Scheme 模块布局），终点为本报告所在提交（`88d53464` 之后）。目标是让配置文件成为 guix-center 的序列化格式：程序能读、能按字节改、能增删实体，同时人仍能审查，且每次结构性变更都用 derivation 证明没有改变系统行为。

## 一、结论

- 两个手写装配根各自可用：`guix system build config.scm -d` 与 `guix home build home.scm -d` 都直接是入口，不需要包装脚本。后者此前不可用（`%home-desktop-packages` 未绑定），本阶段闭环。
- 仓库共 27 个 Scheme 文件（`lib/`、`packages/`、`machines/`），84 个 define，157 条导入，43 段实体文档位；资产 17 个脚本 + 6 个规则配置 + 内核 4 件。
- system derivation 在 G5、G6、G7 三个阶段都保持 `/gnu/store/n78mfpiq8jywj8y3jnb6ys500005shl1-system.drv` 不变（G4 的 shepherd 表示变化按 STRUCTURE.md 五点五第 2 层口径另行验证，见 §五）。

## 二、零点五节五条方法论 逐条验收

| # | 方法论 | 落地形态 | 证据 |
|---|---|---|---|
| 1 | 文学化文档与代码同处 | 每个 define 上方紧贴 `;;` 前导注释块（实体文档位），文件头只留一行职责；guix-center 把注释块解析成实体的 Doc 在展开区渲染 | 43 段注释，分布见 G4c 的四个提交（`eb0a737a`、`f80ca1d5`、`f87bc9cd`、`fe904c27`）与试点 `3138133e`；`docs/SPEC.md` 记录格式 |
| 2 | 命名块作为语义单元 | define 名即地址：`%system-*` / `%home-*` / `%machine` 键 / `files/` 资产路径；guix-center 用「文件 + define + 字段链」寻址与字节编辑 | `machines.scm` 的 `%machine-id`、`machines/<id>.scm` 的符号键 alist、`lib/system/*` 单域文件 |
| 3 | noweb 装配与逐模块开关 | 服务条目注释化启停成为一等能力（toggles）；装配根不再由 tangle 生成，开关不进装配根 | guix-center 实测 `toggles=112`；装配根见 §三 S8 |
| 4 | 层级叙事结构 | 目录就是领域树：`lib/system/`、`lib/home/`、`lib/shared/`、`packages/`、`machines/`、`files/`；UI 侧栏由目录与说明书生成 | 迁移前 25 个 `modules/*` 平铺文件 → 现在按层分域（G1） |
| 5 | 脚本资产的构建期注入 | 脚本进 `files/scripts/`（17 个），规则配置进 `files/rules/`（6 个），`@VAR@` 与 sed 替换升级为 gexp `#$`/`#$(file-append …)` 插值；脚本头保留散文 | G4 三批外置 + 本阶段 `files/rules/` 归位；`files/scripts/trash-utab` 等文件头有职责说明 |

## 三、S1–S10 形状 逐条状态

| 规则 | 状态 | 说明 |
|---|---|---|
| S1 字段 | 部分 | 字段位只剩原子、符号引用与可识别复合形状；`%system-kernel-arguments` 的 `(append …)` 与 `(string-append "resume=" …)` 仍是复合值（G5 裁决：整体保留，界面按 strings 集合编辑，复合内部的机器查询只读） |
| S1.5 文档位 | 完成 | 43 段，紧贴 define、76 列内折行；无散文的 define 留空，不硬写 |
| S2 包集合 | 完成 | `specifications->packages` 只承载规格字符串，替换包与频道变量走独立 `(list 变量 …)` 锚点（G3 修订）；顺序即语义，逐字保序 |
| S3 服务集合 | 完成 | `(list (service …) …)` 扁平，配置记录紧跟；不再有 `append` 嵌 append |
| S4 shepherd 服务 | 完成 | 脚本全外置，`start` 只剩 `make-forkexec-constructor`、`stop` 只剩 `make-kill-destructor`，日志用字面路径（G4 批次一至三） |
| S5 机器维度 | 完成 | 档案是纯数据 alist，消费点 `machine-required`；条件分支只剩 initrd 一个已裁决例外（见 §六） |
| S6 副本集合 | 完成 | `(map (lambda (tty) …) '("tty2" …))` 与 `(map (match-lambda …) %btrfs-subvolumes)` 两种实例清单 |
| S7 文件资产引用 | 完成（口径调整） | 仓库内资产用词法相对路径 `(local-file "../../files/rules/x")`，从引用方文件解析，仓库搬位置不失效；`%repo-file`/`GUIX_CONFIG_ROOT` 注入未做（G6 裁决：词法相对已满足要求） |
| S8 装配根 | 完成 | 两个手写根，按层 load，home 自足；不做生成器 |
| S9 导入块 | 完成 | 导入从 3073 条降到 157 条，每文件恰好覆盖自身符号，`use-package-modules`/`use-service-modules` 全部展开（G2） |
| S10 公共计算 | 部分 | 机器查询集中在 `machines.scm`，仓库级公共值在 `lib/shared/`；`lib/system/networking.scm` 与 `lib/system/hardware.scm` 仍有 `let*` 局部绑定，属未清结构债（未在本阶段动） |

## 四、各阶段 commit 链

| 阶段 | commit | 内容 |
|---|---|---|
| 布局 | `96be37d0` | 配置从 org tangle 产物切出为纯 Scheme 模块布局，derivation 与基线一致 |
| 结构设计 | `e490deae`、`fcd4142d` | `docs/design/STRUCTURE.md`：程序原生结构与方法论 |
| 服务去糖 | `ab220b6b`、`d8ee4bdf` | 三个 shepherd helper 展开回字面定义，空壳 `helpers.scm` 删除 |
| G1 目录重组 | `db274d61` | 29 个文件迁到 `lib/`、`packages/`、`machines/`、`files/kernel/`，`modules/` 清零 |
| G2 导入自足 | `4b76e3b0` | 导入按文件重算，3073 → 157 条；分析器落 `docs/migration/split/` |
| G3 包集合与说明书 | `552eef48`、`72ef76da`、`a6791a67` | 定制包集合改双锚点（保序）；固件与内核模块迁入新增的内核板块 |
| G4 shepherd 外置 | `19590a8a`、`5c8f0f6c`、`cf11cb32`、`758545ab`、`f17e30a2`、`0dbd4f8c` | 脚本外置、start/stop 收敛、裁决入档 |
| G4c 散文迁移 | `1d7d870c`、`3138133e`、`eb0a737a`、`f80ca1d5`、`f87bc9cd`、`fe904c27` | 43 段实体文档位 |
| G5 机器数据化 | `d4977acd` | 分区 UUID 与卷标进档案，消费点 `machine-required` |
| G6 路径参数化 | `d4f0719a` | 挂载布局与仓库路径进档案，`/data` 字面量清零 |
| G7 装配根 | `88d53464` | home 自足、config 分层、`files/rules/` 归位 |

配套的分析器与工具：`docs/migration/split/gen_imports.py`（导入分析）、`tools/provision-check.sh` 与 `tools/rescue-chroot.sh`（机器档案兜底解析）。

## 五、验证证据

- **system derivation 控制变量**：G6 完成态（`d4f0719a`）与 G7 完成态都构建出 `/gnu/store/n78mfpiq8jywj8y3jnb6ys500005shl1-system.drv`；G6 阶段还做过「退回改动」的对照构建，两次同哈希。
- **G4 的口径**：shepherd 表示变化不按 system drv 哈希判定（STRUCTURE.md 五点五第 2 层），按生成物比对：外置脚本内容、服务文件的 provision/requirement/启动命令行、未触碰服务文件逐字节相同。
- **home 首次可用**：`guix home build home.scm -d` 得到 `/gnu/store/7qq4hhwmy0d0xhwf0drgpv67dxx2nkch-home.drv`。
- **home 内容一致**：`guix home build` 的 home drv 与 `config.scm` 链上的 `%home`（`/gnu/store/5snf78d651ggs74f89wrkwhgc1p4rg8m-home.drv`，经 `guix-home-service-type` 嵌入 system drv 的 `shepherd-guix-home-brokenshine.scm`）共享同一个 profile derivation `/gnu/store/77jgayfrhd72ksv305zhadzcajkvjapv-profile.drv`。两个 home drv 的差异只有 `guix home` 命令行附带的 provenance（`configuration.scm`、`channels.scm`、`provenance.drv`），不影响包与服务。
- **语法与工具**：语法检查 68 个块通过；`tools/provision-check.sh` 六个拓扑字段全部 [OK]；`tools/rescue-chroot.sh status` 从档案读出 ESP UUID。

## 六、已知例外与残留

1. **initrd 条件分支**：`lib/system/kernel.scm` 的 `%system-initrd` 保留 `(if (eq? (machine-ref 'microcode) 'none) …)`。microcode-initrd 是求值产物，档案只能存纯数据，写不成查表；STRUCTURE.md S5 记为已裁决例外，档案的 `microcode` 键旁注明了这处耦合。
2. **`%luks-uuid` / `%luks-mapper`** 仍在 `source/information.scm`。它们是本机 LUKS 分区 UUID 与解锁名，属机器事实，但 `tools/rescue-chroot.sh` 与 `tools/provision-check.sh` 按 information.scm 的字面 define 解析，且 G5 的范围只列了四个键；档案点对兜底机制已经就绪，下一批搬它们只需加键、删 define、复用 `scm-pair-value`。
3. **日志路径里的用户名**（`/home/brokenshine/.local/state/shepherd/*.log`）按裁决 3 保留：机器档案共享同一用户，用户名不属于机器维度差异。
4. **`tmp/` 残骸**：6 个配置资产已复制进 `files/rules/`（引用点同步），`tmp/` 下仍是 tangle 遗留副本与 `config.scm` 等中间产物；该目录被仓库门禁冻结，未删除，用户确认后可整体清空。
5. **`lib/system/networking.scm` / `hardware.scm` 的 `let*`**：S10 的结构债，未在本阶段清理。
6. **`source/config.org`** 是历史档案，tangle 工作流已冻结；本报告描述的入口是根目录的 `config.scm` 与 `home.scm`。
7. **`dotfiles/mutable/tools/adhoc-services` 里的 `/home/brokenshine`** 属 dotfiles 资产，用户名同类，未动。

## 七、操作入口

```sh
# 系统：改完配置后先算 derivation 再交给用户重建
guix time-machine -C source/channel.lock -- system build config.scm -d
# home：独立入口，可直接构建
guix time-machine -C source/channel.lock -- home build home.scm -d
# 注释规范（结构预检步骤见根 AGENTS.md「按任务找入口」）
python3 tools/check-scheme-comments.py
# 装机拓扑核对（读 information.scm 与机器档案）
./tools/provision-check.sh /mnt
```

新增文件的归位规则写在 `config.scm` 与 `home.scm` 的头部注释：机器层、系统层、home 层各归各的装配根；home 层文件不进 `config.scm`。
