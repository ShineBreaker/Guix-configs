# 配置仓库结构设计：程序原生的序列化格式

## 零、立论

这份仓库从第一天起就是 guix-center 管理的。**配置文件是程序的序列化格式**——它碰巧也是合法的 Guix 配置（必须编译出逐字相同的 derivation），但形状不由 Guix 社区惯例决定，而由程序的读写能力决定。

推论：

- 程序不能结构化读写的形状，就是配置文件的缺陷，不是程序的局限。
- 凡是程序维护得比人好的机械劳动（导入块、加载顺序、分组排序），配置文件就不该给人留手工发挥的空间。
- 人类仍是读者与最终裁决者，所以格式同时要求可读；但可读性服务于审查，不服务于手写。

## 零点五、从 org 文学化配置汲取的方法论

原 config.org 的价值不在 org 语法，而在五条方法论。程序原生格式把它们逐条吸收为结构与产品能力，而不是抛弃：

1. **文学化文档与代码同处**：org 里每个块有散文解释为什么——mihomo 一节写清了渲染管线、降级容错设计、更换订阅的操作命令。这些知识是纯 Scheme 注释承载不住的。**吸收方式**：每个 define 上方的前导注释块是它的正式文档位，机器可读（位置确定）、可编辑（字节替换注释区间）、人可写；UI 把这段散文渲染在实体的展开区。文档不再是可有可无的注释，是实体的组成部分。
2. **命名块作为语义单元**：`#+NAME:` 让每块可寻址。Scheme 侧的对等物本来就是 define——命名纪律因此更重要，名字即地址。
3. **noweb 装配与逐模块开关**：骨架里注释掉一行 `<<ref>>` 就停用一个功能——用户本来就在用特性开关思考。**吸收方式**：开关成为程序的一等能力（服务条目的注释化启停，toggles 机制），装配根由程序生成、逐项可开关，而不是一坨 append。
4. **层级叙事结构**：org 大纲就是领域分类学（系统层→Kernel→内核服务→模块加载）。**吸收方式**：大纲变成目录与文件布局（见下），UI 侧栏由它生成，不再手写导航表。
5. **脚本资产的构建期注入**：`@GUILE_BIN@` 占位符加构建期替换，脚本独立成块、带着自己的散文。**吸收方式**：脚本进 `files/scripts/`，注入从 sed 式替换升级为 gexp `#$` 插值（类型安全、参与 derivation），脚本文件头部保留散文文档。org 本来就把脚本拆成独立 tangle 目标——S4 的脚本外置不是新发明，是回归 org 原本的组织方式，只是去掉了文本替换这个脆弱环节。

明确不吸收的部分：tangle 本身（文本生成文本，无类型无验证）、任务运行器、org 语法依赖。配置的真源是 Scheme 文件本身，不再是任何文学化外层。

## 一、机器对仓库的四类操作

读取实体、字节级编辑实体成员、增删实体成员、渲染装配供部署与 diff。结构设计的判据只有一个：**四类操作各有唯一、稳定、无歧义的落点**。

## 二、规范形状目录

配置文件里只允许出现以下枚举的形状。枚举之外的一切（let、lambda、cond、match、嵌套 define、自由表达式）都是结构债，要么消除，要么搬进允许它存在的位置（见 S10）。这就是 schema，程序按它解析，仓库按它生成。

### S1 字段

记录字段位的值只允许三种形状：

1. 原子字面量：字符串、数字、布尔、符号。
2. 符号引用：`%system-kernel` 这类，指向另一个 define。
3. 可识别的复合形状：`(file-append <包符号> "<路径>")`、`(local-file (%repo-file "<路径>"))`、机器维度查询 `(machine-ref '<key>)`。

其余形状 UI 显示只读并引导到源码编辑（fail-closed 既定行为），但目标态里它们不存在。

### S1.5 实体文档位

每个公开 define 上方的前导注释块是它的散文文档：为什么存在、失败模式、操作命令（如何轮转密钥、如何重启生效）。规则：

- 注释块紧贴 define（中间无空行），以 `;;` 行构成。
- 机器读取时把这段注释作为实体的 Doc 呈现；编辑时按字节区间替换。
- 文件头只留一行职责说明；SPDX 与历史注记清除。
- 写散文用陈述句，一件事一句；不写演进史。

### S2 包集合

唯一形状：

```scheme
(define %system-base-packages
  (specifications->packages
   '(;; 终端
     "fish"
     "kitty"
     ;; 网络
     "curl")))
```

- `define` 只用于分组，锚点是 `specifications->packages`。一个 define 一组，组内 `;;` 注释做二级分组。
- 组内顺序是策展信息，程序保留；新增追加到所属二级组末尾。
- 锚点分工：`(specifications->packages '("…"))` 只放规格字符串（在线目录解析与拼写检查的对象）；仓库内自定义包（`blue-fix`、`steam-fixed` 这类继承频道包的替换包）与频道包变量（`%base-packages`）经独立的 `(list 变量 …)` 锚点进入同一集合。替换包不能用字符串：`specification->package` 按名解析，永远拿到频道原版。其余符号引用元素是形状违例。

### S3 服务集合

唯一形状：

```scheme
(define %system-network-services
  (list
   (service dnsmasq-service-type
            (dnsmasq-configuration
             (shepherd-provision '(dnsmasq-virbr0))
             (extra-options '("--bind-dynamic" …))))
   (service static-networking-service-type …)))
```

- 每个 `(service …)` 是一条独立的兄弟节点，配置记录紧跟其后，字段一律直接写在记录里。
- 服务集合的值只能是 `(list …)`，不出现 append 嵌 append；append 只存在于装配根。
- simple-service 同样扁平：type 与值成对出现，shepherd-service 记录按 S4。

### S4 shepherd 服务

唯一形状：

```scheme
(shepherd-service
 (provision '(winapps-watchdog))
 (requirement '())
 (documentation "……")
 (start #~(make-forkexec-constructor
           (list #$(file-append guile-3.0 "/bin/guile") "--no-auto-compile"
                 #$(local-file (%repo-file "files/scripts/winapps-watchdog")))
           #:log-file "/home/brokenshine/.local/state/shepherd/winapps-watchdog.log"))
 (stop #~(make-kill-destructor))
 (respawn? #t))
```

- 程序逻辑一律在 `files/scripts/` 资产文件里，gexp 里只有引用。脚本资产是 UI 里可编辑的文本实体，服务定义是纯结构数据——这就是 issue 里「start 体给个编辑按钮」的答案：编辑的对象是脚本文件，服务定义本身每个字段都是原子位。
- `start` 只允许两种形状：`#~(make-forkexec-constructor …)`，以及依赖图形会话的服务用的 `(session-start #~(make-forkexec-constructor …))`（`lib/home/session.scm` 提供，环境在服务 start 时才求值）；`stop` 只允许 `make-kill-destructor`；`#:log-file` 用字面绝对路径（单用户仓库，`/home/brokenshine` 可写死）。唯一例外是 `lib/home/session.scm` 的 `graphical-session` 闸门：`start`、`stop` 与 `set-environment` 动作以该文件顶层命名变量（`graphical-session-start`、`graphical-session-stop`、`graphical-session-set-environment`）提供，交接动作启动闸门后由 Shepherd 按 requirement 链启动依赖服务。
- provision/requirement 是 quoted symbol list，直接可编辑。

### S5 机器维度

- `machines.scm` 是纯数据：机器 alist 的键值全是字面量或符号。
- 配置体里机器相关的值只允许 `(machine-ref '<key>)` / `(machine-required '<key>)` 出现在 S1 的字段位。
- **配置体里禁止条件分支**。现状 `%system-initrd` 的 microcode cond 消除：答案进机器表（键值存符号名），配置体只做查询。UI 里机器差异呈现为每台机器一行的表格编辑，而不是埋在某处的 if。
- 查询函数集中在 machines.scm，是仓库里唯一允许机器逻辑的地方。
- **已裁决的例外（initrd）**：`%system-initrd` 的选择分支留在 `lib/system/kernel.scm`，因为 `microcode-initrd` 是求值产物（包对象），而档案只能存纯数据，写不成 `(machine-required 'initrd)` 查表。档案的 `microcode` 键是这台机的微码种类，`none` 表示不用微码 initrd；换机要同时看档案键与那段 `if`，耦合写在两处注释里。

### S6 副本集合

循环生成的唯一形状：

```scheme
(define %system-console-services
  (map (lambda (tty)
         (service kmscon-service-type
                  (kmscon-configuration
                   (virtual-terminal tty)
                   (font-size 24))))
       '("tty2" "tty3" "tty4" "tty5" "tty6")))
```

lambda 形参唯一、体是单条 service/file-system 形式、实例清单是字面列表。程序按 W21 的机制编辑模板字段与实例清单。除此之外不允许别的 map。

### S7 文件资产引用

仓库内文件用 `(local-file "../../files/rules/x")` 这类词法相对路径引用，从引用方文件所在目录解析，仓库整体搬到任何位置都不失效。资产路径即 ABI：移动资产必须同时改引用点（`files/scripts/`、`files/rules/` 就是这样落地的）。`%repo-root`/`%repo-file` 注入不做：词法相对已满足"不依赖仓库物理位置"，额外的注入层只在需要按环境切换资产根时才有价值。

### S8 装配根

手写维护，不做生成器（G7 裁决：装配根极薄，生成器的维护成本高于手写）。两个入口：

1. `config.scm`：机器层（`machines.scm`、`information.scm`）→ 内核包定义（`lib/shared/linux-cachyos.scm`）→ 系统层（`lib/system/*.scm`、`packages/system.scm`）→ `(load "home.scm")`，末尾 `%system`。
2. `home.scm`：`guix home` 的唯一入口，自带 home 层 load 链（`machines.scm`、`lib/shared/packages.scm`、`packages/home-*.scm`、`lib/home/*.scm`），末尾 `%home`。`guix home build home.scm -d` 与 `guix system build config.scm -d` 求值同一批 define，home profile 在两处是同一个 derivation。

load 顺序按依赖分层，每段用注释标明归属；新增文件放进自己那一层的装配根，`config.scm` 不认识 home 层文件，反之亦然。根记录只出现符号引用，字段值不写字面量。

### S9 导入块

- 每文件词法自足：`use-modules` 恰好覆盖本文件符号，不多不少。被 load 的文件同样自足，`home.scm`、`linux-cachyos.scm` 这种靠环境碰巧解析的日子结束。
- 导入块程序维护：编辑引入新符号自动补，冗余定期审计删除；排序固定（字典序），人不经手。
- `use-package-modules`/`use-service-modules` 全部展开为显式 `use-modules`——机器理解显式列表是零成本，理解这两个宏是定制成本。
- 纪律：导入环境影响 gexp 编译输出从而影响 derivation（修剪事故实证）。每次结构性变更后必须跑 derivation 比对；漂移先修变换器，不手改文件凑数。

### S10 公共计算的安放

无法避免的计算（机器查询函数、`%repo-file`、未来的公共构造器）集中在 `lib/shared/` 或 machines.scm，以命名 define 存在，业务文件里只出现对它们的符号引用。业务文件内禁止任何形式的局部计算绑定（let/define*/lambda 工厂）。

## 三、目录结构

文件即页面：目录与文件的划分直接对应 UI 的层、域、实体种类，程序不需要额外的元数据就能完成导航映射。

```
config.scm           系统装配根（手写）
home.scm             home 装配根（手写，guix home 入口）
machines.scm         机器维度：纯数据加查询函数
information.scm      身份与磁盘拓扑字面量
lib/
  system/            系统层，按域分文件
    file-systems.scm base.scm kernel.scm boot.scm users.scm
    substitutes.scm networking.scm virtualization.scm hardware.scm
    services.scm fs-services.scm desktop.scm
  home/              用户层，按域分文件
    session.scm default-apps.scm desktop.scm services.scm
    environment.scm fonts.scm dotfiles.scm
  shared/            公共计算与自定义包定义
    packages.scm linux-cachyos.scm
packages/            包集合（量大高频，独立成目录）
  system.scm home-desktop.scm home-devtools.scm home-terminal.scm
  home-user.scm home-custom.scm
files/               文件资产，路径即 ABI
  scripts/ rules/ kernel/ tuned/ flatpak/ livecd/
```

- 字段与服务同城：`lib/system/networking.scm` 同时含该域的字段 define 与服务集合，UI 一个页面对一个文件。
- 每文件 50-200 行：import 开销小、字节编辑冲突面小、一屏可读。
- 命名 `%<层>-<域>-<名>`，`%` 前缀为仓库级公开绑定；名称即类型，程序不再靠猜测分类。

## 四、格式纪律

- 缩进与换行按本文件示例的规范格式；程序写字节最小编辑，人审查时看到的是稳定格式。不允许手写风格的个性排版——格式统一本身就是机器可读性的一部分。
- 注释只有两种：包集合里的 `;;` 二级分组、文件头的单行职责说明。SPDX 头与历史注释全部清除——这是程序管理的私有仓库，git 记历史。
- 空括号、占位注释、被注释掉的死代码一律删除（issue 里「空括号是什么意思」这类困惑的根源）。

## 五、与 issue.md 的对应

| issue | 结构根源 | 本条目的解法 |
|---|---|---|
| 固件/内核参数被当软件包 | 值形状与语义脱节 | P 目录 S2：包集合锚点唯一，字段归字段（G3） |
| 「添加」不知加进哪组 | 包组无明确归属语义 | S2 二级分组成为正式结构，添加弹窗选组 |
| 查看文件跳转无用 | UI 问题，但依赖文件即页面 | 文件即页面后，「查看代码片段」直接渲染本文件 |
| 空括号 | 手写残留 | 格式纪律清除 |
| shepherd start 不可编辑 | 代码嵌在数据里 | S4 脚本外置加形状收敛 |
| flatpak-profile-install 编排混乱 | 无标准形状 | S4 重写 |

## 五点五、验证纪律的分层：哪些阶段能保持逐字一致

实证结论：derivation 逐字一致只对**纯结构变换**成立。 shepherd 脚本外置（G4）本质上是表示变化——内嵌 gexp 文本与 `(local-file …)` 引用的序列化结果必然不同，强求逐字一致会让 G4 永远无法落地。因此验证分三层：

1. **纯结构变换（G1 目录、G2 导入、G5 机器维度、G6 路径、G7 装配根）**：derivation 逐字一致是硬红线。这些变换不改变任何求值结果，只改变代码的存放与引用方式；一旦漂移就是变换器错误。
2. **表示变化但语义不变（G4 shepherd 外置）**：验证降级为行为等价。home 服务经 guix-home-service-type 编进 system drv，home 改动必然传播——所以**不比较 system drv 哈希**，改比生成物：(a) 构建成功；(b) 外置脚本文件的内容与原内嵌逻辑逐字节一致（gexp 插值展开后）；(c) 服务文件的 provision/requirement/启动命令行按五点六裁决 1 的口径不变；(d) system shepherd.conf 的全部服务文件里，未触碰的逐字节相同，唯一变化经 guix-home 入口的服务项。
3. **语义有意改变**：不该出现在迁移里。出现即停，那是新功能不是迁移。

## 五点五补、G4 完成态与非 G4 遗留（2026-12-04）

G4 三个批次完成（19590a8a/5c8f0f6c/cf11cb32）：shepherd start 以 `make-forkexec-constructor` 与 `session-start` 包装两种形状为主（闸门例外见 S4），无 #$#~ 双 gexp、无动态 log-file、无 (modules …) 闭包；脚本资产在 files/scripts/。smartd 基线锚点全程逐字节不变。

非 G4 遗留（G6/后续处理）：
- winapps-watchdog 与 adhoc 的脚本仍在 dotfiles 包资产里，未复制到 files/scripts/。
- NM dispatcher 的 render-script 不属于 shepherd，是 NetworkManager 调度脚本。

## 五点六、G4 七项裁决（2026-12-04，基于 SHEPHERD-SCAN.md）

1. **argv 口径放宽**：判「脚本相关部分」——脚本内容逐字节（gexp 插值展开后）、脚本收到的参数、退出码/退出语义。argv[0] 与解释器前缀（`guile --no-auto-compile`、shell）属表示层，不比。理由：外置的本质就是表示变化，行为等价判据必须落在行为上。
2. **服务环境的求值时机**：shepherd 1.0.9 里 `make-forkexec-constructor` 不传 `#:environment-variables` 时继承守护进程**启动时**的环境；在服务定义顶层写 `(environ)` 得到的是服务文件**加载时**的快照；只有在 start 过程里求值的 `(environ)` 才含合成器之后经 `herd set-environment graphical-session …` 交接进来的显示变量。规则：不依赖图形会话的服务不写 `#:environment-variables`；依赖图形会话的服务写成 `(session-start #~(make-forkexec-constructor … #:environment-variables (environ) …))`。闸门协议（交接前 start 立即失败，`set-environment` 动作写入环境后启动闸门与依赖它的已启用服务（`auto-start? #f` 的 `kdeconnect` 除外，仍需手动 `herd start`），监视进程在合成器退出时停掉闸门、连带停掉依赖服务并清掉运行期变量）由 `lib/home/session.scm` 与 `files/scripts/graphical-session-watch` 实现。
3. **日志字面量**：可以写死 `/home/brokenshine/.local/state/shepherd/<名>.log`。多机档案共享同一用户，机器差异走 machines.scm，用户名不在其列。
4. **路径助手**：G4 不引入 `%repo-file`，沿用现有 `(dirname (current-filename))` 词法相对路径；参数化是 G6 的事。
5. **org 归档**：`docs/archive/guix/config.org` 是历史档案，tangle 工作流已冻结删除。`tmp/` 脚本移到 `files/scripts/` 后 org 不回写；org 里的脚本块文字在 G4c 散文迁移时注明「实迁 files/scripts/」。
6. **共享脚本**：udev 与 shepherd 共用的（switch-script）保留为 hardware.scm 里的 program-file/computed-file define，脚本内容外置到 files/scripts/ 后 define 只做引用拼装，消费点不动。
7. **构建期求值**：`spec->pkg` 保留在配置层，解析结果经 gexp 插值进脚本/argv；运行时脚本里禁止出现包名解析。

验证纪律沿用第二层：home 构建产物里 `shepherd-<名>.scm` 前后对比 + 上述 argv 口径 + 未触碰部分的 derivation 链不变。

## 六、改造顺序

每步独立跑 `guix system build -d` 比对基线 `/gnu/store/gz9xisfh8binaqp1ggwqf0m8cb4niy7z-system.drv`：

- **G1 目录重组**：modules/ 拆解到 lib/ 与 packages/，纯移动加 load 路径更新。
- **G2 词法自足**：机器分析生成每文件的精确 use-modules，展开 use-package-modules/use-service-modules，补全被 load 文件。
- **G3 字段归位**：伪集合拆开，包集合收敛锚点。
- **G4 shepherd 标准化**：脚本外置、start 形状收敛、日志字面化；重写 flatpak-profile-install 等 problem 服务。
- **G5 机器维度数据化**：消除配置体条件分支。
- **G6 路径参数化**：`%repo-file` 全面落地。
- **G7 装配根生成化**：load 列表拓扑排序由程序生成，验证后接管。

每步的变换器脚本留在 `docs/migration/split/` 旁，derivation 漂移时先修变换器。
