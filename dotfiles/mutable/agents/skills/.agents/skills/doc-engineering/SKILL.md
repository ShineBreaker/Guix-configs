---
name: doc-engineering
description: "校对/改写/落地技术文档：对照代码与 CLI/MCP 校验文档一致性、sync doc with code、把 PLAN/任务书做成用户文档、refs/*.md 与 CLI/MCP/源码漂移（doc-check.py 三轴审查：存在性/一致性/冗余），以及中文技术文档的风格与标点裁决。触发：校对文档 / 文档与实现不一致 / 把 PLAN 写成文档 / 中文标点与中英混排存疑 / 文档风格不统一——任一出现即调用。不用于一般写作润色。"
version: 0.2.0
license: MIT
metadata:
  hermes:
    tags: [doc-review, doc-rewrite, plan-to-doc, drift-check, CLI-sync]
    related_skills: [skill-authoring, single-source-doc-lint, unknown-discovery]
---

# Document Engineering

Three entry points, one checker, never trust a doc to stay
accurate without re-running it.

## 1. Three entry points — pick one, then go to §3

| Goal                                                          | Entry point     | See                             |
| ------------------------------------------------------------- | --------------- | ------------------------------- |
| "Is this doc accurate? What drifted?"                         | **check**       | §3 + `scripts/doc-check.py`     |
| "Expand / shrink / rewrite / align this doc to match reality" | **rewrite**     | §4                              |
| "Turn this PLAN/任务书/thread into a stable reference doc"    | **plan-to-doc** | §5 + `templates/plan-to-doc.md` |

If the user said any of: _校对 / 检查文档 / 文档还在不在 / 文档对不对 / sync doc / 扩写 / 改写 /
把 PLAN 做成文档 / 文档并入主文档_ — this skill fires.

## 2. When to fire (trigger signals)

- User names a doc path (`docs/agenote_mcp.md`, `README.org`, etc.) and asks
  whether it's accurate, missing features, or drifting from the tool it describes.
- User added a new CLI subcommand / MCP tool / API surface and asks to update
  the matching doc; or didn't ask but you can spot the gap.
- User hands you a PLAN / 任务书 / chat thread extract and says "make this a
  reference doc" / "把这个写成文档".
- User asks "扩写 README" / "扩写说明文档" with a target audience or scope.
- A doc is suspected of drift and either the user opens a session
  involving the tool it documents, or `scripts/doc-check.py` flags drift.

**Do NOT fire** for:

- Ad-hoc grammar / typo cleanup in one paragraph (just edit it).
- Translating a doc to another language (no tool needed; user does it or
  delegates to `nano-pdf` / a translator skill if one exists).
- Generating a brand-new doc from scratch with no source material (use
  `unknown-discovery` for discovery, then `plan-to-doc` if there's a plan).

## 3. Entry point: **check** (校对 / drift 体检)

The most common entry. Three questions to answer fast:

1. Does the doc match the tool/code/CLI/MCP it describes?
2. Does it cover the user's changes?
3. Are there silent rot patterns (duplicated with another doc, date-stamped
   filenames, links to missing files)?

**Run `scripts/doc-check.py` first.** It is the only artefact in this skill
that reads from outside the doc and reports ground truth — never trust a
L;DR summary of "looks accurate".

```bash
# 1. 体检：对照 CLI/MCP 当前实际输出 diff 文档
python3 scripts/doc-check.py /path/to/doc.md

# 2. 用 stdout 一份校对报告（也可以 --json 出 JSON 给下游消费）
python3 scripts/doc-check.py /path/to/doc.md --json
```

What `doc-check.py` knows how to detect (see `references/doc-review-checklist.md`
for the full 12-item human checklist that complements the script):

- **MCP/CLI surface drift**: if the doc names an MCP tool or CLI subcommand,
  verify it exists; if the doc lists N items, verify `agenote --help` lists the
  same N (loop the matcher the user wants).
- **Two-source-of-truth rot**: `references/2026-MM-DD-topic.md` per-session
  patterns, dates in filenames (vs. topic-based naming).
- **Self-contained violation**: doc references `~/.local/share/<agent>/tools/...`
  outside the skill tree.
- **Code-block claim drift**: any fenced command the doc asserts to "be in the
  repo" (e.g. `git rev-parse --show-toplevel`) — does the line exist?

After the script run, load `references/doc-review-checklist.md` for the human
review side (the script catches drift; the checklist catches prose-level rot).

**Always produce the report before deciding what to fix.** The report is the
input to entry point 4 (rewrite).

## 4. Entry point: **rewrite** (扩写 / 缩 / 对齐 / 合并)

Workflow:

1. **Re-read the doc** with `read_file` (NEVER trust the cached version from
   when the task started — docs rot in seconds).
2. **State the ground truth** from §3's report: here is what changed / what
   was missing.
3. **Pick a rewrite mode**:

   | Mode         | Use when                                                                             |
   | ------------ | ------------------------------------------------------------------------------------ |
   | **expand**   | Doc is too thin to cover new features (e.g. only 6 CLI subcommands listed out of 28) |
   | **contract** | Doc is bloated; user says "缩一缩" / "重点突出" / "去掉细节" — see `references/rewrite-recipes.md` |
   | **align**    | Doc disagrees with reality in specific sections — targeted `patch()` edits only      |
   | **merge**    | Two docs cover overlapping ground, user wants one canonical doc                      |

   **When picking `contract`, first sample 1-2 sibling docs in the same
   `docs/` directory** to learn the local "thinness" target (e.g. a 100 KB
   gril-plan file should contract to ~10-20 KB to match siblings). User's
   intent is "look like the others", not "hit a magic number".

4. **Apply edits** with `patch()` for targeted fixes, `write_file()` for full
   rewrites. NEVER print a code-block in the chat as a substitute for editing.
5. **Re-run §3's `doc-check.py`** to prove the rewrite didn't introduce new drift.
6. **Append to revision log**: every rewrite ends with `## 修订记录` (or similar
   section) — one bullet per change with the date and what drifted. Future
   checkers grep this to find "what changed".

When in doubt between `expand` and `align`: align first (fix the wrong sections),
then expand only if the user signals more coverage is wanted.

### 4.1 / 4.2 Recipes

Expansion (扩写) and contract (gril-plan → function spec) 的具体配方与反模式见 `references/rewrite-recipes.md`。

## 5. Entry point: **plan-to-doc** (PLAN / 任务书 / thread → 稳定参考文档)

The most fragile entry point — students get this wrong by treating the PLAN
as the final doc. Use `templates/plan-to-doc.md` as the skeleton.

**Workflow**:

1. **Locate the source**: PLAN.org / 任务书.md / thread transcript / chat export.
2. **Decide the audience**: future-self, other-agent, new-user, reviewer.
   Different audiences → different documents.
3. **Classify the source's structure** (it's almost always one of):
   - **Defect list / 任务书** (this is the most common — turn it into a
     "功能描述" doc with one section per fix; keep the verbatim verification
     evidence only when the user asks for it).
   - **Decision log** (multiple choices taken; audience needs "what did
     we decide and why").
   - **Workflow steps** (numbered procedures; the doc is mostly sections
     - commands).
   - **Conceptual explanation** (theory / why-things-are-this-way).
4. **Strip transient scaffolding**:
   - Timestamps → keep only meaningful "as of" markers.
   - Investigation transcripts → reduce to "verified by X" one-liners.
   - Agent reasoning → **strip entirely** (the user can't read it and you
     can't justify it later).
5. **Rewrite into the target voice**:
   - Reference doc voice = declarative, dry, third-person, command-first.
   - PLAN voice = imperative, hesitant, second-person, "let's try…" — strip
     all of that.
6. **Add provenance footer**: who wrote the source PLAN, when, what's the
   canonical source. Future readers need to know what to trust.
7. **Cross-link the source**: keep a pointer back to the original PLAN from
   the doc ("由 <task-doc> 在 <date> 提炼"), so the PLAN stays findable.

**Anti-pattern: 把 PLAN 原样搬进 docs/.** The PLAN mentions throwaway
investigation paths, agent hesitations, scratch IDs — none of which belongs
in a stable reference doc. The PLAN becomes a footnote, not the body.

## 6. Self-contained + progressive disclosure

- SKILL.md is the router (this file). Keep <500 lines.
- `scripts/doc-check.py` is the **runnable** artefact — that's the one
  thing the agent invokes at runtime.
- `references/` holds the per-topic detail (checklist, rewrite patterns,
  plan-to-doc template comments).
- `templates/` holds starting files the user copies and edits.

Backup = usable: backing up `~/.local/share/hermes/skills/productivity/doc-engineering/`
must capture `scripts/doc-check.py` too. Do not put it in
`~/.local/share/<agent>/tools/`.

## 7. Verification (same turn as any change to SKILL.md or scripts/)

When `scripts/doc-check.py` itself is modified or added, the same turn must
include a `hermes-verify-` ad-hoc verification:

1. Create N fixtures under `/tmp/hermes-verify-doc-*.md` covering: doc with
   no drift (matches CLI N=28), doc with N=27 (one missing), doc with
   non-existent MCP tool name, doc with stale date filename.
2. Print `PASS/FAIL` tally per fixture.
3. Clean up fixtures in a `try/finally`.
4. Print the scope line: "ad-hoc verification — not a test suite".

See `skill-authoring` §8 for the verification-evidence contract.

## 8. Pitfalls (real-session anti-patterns)

- **Write the diagnosis into the doc before a change proves it.** A plausible root cause is not a verified one — fix the doc the moment you *first* guess, and the guess becomes permanent false documentation. Sequence: hypothesize → apply the cheap test → if the symptom is unchanged, the hypothesis is dead → *then* rewrite the passage. Deleting a plausible-but-unrelated cache and seeing the same error is a cheap, fast experiment; doing it first is what produces "the docs confidently blame the wrong thing". Corollary: if you already wrote it, revert that passage rather than burying it under a correction note.
- **Trust doc-copy verbatim.** When the user pastes another agent's doc
  into a session and says "扩写这个", the source is just a starting point —
  it may already be wrong. Run §3 first, then rewrite.
- **Skip the date stamp.** Every reference doc needs a "as of <date>" or
  `## 修订记录` line so future checkers know when it was last verified.
- **Drop scratch commands in body.** Things like `cd /tmp/foo && agenote …`
  belong in a fenced example with the user's actual path substituted, not
  left as shell quotes.
- **Don't merge two docs without reading both.** If the user says "merge
  X and Y into Z", grep Z for any sentence also in X or Y; if you
  don't read both you'll keep the stale one and delete the correct one.
- **PLAN-to-doc pastes the agent's reasoning.** The user said this out
  loud: don't put your "I checked, here's why…" into the doc body.

## Out of scope

- Doc **translation** to another language — no skill needed; user or a
  dedicated translator skill handles it.
- Doc **infrastructure** (publishing pipelines, site generators) — that's
  `devtools/` territory (a separate skill would own it).
- Doc **linter / single-source-of-truth linting** as a _primary purpose_
  is `single-source-doc-lint` (sibling). This skill uses linting as one
  of three entry points; the other skill **owns** the linter design.
- Doc **generation from API schemas** (OpenAPI / jsonschema → markdown)
  is `devtools/` territory.

## References

- `references/doc-review-checklist.md` — 12-item human checklist complementing
  `doc-check.py` (machine-readable drift + manual prose rot = full coverage).
- `references/rewrite-patterns.md` — modes (expand/contract/align/merge) with
  worked workflows and anti-patterns.
- `references/rewrite-recipes.md` — expansion recipes and gril-plan → function-spec
  contract workflow.
- `references/audit-mode.md` — 三轴检查（存在性/一致性/冗余性）详细清单与报告格式。
- `references/plan-to-doc-template.md` — extended classification of source PLAN
  types (defect list / decision log / workflow steps / conceptual) and rewrite
  rules per type.
- `templates/doc-review.md` — review-report skeleton (machine + manual sections).
- `templates/plan-to-doc.md` — PLAN → reference-doc skeleton with provenance
  footer and cross-link back to source.
- `scripts/doc-check.py` — the checker; primary entry point for §3. Verified
  7/7 PASS against `docs/agenote_mcp.md` (ad-hoc verification,
  not a test suite — see §7 and `skill-authoring` §8 for the contract).

## 9. Audit Mode — 三轴检查

当用户说 `遍历文档检查是否与实现一致 / 简化 AGENTS.md / 文档校对 / 检查文档一致性 / 清理冗余文档` 或需对多文档做系统性体检时，启用本模式：存在性、一致性、冗余性三轴一次出报告，每项修复追溯到 ground truth。操作清单与报告格式见 `references/audit-mode.md`。


## 10. 中文技术文档风格与标点（style）

写、改、校中文文档时，风格问题按问题定位查 `references/style-guide/`，不要通读。规则强度按关键词分级：必须/只能（MUST）、禁止（MUST NOT）、应/建议（SHOULD）、可以（MAY）；上游是社区综合规范，业界无定论处按建议执行。

| 问题 | 文件 |
| --- | --- |
| 语气、人称、通俗度 | `references/style-guide/language-style.md` |
| 标题层级、段落、句子、目录 | `references/style-guide/structure.md` |
| 中英空格、列表/表格/图、数字单位 | `references/style-guide/content-elements.md` |
| 链接文案、引用、缩略语 | `references/style-guide/links-and-refs.md` |
| 全角半角、顿号逗号、书名号 | `references/style-guide/punctuation.md` |
| 文件名、产品名、术语一致性 | `references/style-guide/naming.md` |
| 拼写语法与工具链 | `references/style-guide/spelling-grammar.md` |
| 成稿前逐条自检 | `references/style-guide/cheatsheet.md` |

机械修标点后必须做一次语义复核：标点改动可能改变并列/从属关系，不能只看 diff 顺眼。上游核对：https://zh-style-guide.readthedocs.io/zh-cn/latest/ 。
