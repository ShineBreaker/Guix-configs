// SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
//
// SPDX-License-Identifier: MIT

// magpie-context.hooks.mjs — 把 context-select.sh 的上下文注入决策搬到 magpie 网关 hook。
// Bun 宿主可用 node:fs 读绝对路径（middleware 不行），故在 onRequest 改请求体并返回 clone。
// 门控语义与 INJECT_MAP 与 immutable/.agents/context-select.sh 保持一致：
//   always 恒注入；git 从 cwd 向上 8 层找 .git；platform:dsh 仅 dsh agent。
import { readFileSync, statSync } from "node:fs"
import { join, dirname, resolve } from "node:path"
import { homedir } from "node:os"

// 有序：恒注入在前，域文件在后（照抄 context-select.sh 的 INJECT_MAP）
const ENTRIES = [
  ["00-core.md", "always"],
  ["INDEX.md", "always"],
  ["domains/coding.md", "git"],
  ["domains/verify.md", "git"],
  ["domains/agent-ops.md", "always"],
  ["domains/dsh-sandbox.md", "platform:dsh"],
]

// mtime + size 缓存：改 context 文件自动生效，无须重启 hook host
const cache = new Map()

function read(path) {
  try {
    const st = statSync(path)
    const hit = cache.get(path)
    if (hit && hit.mtime === st.mtimeMs && hit.size === st.size) return hit.text
    const text = readFileSync(path, "utf8")
    cache.set(path, { mtime: st.mtimeMs, size: st.size, text })
    return text
  } catch {
    return null
  }
}

function inGit(cwd) {
  let dir = resolve(cwd || process.cwd())
  for (let i = 0; i < 8; i++) {
    try {
      if (statSync(join(dir, ".git"))) return true
    } catch {
      // 没有 .git，继续向上
    }
    const parent = dirname(dir)
    if (parent === dir) return false
    dir = parent
  }
  return false
}

function passes(gate, platform, git) {
  for (const part of gate.split("+")) {
    if (part === "always") continue
    if (part === "git") {
      if (!git) return false
      continue
    }
    if (part.startsWith("platform:")) {
      const names = part.slice("platform:".length).split(",")
      if (!names.includes(platform)) return false
      continue
    }
    return false
  }
  return true
}

function platformOf(ctx, options) {
  const agent = String(ctx?.caller?.agent || ctx?.agent || "")
  const map = options.platformByAgent || {}
  return map[agent] || (agent === "dsh" ? "dsh" : "generic")
}

function contextText(ctx, options) {
  const dir = options.contextDir || join(homedir(), ".agents", "context")
  const platform = platformOf(ctx, options)
  const cwd = ctx?.cwd || process.cwd()
  const git = inGit(cwd)
  const blocks = []
  for (const [file, gate] of ENTRIES) {
    if (!passes(gate, platform, git)) continue
    const text = read(join(dir, file))
    if (text == null) continue
    blocks.push("# context/" + file + "\n\n" + text)
  }
  return blocks.join("\n\n---\n\n")
}

// hasOwn / inject 照搬 @magpie-community/middleware-system-prompt 的 give() 四协议写法
function hasOwn(body, ctx) {
  switch (ctx.protocol) {
    case "anthropic": {
      const s = body.system
      return !(s === undefined || s === null || s === "" || (Array.isArray(s) && !s.length))
    }
    case "chat": {
      const first = Array.isArray(body.messages) ? body.messages[0] : null
      return !!first && (first.role === "system" || first.role === "developer")
    }
    case "responses":
      return typeof body.instructions === "string" && !!body.instructions
    case "gemini": {
      const s = body.systemInstruction || body.system_instruction
      return !!(s && Array.isArray(s.parts) && s.parts.length)
    }
  }
  return true
}

function inject(body, ctx, prompt, options) {
  if (!prompt) return
  const over = !!options.override || !hasOwn(body, ctx)
  const before = options.position === "prepend"
  switch (ctx.protocol) {
    case "anthropic": {
      const s = body.system
      if (s === undefined || s === null || s === "" || (Array.isArray(s) && !s.length)) {
        body.system = prompt
      } else if (over) {
        if (typeof s === "string") {
          body.system = before ? prompt + "\n" + s : s + "\n" + prompt
        } else if (Array.isArray(s)) {
          const block = { type: "text", text: prompt }
          if (before) s.unshift(block)
          else s.push(block)
        }
      }
      break
    }
    case "chat": {
      if (!Array.isArray(body.messages)) break
      const first = body.messages[0]
      if (!first || (first.role !== "system" && first.role !== "developer")) {
        body.messages.unshift({ role: "system", content: prompt })
      } else if (over) {
        if (typeof first.content === "string") {
          first.content = before ? prompt + "\n" + first.content : first.content + "\n" + prompt
        } else if (Array.isArray(first.content)) {
          const part = { type: "text", text: prompt }
          if (before) first.content.unshift(part)
          else first.content.push(part)
        }
      }
      break
    }
    case "responses": {
      const s = body.instructions
      if (typeof s !== "string" || !s) body.instructions = prompt
      else if (over) body.instructions = before ? prompt + "\n" + s : s + "\n" + prompt
      break
    }
    case "gemini": {
      const key = body.system_instruction && !body.systemInstruction ? "system_instruction" : "systemInstruction"
      const s = body[key]
      if (!s || !Array.isArray(s.parts) || !s.parts.length) {
        body[key] = { parts: [{ text: prompt }] }
      } else if (over) {
        if (before) s.parts.unshift({ text: prompt })
        else s.parts.push({ text: prompt })
      }
      break
    }
  }
}

export async function onRequest(body, ctx) {
  const options = {
    contextDir: join(homedir(), ".agents", "context"),
    override: true,
    position: "append",
    platformByAgent: { dsh: "dsh" },
    ...(ctx?.options || {}),
  }
  const text = contextText(ctx, options)
  // 最小调试输出：不打印 prompt 全文或凭据
  console.log(
    "[magpie-context] agent=" + String(ctx?.caller?.agent || ctx?.agent || "") +
      " cwd=" + String(ctx?.cwd || "") + " text.length=" + text.length,
  )
  inject(body, ctx || {}, text, options)
  return body
}
