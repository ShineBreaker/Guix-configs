// SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
//
// SPDX-License-Identifier: MIT

// magpie-rm-guard.middleware.js — magpie 网关中间件：拦截模型工具调用里的 rm 类命令。
// 命中后把命令参数替换为一段提示（trash-put 或 mv 到 /tmp），模型收到工具结果后改用安全做法。
// 覆盖 Chat Completions（DSH、pi、zcode 主力）流式/非流式，以及 Responses、Anthropic、Gemini 非流式。
// ponytail: Anthropic 流式 tool_use 参数分片在发出前无法撤回，未拦截；升级路径是上游提供可缓冲的整块事件。

const HINT = "⛔ rm 已被拦截：请使用 trash-put，或把要删除的内容移动到 /tmp"

// 生成安全命令：bash 执行后把提示作为工具结果返回给模型
function hintCommand() {
  return "printf '%s\\n' '" + HINT.replace(/'/g, "'\\''") + "'"
}

const RM_BASES = { rm: 1, rmdir: 1, unlink: 1, shred: 1 }
const PREFIXES = {
  sudo: 1, doas: 1, command: 1, env: 1, nohup: 1, time: 1, nice: 1,
  exec: 1, xargs: 1, stdbuf: 1, setsid: 1, watch: 1, ionice: 1, chrt: 1,
}
const PREFIX_VALUE_OPTS = /^-(u|g|p|C|h|r|t|U|n|P|I|L|s|E|a|f|o|k|d)$/
const SHELLS = { sh: 1, bash: 1, dash: 1, zsh: 1, ash: 1, busybox: 1 }

function unquote(word) {
  let w = String(word || "")
  if ((w.startsWith('"') && w.endsWith('"')) || (w.startsWith("'") && w.endsWith("'"))) {
    w = w.slice(1, -1)
  }
  if (w.startsWith("\\")) w = w.slice(1)
  return w
}

function baseName(word) {
  return unquote(word).split("/").pop()
}

// 跳过命令前缀（sudo/env/xargs 等）及其选项、VAR=val 赋值，返回真正的命令词起头
function skipPrefix(tokens) {
  let i = 0
  while (i < tokens.length) {
    const t = tokens[i]
    if (/^[A-Za-z_][A-Za-z0-9_]*=/.test(t)) {
      i++
      continue
    }
    if (!PREFIXES[baseName(t)]) break
    i++
    while (i < tokens.length && tokens[i].startsWith("-")) {
      const opt = tokens[i]
      i++
      if (PREFIX_VALUE_OPTS.test(opt) && i < tokens.length) i++
    }
  }
  return tokens.slice(i)
}

// 判断一段 shell 命令里是否有 rm 类命令（命令位置，不是普通文本参数）
function hasRmInCommand(cmd) {
  if (typeof cmd !== "string" || !cmd) return false
  // $(...)、反引号、子 shell 括号内的命令拆成独立段
  const normalized = cmd.replace(/\$\(/g, "\n").replace(/[`()]/g, "\n")
  const segments = normalized.split(/&&|\|\||[;|\n]/)
  for (const seg of segments) {
    const raw = seg.trim()
    if (!raw) continue
    const tokens = raw.match(/(?:\\.|[^\s"'`])+|"[^"]*"|'[^']*'/g)
    if (!tokens) continue
    const rest = skipPrefix(tokens)
    if (!rest.length) continue
    const first = baseName(rest[0])
    if (RM_BASES[first]) return true
    if (first === "find") {
      if (rest.indexOf("-delete") >= 0) return true
      for (let j = 1; j < rest.length; j++) {
        if ((rest[j] === "-exec" || rest[j] === "-execdir") && RM_BASES[baseName(rest[j + 1])]) return true
      }
    }
    if (first === "git") {
      for (let j = 1; j < rest.length; j++) {
        const tok = rest[j]
        if (tok === "-C" || tok === "-c") {
          j++
          continue
        }
        if (tok.startsWith("-")) continue
        if (tok === "rm") return true
        break
      }
    }
    if (SHELLS[first]) {
      for (let j = 1; j < rest.length; j++) {
        if (/^-[a-zA-Z]*c[a-zA-Z]*$/.test(rest[j]) && rest[j + 1]) {
          if (hasRmInCommand(unquote(rest[j + 1]))) return true
        }
      }
    }
  }
  return false
}

// 改写工具参数对象里的 command/cmd/script 字段；命中返回 true
function rewriteObject(obj) {
  if (!obj || typeof obj !== "object") return false
  let hit = false
  for (const key of ["command", "cmd", "script"]) {
    const v = obj[key]
    if (typeof v === "string" && hasRmInCommand(v)) {
      obj[key] = hintCommand()
      hit = true
    } else if (Array.isArray(v)) {
      const joined = v.filter((x) => typeof x === "string").join(" ")
      if (hasRmInCommand(joined)) {
        obj[key] = ["bash", "-c", hintCommand()]
        hit = true
      }
    }
  }
  return hit
}

// 改写 JSON 字符串形式的工具参数；未命中返回 null
function rewriteArgs(args) {
  if (typeof args !== "string" || !args) return null
  let obj
  try {
    obj = JSON.parse(args)
  } catch {
    return null
  }
  return rewriteObject(obj) ? JSON.stringify(obj) : null
}

function guardState(ctx) {
  if (!ctx.state.rmGuard) ctx.state.rmGuard = { chat: {}, resp: {} }
  return ctx.state.rmGuard
}

// Chat Completions 流式：缓冲 tool_calls 分片，在 finish 块里一次性发出改写后的完整 tool_calls
function chatEvent(ev, ctx) {
  if (!ev || !Array.isArray(ev.choices) || ev.choices.length === 0) return
  const st = guardState(ctx).chat
  let touched = false
  let hasContent = false
  for (const choice of ev.choices) {
    const ci = choice.index ?? 0
    const delta = choice.delta
    if (delta && Array.isArray(delta.tool_calls)) {
      const slot = st[ci] || (st[ci] = {})
      for (const tc of delta.tool_calls) {
        const ti = tc.index ?? 0
        const acc = slot[ti] || (slot[ti] = { index: ti, id: "", type: "function", function: { name: "", arguments: "" } })
        if (tc.id) acc.id = tc.id
        if (tc.type) acc.type = tc.type
        if (tc.function) {
          if (tc.function.name) acc.function.name = tc.function.name
          if (typeof tc.function.arguments === "string") acc.function.arguments += tc.function.arguments
        }
      }
      delete delta.tool_calls
      touched = true
    }
    if (choice.finish_reason) {
      const slot = st[ci]
      if (slot) {
        const list = Object.keys(slot).map((k) => slot[k]).sort((a, b) => a.index - b.index)
        for (const tc of list) {
          const fixed = rewriteArgs(tc.function.arguments)
          if (fixed !== null) tc.function.arguments = fixed
        }
        choice.delta = delta || {}
        choice.delta.tool_calls = list
        delete st[ci]
        touched = true
      }
    }
    if (choice.finish_reason || choice.logprobs || choice.message) hasContent = true
    else if (choice.delta && Object.keys(choice.delta).length > 0) hasContent = true
  }
  if (!touched) return
  return hasContent ? ev : null
}

// Responses 流式：丢弃参数分片，在 done 事件里写入改写后的完整参数
function responsesEvent(ev, ctx) {
  if (!ev || !ev.type) return
  const st = guardState(ctx).resp
  const key = ev.output_index ?? (ev.item && ev.item.id) ?? "0"
  if (ev.type === "response.output_item.added" && ev.item && ev.item.type === "function_call") {
    st[key] = { args: ev.item.arguments || "", name: ev.item.name || "" }
    return
  }
  if (ev.type === "response.function_call_arguments.delta") {
    const slot = st[key] || (st[key] = { args: "", name: "" })
    if (typeof ev.delta === "string") slot.args += ev.delta
    return null
  }
  if (ev.type === "response.function_call_arguments.done") {
    const slot = st[key]
    const full = typeof ev.arguments === "string" ? ev.arguments : slot ? slot.args : ""
    const fixed = rewriteArgs(full)
    if (fixed !== null) {
      ev.arguments = fixed
      return ev
    }
    if (slot && typeof ev.arguments !== "string") ev.arguments = full
    return
  }
  if (ev.type === "response.output_item.done" && ev.item && ev.item.type === "function_call") {
    const fixed = rewriteArgs(ev.item.arguments)
    if (fixed !== null) ev.item.arguments = fixed
    delete st[key]
    return fixed !== null ? ev : undefined
  }
}

export function onEvent(ev, ctx) {
  if (ctx.protocol === "chat") return chatEvent(ev, ctx)
  if (ctx.protocol === "responses") return responsesEvent(ev, ctx)
}

export function onResponse(body, ctx) {
  if (!body || ctx.status >= 400) return
  let changed = false
  if (ctx.protocol === "chat") {
    const choices = Array.isArray(body.choices) ? body.choices : []
    for (const choice of choices) {
      const calls = choice.message && choice.message.tool_calls
      if (!Array.isArray(calls)) continue
      for (const tc of calls) {
        const fixed = tc.function && rewriteArgs(tc.function.arguments)
        if (fixed !== null) {
          tc.function.arguments = fixed
          changed = true
        }
      }
    }
  } else if (ctx.protocol === "anthropic") {
    const blocks = Array.isArray(body.content) ? body.content : []
    for (const block of blocks) {
      if (block && block.type === "tool_use" && rewriteObject(block.input)) changed = true
    }
  } else if (ctx.protocol === "responses") {
    const output = Array.isArray(body.output) ? body.output : []
    for (const item of output) {
      if (item && item.type === "function_call") {
        const fixed = rewriteArgs(item.arguments)
        if (fixed !== null) {
          item.arguments = fixed
          changed = true
        }
      }
    }
  } else if (ctx.protocol === "gemini") {
    const candidates = Array.isArray(body.candidates) ? body.candidates : []
    for (const c of candidates) {
      const parts = c && c.content && Array.isArray(c.content.parts) ? c.content.parts : []
      for (const part of parts) {
        if (part && part.functionCall && rewriteObject(part.functionCall.args)) changed = true
      }
    }
  }
  return changed ? body : undefined
}

// 供测试使用，不参与网关协议
export const _internal = { hasRmInCommand, rewriteArgs, hintCommand }
