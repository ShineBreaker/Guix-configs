#!/usr/bin/env python3
"""G2 导入生成器：把配置仓库的 use-modules 改写成「词法自足」的覆盖清单。

按 docs/design/STRUCTURE.md S9：每文件 use-modules 恰好覆盖本文件符号，不多不少；
use-package-modules / use-service-modules 展开为显式 use-modules；被 load 的文件
同样自足；导入顺序沿用仓库既有顺序（模块首次出现的先后），不重排。

判据不是「能编译」，而是
  guix time-machine -C source/channel.lock -- system build config.scm -d
输出逐字不变（基线 /gnu/store/gz9xisfh8binaqp1ggwqf0m8cb4niy7z-system.drv）。
导入影响 gexp 编译与宏展开：多一个或少一个都可能改变 builder。

用法（在配置仓库根执行）：
  python3 docs/migration/split/gen_imports.py --dump
      转储模块导出表（guix time-machine repl，产物在 --workdir，默认 $TMPDIR/g2-imports）
  python3 docs/migration/split/gen_imports.py --report
      打印每文件导入数对照、覆盖清单、未解析残留、新增归属模块
  python3 docs/migration/split/gen_imports.py --rewrite-all [--dry-run]
  python3 docs/migration/split/gen_imports.py --rewrite FILE [--dry-run]

实现要点（都是踩过的坑）：
  * 用 Guile 自己的读取器读文件（read_ast.scm 用 read-hash-extend 展开 #~/#$），
    不用正则扫符号；
  * 词法作用域遍历求自由符号；quote/quasiquote/gexp 体内不算引用，只有
    unquote/ungexp 片段算；`(k unquote v)` 是 `(k . (unquote v))` 的打印形式，
    尾部按转义处理；gexp 体内自带的 (use-modules …) 是构建期代码，原样保留，
    也不能因为它在体内就删掉文件头对应导入（反之亦然）；
  * 记录字段位（operating-system / *-configuration / shepherd-service …
    的直接字段头）只在「全仓从未出现在表达式位」时豁免为关键字；
  * 每个自由符号取「该文件编译时可见顺序里最后一个提供者」；再用变量同一性
    （gid：转储时按 eq? 分组）校验新顺序解析到的变量与旧顺序一致，不一致就把
    旧提供者追加到导入尾部，保证遮蔽顺序不变；
  * 环境自带模块（guix %user-modules：(gnu system)、(gnu services)、
    (gnu system shadow)，以及 (guile)）不写进文件头；
  * (gnu) 是聚合模块，不导入；其符号按真正的提供模块归因。
"""
import argparse
import json
import os
import re
import subprocess
import sys
from collections import OrderedDict

HERE = os.path.dirname(os.path.abspath(__file__))
GUIX = os.environ.get('GUIX_COMMAND', 'guix')
READER_SCM = os.path.join(HERE, 'read_ast.scm')
DUMP_SCM = os.path.join(HERE, 'dump_exports.scm')


# ---------------------------------------------------------------- 环境与工具
def guix_repl(repo, script):
    lock = os.path.join(repo, 'source/channel.lock')
    return subprocess.run([GUIX, 'time-machine', '-C', lock, '--', 'repl'],
                          input=script, cwd=repo, capture_output=True, text=True)


def files_of(repo):
    files = ['config.scm', 'home.scm', 'machines.scm', 'source/information.scm']
    for d in ('lib/system', 'lib/home', 'lib/shared', 'packages', 'machines', 'files/kernel'):
        p = os.path.join(repo, d)
        if os.path.isdir(p):
            for f in sorted(os.listdir(p)):
                if f.endswith('.scm'):
                    files.append(os.path.join(d, f))
    return files


def slug(path):
    return ''.join(c if (c.isalnum() or c in '.-') else '_' for c in path)


def ensure_ast(repo, work, files):
    """用 Guile 读取器把每个文件规范化成「一行一个顶层 form」。"""
    ast = os.path.join(work, 'ast')
    os.makedirs(ast, exist_ok=True)
    r = subprocess.run(['guile', '--no-auto-compile', READER_SCM, repo, ast] + files +
                       ['source/channel.lock'], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(r.stderr)
    return ast


def spec_list(repo, ast, files):
    """所有文件声明过的模块（use-modules 的 spec + use-package/service-modules 展开），
    再加 harness 的 %user-modules 与 (gnu) 的 %public-modules 候选。"""
    specs = []

    def add(spec):
        if spec and spec not in specs:
            specs.append(spec)

    for f in files:
        for form in parse(open(os.path.join(ast, slug(f) + '.sexp')).read()):
            if not (isinstance(form, list) and form and isinstance(form[0], Sym)):
                continue
            head = str(form[0])
            if head == 'use-modules':
                for sp in form[1:]:
                    if isinstance(sp, list):
                        add(base_module(to_text(sp)))
            elif head in ('use-package-modules', 'use-service-modules', 'use-system-modules'):
                kind = {'use-package-modules': 'gnu packages',
                        'use-service-modules': 'gnu services',
                        'use-system-modules': 'gnu system'}[head]
                for tok in form[1:]:
                    if isinstance(tok, Sym):
                        add('(%s %s)' % (kind, tok))
    for e in ('(guile)', '(gnu)', '(gnu system)', '(gnu services)', '(gnu system shadow)',
              '(gnu system file-systems)', '(gnu system mapped-devices)',
              '(gnu system keyboard)', '(gnu bootloader)', '(gnu bootloader grub)',
              '(gnu services base)', '(gnu packages)', '(gnu packages base)'):
        add(e)
    return specs


def dump_exports(repo, work, ast, files):
    """跑 dump_exports.scm 得到 idx|symbol|gid 三列表。"""
    specs = spec_list(repo, ast, files)
    head = ['(define specs (list'] + ["  '%s" % s for s in specs] + ['))', '']
    script = '\n'.join(head) + open(DUMP_SCM, encoding='utf-8').read()
    r = guix_repl(repo, script)
    rows = [ln for ln in r.stdout.splitlines()
            if re.match(r'^[0-9]+\|[^|]+\|[0-9-]+$', ln)]
    if not rows:
        sys.exit('导出表转储失败：' + r.stderr[-2000:])
    open(os.path.join(work, 'specs.json'), 'w').write(json.dumps(specs))
    open(os.path.join(work, 'dump.raw'), 'w').write('\n'.join(rows) + '\n')
    print('导出表：%d 模块，%d 条绑定' % (len(specs), len(rows)))


# ---------------------------------------------------------------- sexp 解析
class Sym(str):
    __slots__ = ()


class Kw(str):
    __slots__ = ()


class Num(str):
    __slots__ = ()


class Str(str):
    __slots__ = ()


class Ch(str):
    __slots__ = ()


class Bool(str):
    __slots__ = ()


class Vec(list):
    __slots__ = ()


class Dot:
    __slots__ = ()


DOT = Dot()


def parse(text):
    i, n, out = 0, len(text), []
    while True:
        while i < n and text[i].isspace():
            i += 1
        if i >= n:
            return out
        datum, i = parse1(text, i)
        out.append(datum)


def parse1(text, i):
    n = len(text)
    ch = text[i]
    if ch in '([':
        lst = []
        i += 1
        while True:
            while i < n and text[i].isspace():
                i += 1
            if i >= n:
                raise ValueError('eof in list')
            if text[i] in ')]':
                i += 1
                return lst, i
            if text[i] == '.' and (i + 1 >= n or text[i + 1].isspace() or text[i + 1] in ')]'):
                i += 1
                lst.append(DOT)
                continue
            d, i = parse1(text, i)
            lst.append(d)
    if ch == '"':
        i += 1
        buf = []
        while text[i] != '"':
            if text[i] == '\\':
                buf.append(text[i:i + 2])
                i += 2
            else:
                buf.append(text[i])
                i += 1
        return Str(''.join(buf)), i + 1
    if ch == "'":
        d, i = parse1(text, i + 1)
        return [Sym('quote'), d], i
    if ch == '`':
        d, i = parse1(text, i + 1)
        return [Sym('quasiquote'), d], i
    if ch == ',':
        if text[i + 1] == '@':
            d, i = parse1(text, i + 2)
            return [Sym('unquote-splicing'), d], i
        d, i = parse1(text, i + 1)
        return [Sym('unquote'), d], i
    if ch == '#':
        nxt = text[i + 1]
        if nxt == '(':
            v, i = parse1(text, i + 1)
            return Vec(v), i
        if nxt == '\\':
            j = i + 2
            j += 1
            while j < n and text[j] not in '()[]"; \n\t':
                j += 1
            return Ch(text[i:j]), j
        if nxt == ':':
            j = i + 1
            while j < n and text[j] not in '()[]"; \n\t':
                j += 1
            return Kw(text[i:j]), j
        if nxt in 'tf':
            return Bool(text[i:i + 2]), i + 2
        j = i + 1
        while j < n and text[j] not in '()[]"; \n\t':
            j += 1
        return Num(text[i:j]), j
    j = i
    while j < n and text[j] not in '()[]";\'`,' and not text[j].isspace():
        j += 1
    tok = text[i:j]
    if re.fullmatch(r'[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?', tok):
        return Num(tok), j
    return Sym(tok), j


def to_text(node):
    if isinstance(node, Sym) and not isinstance(node, (Kw, Num, Str, Ch, Bool)):
        return str(node)
    if isinstance(node, (Kw, Num, Bool, Ch)):
        return str(node)
    if isinstance(node, Str):
        return '"%s"' % node
    if isinstance(node, Vec):
        return '#(' + ' '.join(to_text(x) for x in node) + ')'
    if isinstance(node, list):
        return '(' + ' '.join('.' if x is DOT else to_text(x) for x in node) + ')'
    return str(node)


def base_module(sp):
    s = sp.strip()
    if s.startswith('(('):
        d = 0
        for i, ch in enumerate(s):
            if ch == '(':
                d += 1
            elif ch == ')':
                d -= 1
                if d == 1:
                    return s[1:i + 1]
    return s


# ---------------------------------------------------------------- 分析
def build_report(repo, files, work, ast):
    WORK = work
    AST = ast
    SPECS = json.load(open(os.path.join(WORK, 'specs.json')))
    # ---------------------------------------------------------------- exports table
    mod_exports = OrderedDict()
    for spec in SPECS:
        mod_exports[spec] = set()
    GID = {}   # spec -> sym -> gid（同一变量在不同模块重导出时 gid 相同）
    for spec in SPECS:
        GID[spec] = {}
    for ln in open(os.path.join(WORK, 'dump.raw')):
        parts = ln.strip().split('|')
        if len(parts) != 3:
            continue
        spec = SPECS[int(parts[0])]
        if parts[1] in GID[spec]:
            continue
        GID[spec][parts[1]] = int(parts[2])
        mod_exports[spec].add(parts[1])

    # (guile) 是每个模块的隐式依赖（guix %user-modules 之前就有），
    # 其绑定不算任何具体模块的提供，否则核心符号会被误判成需要导入。
    # (gnu) 只做 #:use-module/#:re-export 聚合，导入它等于导入其下层模块；
    # 目标形态里不再导入 (gnu)，其符号按真正的提供模块归因（变量同一）。
    UMBRELLA = '(gnu)'
    SPECS = [m for m in SPECS if m != UMBRELLA]

    GUILE_SYMS = set(mod_exports['(guile)'])
    for spec in list(mod_exports):
        if spec != '(guile)':
            mod_exports[spec] = mod_exports[spec] - GUILE_SYMS
            for sym in GUILE_SYMS:
                GID[spec].pop(sym, None)
    sym_providers = {}
    for spec, syms in mod_exports.items():
        for b in syms:
            sym_providers.setdefault(b, []).append(spec)
    for s, ps in sym_providers.items():
        sym_providers[s] = [p for i, p in enumerate(ps) if p not in ps[:i]]

    # 受限导入形态（模块 -> (形式, 符号集合)）
    # 只对「全仓只在受限形态下导入」的模块建模限制。
    # (gnu packages video) / (gnu services desktop) 另有 use-package/service-modules
    # 的完整导入且在其后，故按完整导入计。
    RESTRICTED = {
        '(gnu packages power)': ('#:hide', {'tuned'}),
        '(nongnu packages game-client)': ('#:select', {'steam'}),
    }
    SPEC_TEXT = {
        '(gnu packages power)': '((gnu packages power) #:hide (tuned))',
        '(nongnu packages game-client)': '((nongnu packages game-client) #:select (steam))',
    }

    def gid(spec, sym):
        return GID.get(spec, {}).get(sym)

    def provides(spec, sym):
        r = RESTRICTED.get(spec)
        if r is None:
            return sym in mod_exports.get(spec, ())
        kind, syms = r
        return (sym in syms) if kind == '#:select' else (sym in mod_exports[spec] and sym not in syms)

    # 环境自带（guix 的 %user-modules + (guile)），先于一切文件导入
    AMBIENT = ['(guile)', '(gnu system)', '(gnu services)', '(gnu system shadow)']

    # ---------------------------------------------------------------- base module text
    def base_module(sp):
        s = sp.strip()
        if s.startswith('(('):
            d = 0
            for i, ch in enumerate(s):
                if ch == '(':
                    d += 1
                elif ch == ')':
                    d -= 1
                    if d == 1:
                        return s[1:i+1]
        return s

    # ---------------------------------------------------------------- walker
    RECORD_HEADS = {
        'operating-system', 'home-environment', 'shepherd-service', 'package',
        'origin', 'swap-space', 'file-system', 'dnsmasq-configuration',
        'user-account', 'user-group', 'pam-service', 'pam-entry', 'action',
        'udev-rule', 'keyboard-layout', 'bootloader-configuration',
        'mapped-device', 'network-link', 'network-address', 'static-networking',
        'menu-entry', 'file-system-label', 'subid-range', 'channel',
        'channel-introduction', 'git-reference',
    }
    def is_record_head(sym):
        return sym in RECORD_HEADS or (isinstance(sym, str) and sym.endswith('-configuration'))

    QUOTE_HEADS = {'quote', 'quasiquote', 'syntax', 'quasisyntax', 'gexp'}
    ESCAPE_HEADS = {'unquote', 'unquote-splicing', 'unsyntax', 'unsyntax-splicing',
                    'ungexp', 'ungexp-splicing'}
    BINDER_HEADS = {'lambda', 'lambda*', 'define', 'define*', 'define-public'}

    class Walk:
        def __init__(self, cur_file=None):
            self.refs = set()        # 表达式位置的自由符号（含字段位）
            self.fieldpos = set()    # 记录字段位上的符号
            self.keywords = set()
            self.cur_file = cur_file
            self.includes = []
            self.heads = set()       # 出现在操作符位（调用头）的符号

        # 绑定形参表（lambda 形参、let 绑定变量、define 形参）
        def param_names(self, params, code_parts):
            names = set()
            if isinstance(params, Sym):
                return {str(params)}
            for p in params:
                if isinstance(p, Sym) and not isinstance(p, Kw):
                    names.add(str(p))
                elif isinstance(p, list) and p:
                    # (name default)
                    if isinstance(p[0], Sym):
                        names.add(str(p[0]))
                    for e in p[1:]:
                        code_parts.append(e)
            return names

        def walk_body(self, body, scope):
            for b in body:
                self.walk(b, scope)

        def pattern_binders(self, pat, code_parts):
            """match 模式里的绑定变量；谓词/表达式部分塞进 code_parts。"""
            names = set()
            def go(p):
                if isinstance(p, Sym):
                    if p in ('_', '...', '=>', '?', '=', 'and', 'or', 'not', '$', '@', 'set!', 'get!'):
                        return
                    names.add(str(p))
                elif isinstance(p, list):
                    if p and isinstance(p[0], Sym) and p[0] in ('?', '=', 'and', 'or', 'not'):
                        # (and pat ...) / (or pat ...) / (? pred pat) / (= proc pat)
                        head = p[0]
                        rest = p[1:]
                        if head in ('?', '='):
                            code_parts.append(rest[0]); go(rest[1]) if len(rest) > 1 else None
                        else:
                            for q in rest:
                                go(q)
                    elif p and isinstance(p[0], Sym) and p[0] == 'quasiquote':
                        pass
                    else:
                        for q in p:
                            if q is DOT:
                                continue
                            go(q)
                elif isinstance(p, Vec):
                    for q in p:
                        go(q)
            go(pat)
            return names

        def walk(self, node, scope):
            if isinstance(node, Sym) and not isinstance(node, (Kw, Num, Str, Ch, Bool)):
                if node not in scope:
                    self.refs.add(str(node))
                return
            if isinstance(node, Vec):
                for x in node:
                    self.walk(x, scope)
                return
            if not isinstance(node, list) or not node:
                return
            head = node[0]
            hs = str(head) if isinstance(head, Sym) and not isinstance(head, (Kw, Num, Str, Ch, Bool)) else None
            if hs in ('quote', 'syntax'):
                return
            if hs in ('quasiquote', 'quasisyntax', 'gexp'):
                self.refs.add(hs)
                for x in node[1:]:
                    self.walk_quasi(x, scope)
                return
            if hs in ESCAPE_HEADS:
                for x in node[1:]:
                    self.walk(x, scope)
                return
            if hs in ('define', 'define*', 'define-public'):
                target = node[1]
                if isinstance(target, list) and target:      # (define (f args) body)
                    name = str(target[0])
                    code = []
                    names = self.param_names([p for p in target[1:] if p is not DOT], code)
                    for c in code:
                        self.walk(c, scope)
                    self.walk_body(node[2:], scope | names)
                else:
                    self.walk(node[2] if len(node) > 2 else None, scope)
                return
            if hs in ('lambda', 'lambda*'):
                code = []
                names = self.param_names(node[1], code)
                for c in code:
                    self.walk(c, scope)
                self.walk_body(node[2:], scope | names)
                return
            if hs in ('let', 'let*', 'letrec', 'letrec*'):
                idx = 1
                names = set()
                if isinstance(node[1], Sym):                 # named let
                    names.add(str(node[1]))
                    idx = 2
                bindings = node[idx]
                body = node[idx + 1:]
                for b in bindings:
                    if isinstance(b, list) and b:
                        if hs == 'let*' or hs == 'letrec' or hs == 'letrec*':
                            self.walk(b[1] if len(b) > 1 else None, scope | names)
                        else:
                            self.walk(b[1] if len(b) > 1 else None, scope)
                        if isinstance(b[0], Sym):
                            names.add(str(b[0]))
                self.walk_body(body, scope | names)
                return
            if hs in ('let-values', 'let*-values'):
                names = set()
                for b in node[1]:
                    if isinstance(b, list) and len(b) >= 2:
                        def formal(p):
                            if isinstance(p, Sym):
                                names.add(str(p))
                            elif isinstance(p, list):
                                for q in p:
                                    formal(q)
                        formal(b[0])
                        self.walk(b[1], scope | names if hs == 'let*-values' else scope)
                self.walk_body(node[2:], scope | names)
                return
            if hs == 'do':
                names = set()
                for b in node[1]:
                    if isinstance(b, list) and b:
                        if isinstance(b[0], Sym):
                            names.add(str(b[0]))
                        self.walk(b[1] if len(b) > 1 else None, scope)
                        if len(b) > 2:
                            self.walk(b[2], scope | names)
                test = node[2]
                self.walk(test[0], scope | names)
                self.walk_body(test[1:], scope | names)
                self.walk_body(node[3:], scope | names)
                return
            if hs == 'case-lambda':
                for clause in node[1:]:
                    if isinstance(clause, list) and clause:
                        code = []
                        names = self.param_names(clause[0], code)
                        for c in code:
                            self.walk(c, scope)
                        self.walk_body(clause[1:], scope | names)
                return
            if hs in ('match', 'match-lambda', 'match-lambda*'):
                self.refs.add(hs)
                if hs == 'match':
                    self.walk(node[1], scope)
                    clauses = node[2:]
                else:
                    clauses = node[1:]
                for clause in clauses:
                    if not isinstance(clause, list) or not clause:
                        continue
                    code = []
                    names = self.pattern_binders(clause[0], code)
                    for c in code:
                        self.walk(c, scope)
                    self.walk_body(clause[1:], scope | names)
                return
            if hs == 'modify-services':
                self.refs.add(hs)
                # (modify-services SERVICES (TYPE var => body) (delete TYPE) ...)
                self.walk(node[1], scope)
                for clause in node[2:]:
                    if (isinstance(clause, list) and len(clause) >= 4
                            and isinstance(clause[1], Sym)
                            and isinstance(clause[2], Sym) and str(clause[2]) == '=>'):
                        self.walk(clause[0], scope)
                        self.walk_body(clause[3:], scope | {str(clause[1])})
                    else:
                        self.walk(clause, scope)
                return
            if hs == 'substitute-keyword-arguments':
                self.refs.add(hs)
                self.walk(node[1], scope)
                for clause in node[2:]:
                    if True:
                        if isinstance(clause, list) and len(clause) >= 2:
                            code = []
                            names = self.pattern_binders(clause[0], code)
                            for c in code:
                                self.walk(c, scope)
                            for c in clause[1:]:
                                self.walk(c, scope | names)
                return
            if hs in ('use-modules', 'use-package-modules', 'use-service-modules', 'use-system-modules'):
                return
            if hs in ('include', 'include-from-path'):
                # include 在编译期把被包含文件的形式拼进来，其自由符号算本文件的需求
                for x in node[1:]:
                    if isinstance(x, Str):
                        self.includes.append(str(x))
                return
            # 记录字段关键字豁免
            if hs is not None and is_record_head(hs):
                self.refs.add(hs)          # 记录构造器本身就是一次符号引用
                for x in node[1:]:
                    if isinstance(x, list) and x and isinstance(x[0], Sym) and not isinstance(x[0], (Kw, Num)):
                        f = str(x[0])
                        self.fieldpos.add(f)
                        self.refs.add(f)
                        for y in x[1:]:
                            self.walk(y, scope)
                        continue
                    self.walk(x, scope)
                return
            # 普通调用：头是操作符位（用来区分"被调用的符号"与记录字段关键字）
            if hs is not None:
                self.heads.add(hs)
            for x in node:
                self.walk(x, scope)

        def walk_quasi(self, node, scope):
            if isinstance(node, list):
                if node and isinstance(node[0], Sym) and node[0] in ESCAPE_HEADS:
                    for x in node[1:]:
                        self.walk(x, scope)
                    return
                # (k unquote v) 是 (k . (unquote v)) 的打印形式：尾部是转义，按代码走
                for i, x in enumerate(node):
                    if (isinstance(x, Sym) and str(x) in ESCAPE_HEADS
                            and i > 0 and len(node) == i + 2):
                        self.walk(node[i + 1], scope)
                        continue
                    self.walk_quasi(x, scope)
            elif isinstance(node, Vec):
                for x in node:
                    self.walk_quasi(x, scope)

    GUILECORE = GUILE_SYMS

    # ---------------------------------------------------------------- 读入全部文件
    def slug(path):
        return ''.join(c if (c.isalnum() or c in '.-') else '_' for c in path)

    FILES = files

    ASTS = {}
    for f in FILES:
        ASTS[f] = parse(open(os.path.join(AST, slug(f) + '.sexp')).read())
    INCLUDED = {}
    for f in FILES + ['source/channel.lock']:
        INCLUDED[f] = ASTS.get(f) or parse(open(os.path.join(AST, slug(f) + '.sexp')).read())

    # 导入表：模块 -> 在 (use-modules ...) 中的原始顺序
    def module_specs_of_form(form):
        """(use-modules spec ...) -> [(base, text)]"""
        out = []
        for sp in form[1:]:
            if isinstance(sp, list):
                txt = to_text(sp)
                b = base_module(txt)
                out.append((b, txt))
        return out

    def to_text(node):
        if isinstance(node, Sym) and not isinstance(node, (Kw, Num, Str, Ch, Bool)):
            return str(node)
        if isinstance(node, Kw):
            return str(node)
        if isinstance(node, Str):
            return '"%s"' % node
        if isinstance(node, Num):
            return str(node)
        if isinstance(node, Bool):
            return str(node)
        if isinstance(node, Ch):
            return str(node)
        if isinstance(node, Vec):
            return '#(' + ' '.join(to_text(x) for x in node) + ')'
        if isinstance(node, list):
            return '(' + ' '.join('.' if x is DOT else to_text(x) for x in node) + ')'
        return str(node)

    def file_imports(path):
        """该文件的导入块：[(base, text)]，按出现顺序；展开 use-package/service-modules。"""
        out = []
        for form in ASTS[path]:
            if not isinstance(form, list) or not form or not isinstance(form[0], Sym):
                continue
            head = str(form[0])
            if head == 'use-modules':
                for base, txt in module_specs_of_form(form):
                    out.append((base, txt))
            elif head in ('use-package-modules', 'use-service-modules', 'use-system-modules'):
                kind = {'use-package-modules': 'gnu packages',
                        'use-service-modules': 'gnu services',
                        'use-system-modules': 'gnu system'}[head]
                for tok in form[1:]:
                    if isinstance(tok, Sym):
                        b = '(%s %s)' % (kind, tok)
                        out.append((b, b))
        return out

    # 加载顺序：config.scm 顶层 form 顺序 + 被 load 文件内的 load
    DYNAMIC_LOADS = {
        'machines/': 'machines/redmibook-laptop.scm',
        'files/kernel/redmibook-pro-16-2024.scm': 'files/kernel/redmibook-pro-16-2024.scm',
    }

    def load_target(form):
        if not (isinstance(form, list) and form and isinstance(form[0], Sym) and str(form[0]) == 'load'):
            return None
        arg = form[1]
        if isinstance(arg, Str):
            return str(arg)
        txt = to_text(arg)
        for key, target in DYNAMIC_LOADS.items():
            if key in txt:
                return target
        return None

    LOAD_ORDER = []
    def collect_loads(path):
        LOAD_ORDER.append(path)
        for form in ASTS[path]:
            t = load_target(form)
            if t:
                t = t.lstrip('./')
                if t in ASTS:
                    collect_loads(t)
                elif os.path.basename(t) == 'machines.scm' and os.path.dirname(t) == 'source':
                    pass  # 兼容装载器，入口不使用
                else:
                    print('!! unknown load from', path, '->', t, file=sys.stderr)

    collect_loads('config.scm')

    # 当前生效的导入序列
    CURRENT_ORDER = []       # 模块 base，按导入先后（含 ambient）
    CURRENT_SRC = []         # 对应来源文件
    for m in AMBIENT:
        CURRENT_ORDER.append(m); CURRENT_SRC.append('<ambient>')
    per_file_order = OrderedDict()
    for f in LOAD_ORDER:
        imps = file_imports(f)
        per_file_order[f] = imps
        for base, txt in imps:
            CURRENT_ORDER.append(base); CURRENT_SRC.append(f)

    # 每个文件编译结束时可见的导入前缀长度
    END_OF = {}
    _e = len(AMBIENT)
    for _f in LOAD_ORDER:
        _e += len(per_file_order[_f])
        END_OF[_f] = _e

    # 全局 canonical 次序：按首次出现顺序
    CANON = []
    for m in CURRENT_ORDER:
        if m not in CANON:
            CANON.append(m)
    CANON_INDEX = {m: i for i, m in enumerate(CANON)}

    # 仓库内 define
    def top_level_defines(path):
        names = set()
        for form in ASTS[path]:
            if isinstance(form, list) and len(form) > 1 and isinstance(form[0], Sym) and str(form[0]) in ('define', 'define*', 'define-public'):
                t = form[1]
                if isinstance(t, list) and t and isinstance(t[0], Sym):
                    names.add(str(t[0]))
                elif isinstance(t, Sym):
                    names.add(str(t))
        return names

    REPO_DEFINES = set()
    for f in FILES:
        REPO_DEFINES |= top_level_defines(f)

    # ---------------------------------------------------------------- 每文件分析
    def owner(sym, until_index):
        """在 CURRENT_ORDER[0:until_index] 里最后一个提供该符号的模块。"""
        for m in reversed(CURRENT_ORDER[:until_index]):
            if provides(m, sym):
                return m
        return None

    # 全局两遍：只在记录字段位出现的符号是关键字，一律豁免
    FIELD_ALL, REF_EXPR_ALL = set(), set()
    _walks = {}
    for f in LOAD_ORDER:
        w = Walk(f)
        for form in ASTS[f]:
            w.walk(form, frozenset())
        seen_inc = set()
        while True:
            todo = [p for p in w.includes if p not in seen_inc]
            if not todo:
                break
            for p in todo:
                seen_inc.add(p)
                rel = os.path.normpath(os.path.join(os.path.dirname(f), p)).lstrip('./')
                if rel in INCLUDED:
                    for form in INCLUDED[rel]:
                        w.walk(form, frozenset())
                else:
                    print('!! include not found', f, p, file=sys.stderr)
        _walks[f] = w
        FIELD_ALL |= w.fieldpos
        REF_EXPR_ALL |= {r for r in w.refs if r not in w.fieldpos}
    FIELD_ONLY = {s for s in FIELD_ALL if s not in REF_EXPR_ALL}

    report = {}
    for f in LOAD_ORDER:
        w = _walks[f]
        refs = {r for r in w.refs if r not in REPO_DEFINES and r not in FIELD_ONLY}
        keywords = sorted(w.fieldpos)
        last = END_OF[f] - 1
        needed = OrderedDict()
        forced = []
        unresolved = []
        added_review = []
        glob_gid = {}
        ambiguous = []
        for sym in sorted(refs):
            if sym in GUILECORE:
                continue
            provs = [m for m in CURRENT_ORDER[:last+1] if provides(m, sym)]
            if not provs:
                # 该文件新引入的符号：当前前缀里还没有提供者。只在它是被调用的
                # 符号、且从不出现在记录字段位时才补导入，避免把字段关键字当引用。
                cands = [m for m in SPECS if m != UMBRELLA and provides(m, sym)]
                if cands and sym in w.heads and sym not in FIELD_ALL:
                    pick = min(cands, key=lambda m: CANON_INDEX.get(m, 10**6))
                    needed.setdefault(pick, set()).add(sym)
                    added_review.append((f, sym, pick))
                    continue
                unresolved.append(sym)
                continue
            win = provs[-1]
            G = gid(win, sym)
            glob_gid[sym] = G
            # 环境自带（或与环境自带是同一变量）：不需要导入
            if any(provides(m, sym) and gid(m, sym) == G for m in AMBIENT):
                continue
            if win in AMBIENT:
                continue
            cand = win
            if win == UMBRELLA:
                # 聚合模块：换成同变量（同 gid）的真实提供模块
                subs = [m for m in SPECS if provides(m, sym) and gid(m, sym) == G]
                if any(m in AMBIENT for m in subs):
                    continue
                if not subs:
                    unresolved.append(sym)
                    continue
                cand = min(subs, key=lambda m: CANON_INDEX.get(m, 10**6))
            needed.setdefault(cand, set()).add(sym)
        prefix = CURRENT_ORDER[:last+1-len(per_file_order[f])]
        for _ in range(12):
            order = prefix + [m for m in sorted(needed, key=lambda m: CANON_INDEX.get(m, 10**6))] + forced
            changed = False
            for sym, G in glob_gid.items():
                n = None
                for m in reversed(order):
                    if provides(m, sym):
                        n = m
                        break
                if n is not None and gid(n, sym) == G:
                    continue
                subs = [m for m in SPECS if m != UMBRELLA and provides(m, sym) and gid(m, sym) == G]
                if not subs:
                    ambiguous.append((sym, G))
                    continue
                add = subs[0]
                if add in forced:
                    ambiguous.append((sym, G))
                    continue
                forced.append(add)
                changed = True
            if not changed:
                break
        new_imports = sorted(needed, key=lambda m: CANON_INDEX.get(m, 10**6)) + forced
        shadow_bad = ambiguous
        report[f] = {
            'refs': len(refs),
            'keywords': sorted(keywords),
            'unresolved': sorted(unresolved),
            'imports': new_imports,
            'old_imports': [b for b, _ in per_file_order[f]],
            'symbols': {m: sorted(s) for m, s in needed.items()},
            'shadow_bad': shadow_bad,
        }



    return report

# ---------------------------------------------------------------- 重写
IMPORT_HEADS = ('use-modules', 'use-package-modules', 'use-service-modules',
                'use-system-modules')

# 只对「全仓只在受限形态下导入」的模块保留限制形态
SPECIAL = {
    '(gnu packages power)': '((gnu packages power) #:hide (tuned))',
    '(nongnu packages game-client)': '((nongnu packages game-client) #:select (steam))',
}


def block_text(specs):
    if not specs:
        return None
    items = [SPECIAL.get(s, s) for s in specs]
    pad = ' ' * len('(use-modules ')
    lines = ['(use-modules ' + items[0]]
    for it in items[1:]:
        lines.append(pad + it)
    lines[-1] += ')'
    return lines

def find_import_span(lines):
    """返回 (start, end) 行号区间（含），覆盖文件顶层全部导入 form。"""
    spans = []
    i = 0
    while i < len(lines):
        # 只认第 0 列起始的 form：gexp 体内的 (use-modules …) 是缩进的，
        # 属于构建期代码，必须原样保留（改它会改变 builder 序列化）。
        st = lines[i]
        if any(st.startswith('(' + h) and (len(st) == len(h) + 1 or not re.match(r'[\w-]', st[len(h) + 1]))
               for h in IMPORT_HEADS):
            depth = 0
            j = i
            while j < len(lines):
                for ch in lines[j]:
                    if ch == '(':
                        depth += 1
                    elif ch == ')':
                        depth -= 1
                if depth <= 0:
                    break
                j += 1
            spans.append((i, j))
            i = j + 1
            continue
        i += 1
    return spans


def do_rewrite(repo, rel, report, dry):
    """就地替换该文件顶层的导入块（只认第 0 列起始的 form）。"""
    path = os.path.join(repo, rel)
    lines = open(path, encoding='utf-8').read().split('\n')
    new_specs = report[rel]['imports']
    new_block = block_text(new_specs)
    spans = find_import_span(lines)
    if spans:
        start, end = spans[0][0], spans[-1][1]
        inside, i, span_at = [], start, {a: b for a, b in spans}
        while i <= end:
            if i in span_at:
                if i == start and new_block:
                    inside.extend(new_block)
                i = span_at[i] + 1
                continue
            inside.append(lines[i])
            i += 1
        collapsed = []
        for ln in inside:
            if ln == '' and collapsed and collapsed[-1] == '':
                continue
            collapsed.append(ln)
        while collapsed and collapsed[0] == '':
            collapsed.pop(0)
        while collapsed and collapsed[-1] == '':
            collapsed.pop()
        before, after = lines[:start], lines[end + 1:]
        while after and after[0] == '' and collapsed and collapsed[-1] == '':
            after.pop(0)
        out = before + collapsed + after
    else:
        idx = 0
        while idx < len(lines) and (lines[idx].startswith(';') or lines[idx] == ''):
            idx += 1
        body = new_block or []
        out = lines[:idx] + body + ([''] if body else []) + lines[idx:]
    text = '\n'.join(out)
    if dry:
        sys.stdout.write(text)
    else:
        open(path, 'w', encoding='utf-8').write(text)
        print('%s: %d -> %d imports' % (rel, len(report[rel]['old_imports']), len(new_specs)))


# ---------------------------------------------------------------- CLI
def print_report(report):
    print('%-42s %5s %4s' % ('file', 'before', 'after'))
    for f, d in report.items():
        print('%-42s %5d %4d' % (f, len(d['old_imports']), len(d['imports'])))
    print()
    for f, d in report.items():
        added = [m for m in d['imports'] if m not in d['old_imports']]
        if added:
            print('%-42s 新增归属: %s' % (f, ', '.join(added)))
    print()
    for f, d in report.items():
        if d['unresolved']:
            print('%-42s 未解析: %s' % (f, ' '.join(d['unresolved'])))
    print('\n合计导入 %d 条' % sum(len(d['imports']) for d in report.values()))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--repo', default=os.path.dirname(os.path.dirname(os.path.dirname(HERE))))
    ap.add_argument('--workdir', default=os.path.join(
        os.environ.get('TMPDIR', '/tmp'), 'g2-imports'))
    ap.add_argument('--dump', action='store_true')
    ap.add_argument('--report', action='store_true')
    ap.add_argument('--rewrite')
    ap.add_argument('--rewrite-all', action='store_true')
    ap.add_argument('--dry-run', action='store_true')
    args = ap.parse_args()

    os.makedirs(args.workdir, exist_ok=True)
    files = files_of(args.repo)
    ast = ensure_ast(args.repo, args.workdir, files)
    if args.dump or not os.path.exists(os.path.join(args.workdir, 'dump.raw')):
        dump_exports(args.repo, args.workdir, ast, files)
    report = build_report(args.repo, files, args.workdir, ast)
    if args.report or not (args.rewrite or args.rewrite_all):
        print_report(report)
    if args.rewrite:
        do_rewrite(args.repo, args.rewrite, report, args.dry_run)
    elif args.rewrite_all:
        for f in report:
            do_rewrite(args.repo, f, report, args.dry_run)


if __name__ == '__main__':
    main()
