# DSH 认证与远程访问

## 认证与会话机制

- **启动 Token**：进程启动时生成随机 Launch Token，仅供包装器脚本一次性换取 Session Cookie。
- **持久化 Cookie**：换取的 Cookie 由 `$DSH_HOME/.credentials.yaml` 中的持久化密钥 HMAC-SHA256 签名，默认 30 天，**跨服务重启依然有效**。
- **凭据或核心版本一变，旧 Cookie 全部作废**：`.credentials.yaml` 被重写（密钥轮换）或核心大版本升级换新密钥树，已签发 Cookie 一律验签失败。此时 `dsh web` 走「端口已监听 + 干净 URL」路径，页面停在 `dsh web authentication required`（401），而服务日志一切正常——**这是握手问题，不是服务挂了**。判定：`stat ~/.local/share/dsh/.credentials.yaml` 的 mtime 晚于上次握手，或查 chromium `dsh` profile 的 Cookies 库里 `127.0.0.1` cookie 的签发时间。修法就是 `dsh web --reauth`（旗标细节见 [docs/scripts/agents/dsh.md §dsh web](../../scripts/agents/dsh.md)）。

## 远程访问（Tailscale Serve → 手机/平板操控）

本仓库将 dsh 绑定到 `127.0.0.1` 并传入受信主机名参数，但不提供 Tailscale 客户端或守护进程。远程访问要求操作者另行安装并运行 Tailscale，再配置 Serve 反向代理。

**架构**：dsh 永远绑 `127.0.0.1`（CLI 故意拦 `--host 0.0.0.0`，提示 RCE 风险），远程流量经 `tailscale serve` 反代进入：`手机浏览器 → https://<尾网主机名> → tailscaled(443, WireGuard) → 127.0.0.1:3080`。只在尾网内可达，不暴露公网。

**两道门**：

1. **fence（`isTrustedApiRequest`）**：校验每个 `/api` 请求的 Host 头——loopback 恒放行；非 loopback 须命中 `--trusted-host` 白名单（serve 反代注入的 Host 是尾网主机名，所以必须带上它启动）。同时拦 `sec-fetch-site: cross-site` 与跨站 Origin（实测 403）。
2. **认证 cookie 按 authority 绑定**：名字与 payload 都按 `sha256(host)` 算——手机 cookie 绑尾网主机名，本机 chromium cookie 绑 `127.0.0.1`，**两套共存互不干扰**；无 `Secure` 标志故经 serve 的 https 也能发；HttpOnly SameSite=Strict，30 天。

**一次性开通**：在 Tailscale 后台启用 Serve（打开提示的 `login.tailscale.com` 链接），再在已运行的客户端上配置反代。

```bash
sudo tailscale serve --bg --https=443 http://127.0.0.1:3080
```

**服务端受信主机名**：Guix Home 的 dsh web 服务以 `--trusted-host brokenshine-laptop.tail3889e8.ts.net` 启动。若外部配置的 Tailscale Serve 使用其他主机名，须让服务端参数与 Serve 注入的 Host 一致。

- **fence 拦截判定**：远程开页 401 = cookie 问题（重新握手）；403 = 实例没带 `--trusted-host`（跑一次 `dsh web` 自动重启修复）。典型症状是手机页面能开但会话列表空 + `directoryPicker/list HTTP 403`——页面壳（静态文件）不受 fence 约束，**不是开了新 profile**（服务端会话只有一份）。
- **目录选择器后端**：本机无 zenity/kdialog 时 boot 即解析为 `browse`（应用内逐级浏览，天生支持远程）；`native`（OS 弹窗）只在 loopback + 本机显示会话 + 选择器齐备时挂载，远程浏览器够不到 OS 对话框是其设计边界。装 `zenity` 后下次重启实例自动切 native，本机窗口体验更好，远程仍走 browse。
