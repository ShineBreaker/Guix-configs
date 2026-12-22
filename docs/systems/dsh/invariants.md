# DSH 自建插件与四条不变量

## 自建插件（agent-extensions）

把 pi/omp 时代积累的共享扩展移植到 DSH，源码放 `profiles/agent-extensions/`，经 `link:../agent-extensions` 挂进 web profile 的 `dependencies` 与 `dsh.profile.bundles`。三个特性：

| 源扩展（pi/omp）         | DSH 行         | 作用面                                                                                   |
| ------------------------ | -------------- | ---------------------------------------------------------------------------------------- |
| `global-context`         | global-context | `systemPrompt.section`（order 10300）注入 + `/global-context`、`/fetchcontext` 命令      |
| `custom-shortcuts`       | （客户端半边） | Shift+Tab 切 plan 模式，见 `client.js`                                                   |
| （DSH 原生，无 pi 对应） | lifecycle      | `/dsh-services` / `/dsh-kill-others` / `/dsh-restart` 命令 + 会话头「清残留 / 重启」按钮 |

`link:` 部署的本地插件源码**改动不热载**（运行中 host 持有旧模块图），必须重启进程才生效；首次部署 lifecycle 后若按钮/命令不在，用 `kill <host-pid>` + `dsh web` 手动拉一次（鸡生蛋）。

### 四条不变量

1. **客户端半边不得注册 single 型槽位**。`kind: single` 槽位只允许一个注册者，激活顺序由服务可用性驱动（与 row 顺序无关）。自建 client 若与核心插件争同一个 single 槽（如 ui-plan 的 PlanChip），**后激活者抛 `already has a registration` 并被记为 `did not activate`，整页 boot 失败**——报错点名的 entry 往往是核心插件而非肇事的自建插件，极易误导。挂载体一律选 list 型槽（`conversation.input.left/right`、`conversation.session.header.actions` 等，注册带 `options.id` 即可并存）；`sessionId`/`useProjection` 属 session 作用域标准 kit，任何 session 槽照常注入。槽位清单与类型见 `dsh-client-ui-conversation` 的 `lib/types/client/contract/slots.d.ts`。判定：页面报 `web boot: N entries did not activate`（点名的常是核心 entry，如 `dsh-client-ui-plan: failed`），用 CDP 监听 console 可见 `single slot "..." already has a registration`；二分定位靠把 `dsh.profile.bundles` 临时砍到 `[dsh-base, dsh-web-app]` 再逐半加回。
2. **`cordis.patch.yml` 的 row 必须用裸包名**。客户端半边只有在 loader row 是精确包说明符时才被扫描到——`dsh-client-modules` 的 `exactPackageSpecifier` 拒绝任何含 `/` 的非 scoped 名（`dsh-agent-extensions/context` → `undefined`），`locatePkgJson` 随即放弃，`dsh.client` 声明被**静默跳过**：host 半边照常加载，浏览器半边永远不出现，且无任何报错。故本包只挂一行 `name: 'dsh-agent-extensions'`（`index.js` 内部再分派 global-context），**不要拆成子路径行**。判定：页面 `__DSH_BOOT__.entries` 里没有该条目，或 `/plugins/??dsh-agent-extensions/client.js` 返回 404。
3. **新增文件必须 `--restow`**。新增 `.js` 后没跑 `guix-center mutable-stow restow package=agents/dsh`，部署侧缺链 → `index.js` 的 `import "./xxx.js"` 失败 → **整个 bundle 静默消失**（global-context、lifecycle 一起没挂载），启动日志无显式报错。改完核对 `ls ~/.local/share/dsh/profiles/agent-extensions/`。
4. **`lib.js` 的由来**：本包经 `link:` 部署，模块 realpath 落在仓库源目录，Node 的 `node_modules` 父级检索够不到 `$DSH_HOME/profiles/node_modules` 的共享 fallback，因此 `@deepseek-ai/*` 一律不导入，用到的纯函数（`createUserMessage`、`assembleContextFor`、`renderPrompt`、`deadline`/`timeoutOf`/`TOOL_TIMEOUT`）在此复刻，**上游改语义须手动同步**。

> **未移植项**：pi 版的 `default-timeout`（给 bash 补 120s）不适用——DSH 内建 `@deepseek-ai/dsh-tool-call-timeout-policy`，bash 执行器自带 `timeoutMs: 60000`；该逻辑原本只针对 `ctx_*` 系列 MCP 工具，本机未接该 MCP。
