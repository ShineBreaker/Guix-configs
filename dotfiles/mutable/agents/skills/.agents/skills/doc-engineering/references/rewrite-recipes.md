# 扩写与压缩的具体配方

配套 `rewrite-patterns.md` 的 expand / contract 两种模式。

## 4.1 Expansion-specific advice (the user's most common ask)

For `扩写 X 文档` tasks, the bias is usually "make it cover what the tool actually does". Recipe:

1. Run the tool's `--help` (or equivalent) and paste the verbatim output as the structural backbone — but **transcribe** into the doc's voice, don't dump raw text.
2. Cover four lenses:
   - **What** (the feature/topic itself)
   - **When** (trigger signals — when does the user reach for this?)
   - **Why** (motivation the original doc lacked)
   - **How** (worked example using the user's own project, not an abstract one)
3. Rewrite outdated statements in place instead of appending a "已落地修复" / "变更记录" section — history belongs to git; the doc states current behavior only. Keep a "已知缺陷" section only for defects that are still open.

## 4.2 Contract-specific advice (turning implementation history into a function spec)

When the source doc is a **gril-stage implementation plan** (long, full of "P0-P8 阶段" / "实施前更正记录" / "gril session" / "fact_id=") and the underlying work is **already done** (code lives in `config.org` / 蓝图 / scripts/ 文件), `contract` is the right mode — but the user is really asking for a **功能说明 (function spec)**, not "缩 30% 保持同等结构".

**User intent signal**:

> "我只需要一个用来说明相关功能的文档，参考其他文档的风格即可，不需要写非常多非常细，细的放到代码里面 (config.org) 解释会更好"

**Workflow** (recipe for this specific shape):

1. **Sample sibling docs first** — `wc -l docs/*.md` + read 1-2 to learn the local thinness target. Aim for that band, not arbitrary "30-50%".
2. **§0 决策表 + §接手必读** — **保留** (these are loaded in skill calls and referenced as 固定说法 like "§9.4.5 陷阱四条")
3. **§N 实施步骤 P0-P8 → §1 用法 + §3 已知陷阱** — implementation history is not usage. Demote step-by-step narrative; keep only the 3-4 most fatal pitfalls (use "see source/config.org `* <Topic>` 章节" for the rest)
4. **§验收清单 → 删** (the work is already done; the verification log belongs in git history, not the function spec)
5. **§X 编号保留** — agents and humans alike cite "§9.4.5" as a fixed phrase; renumbering breaks every cross-reference
6. **行号锚点 (`foo.scm:1280`) → 章节引用 (`foo.scm §8.5`)** — line numbers drift, section anchors don't
7. **代码块 ≤ 30 行** — full code lives in the source file; the doc only shows syntax, command, or a tiny pattern, with a pointer
8. **No backups / no "## 修订记录 (older versions)"** — those belong in git; the spec doc is single-version

**Anti-pattern (踩过的坑)**:

- ❌ **Cut into 11 sub-files** (`docs/<topic>/README.md` + 10 numbered files) — the user wanted "一个" (one) function-spec doc. Splitting is a _response_ you might consider, not a _goal_ the user asked for.
- ❌ **Keep "P0-P8 阶段" narrative** — that's process, not product. Future readers don't need to know you did it in 8 phases.
- ❌ **Invent implementation details** that aren't in the actual code (e.g. "live user uses PAM allow-empty-passwords #t") — the doc must match reality, not what the gril session thought reality was.
- ❌ **Reach for "clarify" too early** — when the user's one-line ask clearly maps to "function spec matching sibling docs", just go do it. Save `clarify` for genuinely ambiguous trade-offs (e.g. "where to put the backup").

**Empirical result**: `docs/operations/iso-build.md` from 110 KB / 2155 lines → 12.8 KB / 268 lines (88% reduction) in one rewrite. The resulting doc points readers to `source/config.org` `* Live ISO` 章节 for code detail — single source of truth preserved.
