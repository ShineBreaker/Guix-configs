# 散文与注释现状

配置真源是 lib/、packages/、files/ 下的 Scheme 与脚本资产；原 org 文学化配置已删除。设计原则见 STRUCTURE.md 零点五节，Scheme 注释格式由根 AGENTS.md 约束，并以 tools/check-scheme-comments.py 为权威检查器。

当前无需按旧命名块回填注释。新增或调整配置时，只把非显而易见的行为动机写成代码处的单行注释；更长的设计说明放在 docs/design/ 或 docs/scripts/ 对应文档，并让文档描述当前代码行为。
