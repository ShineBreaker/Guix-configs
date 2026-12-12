# Agent 上下文精简 Playbook

模型升级或技能集膨胀后，按本文件重跑一遍。目标不是“把文档删短”，而是**让该加载的内容在正确时机加载，让不该每轮加载的内容离开常驻路径**。

## 1. 先盘点，不动手

```bash
# 每轮加载的 AGENTS / CLAUDE 文件与字数
find . -name 'AGENTS.md' -o -name 'CLAUDE.md' | grep -v '/.git/' | while read f; do
  printf '%6s  %s\n' "$(wc -m < "$f")" "$f"; done

# 全局规则
for f in ~/.agents/context/00-core.md ~/.agents/context/INDEX.md ~/.agents/context/domains/*.md; do
  printf '%6s  %s\n' "$(wc -m < "$f")" "$f"; done

# skills：加载条数、描述字数
for d in ~/.agents/skills/*/; do
  [ -f "$d/SKILL.md" ] || continue
  printf '%5s  %s\n' "$(awk '/^description:/{f=1;next} f&&/^[a-z_-]+:/{exit} f' "$d/SKILL.md" | wc -m)" "$(basename "$d")"
done | sort -rn
```

真实调用记录从 DSH 会话读取，不要只 grep 名字：

```bash
python3 - <<'PY'
import os,json,subprocess,collections
root=os.path.expanduser('~/.local/share/dsh/sessions'); calls=collections.Counter()
for dp,_,fs in os.walk(root):
    for fn in fs:
        if not fn.endswith('.jsonl.zstd'): continue
        out=subprocess.run(['zstd','-dc',os.path.join(dp,fn)],capture_output=True).stdout
        for line in out.splitlines():
            if b'"type": "tool/call"' not in line: continue
            d=json.loads(line)
            if d.get('data',{}).get('name')!='skill': continue
            a=json.loads(d['data'].get('arguments') or '{}')
            calls[(a.get('name') or '').strip('/')]+=1
for k,v in calls.most_common(): print(v,k)
PY
```

盘完记三个数：每轮固定注入总量、按需文件总量、skills 目录条数与零调用条数。

## 2. 五类处置

| 类   | 判据                                                                    |
| ---- | ----------------------------------------------------------------------- |
| 删   | 删掉后行为不变，或平台已用系统提示/hook 提供同一约束                    |
| 挪   | 内容有效但位置不对（项目命令进 docs、判断类进 skill、确定性流程进脚本） |
| 改写 | 同义重复三遍以上，收成一个词；或写成“完成是什么样”而非“怎么做”          |
| 修   | 事实漂移、指针失效、重复段落、过时条目                                  |
| 保留 | 偏好、被否方案、机器环境、不报错的坑、半句约束、不可逆规则、带日期决策  |

## 3. 位置路由

- 每轮都要触发的规则（提交、发布、删除、回复）留根目录。
- 项目命令、发布步骤、配方进 `docs/`，根文件留一句“何时读”。
- 跨项目硬约束才进全局规则。
- “做 Y 之前先读 X”改成 hook 按路径注入（DSH 的 `dsh-agent-instructions` 已按读取路径注入子目录 `AGENTS.md`）。
- 同样输入同样输出改成脚本或 hook，不留人工步骤。
- 判断类知识进 skill 的 `references/`，SKILL.md 只留索引。

放置后确认三件事：注入机制真的会读到、stow 不会把它错误地软链接到 `$HOME`、docs 里的相对链接没断。

## 4. 先挪后压

整段搬，不边搬边改。不可逆规则原样搬。搬完在原文留一行索引，新文件顶部写清它服务谁。

## 5. 验证

1. 相对链接逐条检查存在性。
2. `grep` 旧文件名与旧标题，确认没有残留指针。
3. 生成“消失行”清单（`git diff -U0` 的 `-` 行），逐行对上确认过的删除。
4. 交给未参与精简的 agent，只给消失行与仓库，让它搜名词判断是否删过头。
5. 暗号验证：在应被注入的文件里埋 token，新会话读一个匹配路径的文件后问暗号，再读不匹配路径的文件做反向对照。
6. 结构验证：`guix-center repo-tools structor` 不会把删掉的目录树刷回来；`context-select.sh --check` 通过。
7. 需要 `guix-center home` 的改动单独标注“待部署生效”。

## 6. 基线（2026-11-11 本次）

| 项                |          精简前 |                        精简后 |
| ----------------- | --------------: | ----------------------------: |
| 根 AGENTS.md      |           3,598 |                         1,934 |
| 全局 00-core.md   |           1,775 |                         1,641 |
| DSH 端 INDEX 注入 |             622 | 0（改为无 selector 端才注入） |
| skills catalog    | 122 条 / 约 29k |                88 条 / 约 16k |
| dsh/AGENTS.md     |          24,522 |                        11,431 |
| mutable/AGENTS.md |          12,088 |                         7,306 |
| source/AGENTS.md  |           8,873 |                         6,305 |

搬出去的内容落在 `docs/systems/dsh/`、`docs/systems/system-mechanisms.md`、`docs/scripts/agents/new-pnpm-agent.md`、`docs/scripts/repo/stow.md`。

## 7. 已知边界

- 只归档了视频、设计、学术三族零调用 skill；系统与 Guix 类保留。
- `~/.agents/skills` 中部分 skill 不在仓库源，换机需 `askill install` 才能恢复。
- 子模块（Emacs、linux-setup）的 `CLAUDE.md` 与 `AGENTS.md` 不在本仓库精简范围，改动留在上游。
