# G4 批次一验证报告：home/desktop 五个 L 类服务

- 仓库分支：`migration/pure-scheme`
- 变换文件：`lib/home/desktop.scm`（5 个 `start`）；脚本资产：`tmp/clipsync.scm` → `files/scripts/clipsync.scm`
- 日期：2026-12-04
- 验证纪律：`STRUCTURE.md` 五点五节第二层（行为等价），验收口径按五点六节裁决 2 修正版与协调者确认的“未触碰服务文件与 derivation 输入不变，唯一变化经 guix-home 入口”。

## 1. 变换内容

5 个服务（`oo7-daemon`、`kdeconnect`、`mpris-proxy`、`poweralertd`、`clipsync`）：

- 拆掉 `#~(lambda args ((make-forkexec-constructor …) args))` 机械包装，`start` 直接是 `#~(make-forkexec-constructor …)`。
- 消除 `#$#~` 双 gexp；`#:environment-variables (environ)` 保留为构造函数的关键字参数（裁决 2 修正版 A）。
- `#:log-file` 改为字面量 `/home/brokenshine/.local/state/shepherd/<名>.log`。
- `clipsync` 的 `(local-file "../../tmp/clipsync.scm")` 改为 `(local-file "../../files/scripts/clipsync.scm")`；脚本内容逐字节不变（sha256 `1296cae6…`）。
- `provision`、`requirement`、`documentation`、`one-shot?`、`auto-start?`、`respawn?`、`stop`、`actions` 均未改。

## 2. 生成物对照

基线 home：`h1msmg15769p6j6s3rm6l0bzmxafx44k-home`（drv `9dy2ynfkcwnj8mwi3w08yi2dwzvhc5iw-home.drv`）。
变换后 home：`cjax5p7y310mjdc8ghqzy74k34ywvn2c-home`（drv `q1pjzakvyc8npdxzimmkzi5xaj6wnbwx-home.drv`）。

### 2.1 start 形式

生成文件都是单行，下表把 `<argv>` 展开在 §2.2。

| 服务 | 变换前 `#:start`（生成物） | 变换后 `#:start`（生成物） |
| --- | --- | --- |
| `oo7-daemon` | `(lambda args ((make-forkexec-constructor <argv> #:environment-variables (environ) #:log-file (string-append (or (getenv "XDG_STATE_HOME") (string-append (getenv "HOME") "/.local/state")) "/shepherd/" "oo7-daemon" ".log")) args))` | `(make-forkexec-constructor <argv> #:environment-variables (environ) #:log-file "/home/brokenshine/.local/state/shepherd/oo7-daemon.log")` |
| `kdeconnect` | 同上，名替换为 `kdeconnect` | 同上，名替换为 `kdeconnect` |
| `mpris-proxy` | 同上，名替换为 `mpris-proxy` | 同上，名替换为 `mpris-proxy` |
| `poweralertd` | 同上，名替换为 `poweralertd` | 同上，名替换为 `poweralertd` |
| `clipsync` | 同上，名替换为 `clipsync` | 同上，名替换为 `clipsync` |

对所有 5 个文件，把 `#:start` 的平衡形式替换成占位符后，前后文件的其余字节完全相同（`rest_identical=True`），即 `provision`/`requirement`/`documentation`/`one-shot?`/`respawn?`/`stop`/`actions` 与文件头 `eval-when`  preamble 都不变。

### 2.2 argv 口径核对（裁决 1：不比 argv[0] 与解释器前缀，比脚本相关部分、参数、退出语义）

| 服务 | 变换前 argv（除解释器前缀外的元素） | 变换后 argv | 结论 |
| --- | --- | --- | --- |
| `oo7-daemon` | `/gnu/store/74w14kk5xw7i1phhsj1k8yr1rjh3wxn2-oo7-0.7.3/libexec/oo7-daemon` | 同左 | 逐元素相同 |
| `kdeconnect` | `/gnu/store/x4c2jgw5c2c96qg7rq7qxpi2ahs4bfiy-kdeconnect-26.04.1/bin/kdeconnect-indicator` | 同左 | 逐元素相同 |
| `mpris-proxy` | `/gnu/store/r9yrlzbfpm9c599z3zfkjfkigx2asw3l-bluez-5.79/bin/mpris-proxy` | 同左 | 逐元素相同 |
| `poweralertd` | `/gnu/store/93das8il2b6s23rss6zg4v07zy6c35za-poweralertd-0.3.0/bin/poweralertd` `-s` | 同左 | 逐元素相同 |
| `clipsync` | `/gnu/store/ddz7grx7w2yg4dwljx5f64mam8vdfvhl-guile-3.0.9/bin/guile` `--no-auto-compile` `/gnu/store/dnni55pw2n2sblz59n03fc4zgxi9nymc-clipsync.scm` | 同左（脚本内容寻址路径不变） | 逐元素相同 |

退出语义：5 个仍是 `make-forkexec-constructor`，`one-shot?`/`respawn?` 未动；构造函数的进程退出码处理不变。

### 2.3 生成文件哈希

| 服务 | 变换前 sha256 | 变换后 sha256 |
| --- | --- | --- |
| `oo7-daemon` | `1629da2f…` | `825fbef4…` |
| `kdeconnect` | `f7ec0133…` | `b7662cba…` |
| `mpris-proxy` | `51f10458…` | `339cab31…` |
| `poweralertd` | `3d5fb65e…` | `2db7760c…` |
| `clipsync` | `3a066a96…` | `85ac4b5b…` |

哈希变化来自 §2.1 的 start 表示变化；其余字节相同（§2.1）。

## 3. 环境变量等价性证据（裁决 2 修正版 A）

- Shepherd 1.0.9 的 `make-forkexec-constructor` 默认 `environment-variables` 是 `(default-environment-variables)`，该参数定义为 `'()`；`exec-command` 随后执行 `(environ environment-variables)`。空表等于清空环境，因此**不能**删除关键字。
- 变换前生成物在 lambda 体内写 `#:environment-variables (environ)`；变换后直接构造函数里写 `#:environment-variables (environ)`。两处都是同一个 shepherd 进程的 `environ`，差异只是求值时机：前者在 start thunk 调用时，后者在服务文件 load/注册时。自动启动服务在同一个 shepherd 会话启动窗口内，环境不变；仓库里没有 `setenv` 消费者。
- 随后的 system 验证只按“未触碰服务文件与 derivation 输入不变”判断，不再要求 system drv 字面不变（home 经 `guix-home-service-type` 编进 system）。

## 4. system 侧回归

- 基线 system drv：`gz9xisfh8binaqp1ggwqf0m8cb4niy7z-system.drv`（store `bxx3pfna…`）。
- 变换后 system drv：`pbvj95d423zb6khw6akjfz6hb5kp7xvx-system.drv`（store `fiprx2ky…`）。
- 顶层 drv 的 10 个 `.drv` 输入中 9 个完全相同；唯一变化是 `boot.drv`。`boot` 内容在把 `shepherd.conf` 路径归一化后逐字节相同（只从 `h9552q4…` 换成 `b696m1jv…`）。`system-builder` 只差 boot 符号链接，属于同一传播链。
- system 的 `shepherd.conf` 有 98 个服务文件：97 个路径不变，唯一变化是 `guix-home-brokenshine.scm`（home 环境入口）。
- `shepherd-smartd.scm` 仍是 `/gnu/store/w6yfxiarcrgxvbdwgzvrr28xgkbxzmgg-shepherd-smartd.scm`，sha256 `32f8ea4e…`，与基线逐字节相同。基线 smartd 内容同时保留在 `/tmp/g4-before/`（本次验证的工作目录，不入库）。

## 5. 踩到的坑

1. **`home build home.scm` 在当前分支不可用**：`home.scm` 不自带 `(load …)`，单独求值时报 `%home-desktop-packages` 未绑定（`guix home` 的用户模块只有 `(gnu home)`）。本次用 `-e` 包装 `(load "config.scm") %home` 完成 home 构建，并补上 `(gnu system)`、`(gnu services)`、`(gnu system shadow)` 三个 guix-system 用户模块，否则 `guix home` 的求值模块里 `%base-packages`/`simple-service` 也未绑定。这是既有布局问题，G4 未修改 `home.scm`；后续需要在家环境入口或装配根（G6/G7）解决，否则新环境无法按文档命令独立构建。
2. **裁决 2 原前提错误**：Shepherd 1.0.9 默认是空环境，不是继承；已按协调者答复改为保留 `#:environment-variables (environ)` 的修正版 A。
3. **`tmp/` 被 gitignore，`git mv` 不可用**：`tmp/clipsync.scm` 不在版本库，实际做法是复制到 `files/scripts/clipsync.scm` 后删除 `tmp/` 里的残骸；提交只新增 `files/scripts/clipsync.scm`。
4. **生成文件是单行**：前后对比不能直接读 diff，本次用括号扫描提取 `#:start` 平衡形式，再比较“其余字节”与 argv/关键字，避免把整行 store 路径噪音当行为变化。
5. **`(environ)` 求值点前移**：从 start thunk 调用时前移到服务文件 load 时。裁决 A 已接受同一会话假设；若将来有服务依赖手动 `herd start` 时的环境变化，需要单独评估。

## 6. 复现命令

```sh
# home 构建（当前分支需要 -e 包装，见坑 1）
/gnu/store/c6ha2q0cyd0jk4xqpkxqczbikhfs4prp-guix-command \
  time-machine -C source/channel.lock -- home build \
  -e '(begin (use-modules (gnu system) (gnu services) (gnu system shadow)) (load "config.scm") %home)'

# system 构建
/gnu/store/c6ha2q0cyd0jk4xqpkxqczbikhfs4prp-guix-command \
  time-machine -C source/channel.lock -- system build config.scm

# 生成物：<home>/files/.config/shepherd/init.scm 指向 shepherd.conf，
# 从 shepherd.conf 取 shepherd-<名>.scm 的 store 路径后对比。
```
