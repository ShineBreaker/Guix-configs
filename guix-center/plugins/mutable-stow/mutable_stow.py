#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT
"""mutable-stow：GNU Stow 干跑枚举文件与忽略规则，Python 管包发现、链接状态与动作入口。"""
import json, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
DERIVED = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
STOW_BIN = shutil.which("stow") or ""
IGNORE = r"\.stow-(folding|package)$"
STOW = {"stow": [], "delete": ["--delete"], "restow": ["--restow"], "adopt": ["--adopt"]}
ENTRY = {"deploy": "stow", "retract": "delete", "restow": "restow", "adopt": "adopt"}
UNKNOWN = {"files": 0, "linked": 0, "missing": [], "conflicts": [], "status": "unknown"}


def fail(message, code=1):
    sys.stderr.write("mutable-stow: %s\n" % message)
    return code


def parse_direct_args(argv):
    repo, args, rest = "", {}, [t for t in argv if t != "--direct"]
    while rest:
        token = rest.pop(0)
        if token == "--repo":
            if not rest: raise ValueError("--repo 缺少路径")
            repo = rest.pop(0)
        elif token.startswith("--repo="): repo = token[7:]
        elif "=" in token and not token.startswith("--"): args.update([token.split("=", 1)])
        else: raise ValueError("直接模式参数须为 key=value：%s" % token)
    return repo or DERIVED, args


def request(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if "--direct" in argv: return parse_direct_args(argv)
    payload = json.load(sys.stdin)
    args = payload.get("args") or {}
    repo = os.environ.get("GUI_CENTER_REPO", "") or payload.get("repo") or DERIVED
    return repo, {str(k): str(v) for k, v in args.items()}


def discover(root):
    try: names = sorted(os.listdir(root))
    except OSError: return []
    out = []
    for name in names:
        path = os.path.join(root, name)
        if name == ".git" or not os.path.isdir(path): continue
        if os.path.exists(os.path.join(path, ".stow-package")):
            out.append((name, "", path))
            continue
        try: children = sorted(os.listdir(path))
        except OSError: continue
        out += [(name + "/" + c, name, os.path.join(path, c)) for c in children
                if c != ".git" and os.path.exists(os.path.join(path, c, ".stow-package"))]
    return sorted(out)


def stow_location(root, package):
    group, sep, child = package.partition("/")
    return (os.path.join(root, group), child) if sep else (root, package)


def stow_argv(dir_, name, target, folding, flags=()):
    return (["--ignore=" + IGNORE] + ([] if folding else ["--no-folding"])
            + ["--dir=" + dir_, "--target=" + target, *flags, name])


def call_stow(args, dry=False):
    if not STOW_BIN: raise RuntimeError("PATH 中没有 stow")
    return subprocess.run([STOW_BIN] + (["--no"] if dry else []) + ["--verbose"] + args,
                          capture_output=True, text=True)


def deployable_files(dir_, name):
    with tempfile.TemporaryDirectory(prefix="mutable-stow-scan-") as tmp:
        done = call_stow(stow_argv(dir_, name, tmp, False), dry=True)
    if done.returncode: raise RuntimeError((done.stdout + done.stderr).strip())
    lines = (done.stdout + done.stderr).splitlines()
    return sorted(line[6:].split(" => ", 1)[0] for line in lines if line.startswith("LINK: "))


def path_state(path, pkg_dir, expected=None):
    if not os.path.lexists(path): return "missing"
    if not os.path.islink(path): return None if os.path.isdir(path) else "conflicted"
    target = os.readlink(path)
    resolved = os.path.normpath(target if os.path.isabs(target) else os.path.join(os.path.dirname(path), target))
    root = os.path.normpath(pkg_dir)
    if not (resolved == root or resolved.startswith(root + os.sep)): return "conflicted"
    if not os.path.exists(resolved) or (expected and resolved != expected): return "broken"
    return "linked"


def resolve(home, pkg_dir, rel):
    parts = rel.split("/")
    for i in range(1, len(parts)):
        state = path_state(os.path.join(home, *parts[:i]), pkg_dir)
        if state: return state
    final = path_state(os.path.join(home, rel), pkg_dir, os.path.normpath(os.path.join(pkg_dir, rel)))
    return "conflicted" if final is None else final


def package_state(pkg_dir, home):
    files = deployable_files(os.path.dirname(pkg_dir), os.path.basename(pkg_dir))
    states = [(rel, resolve(home, pkg_dir, rel)) for rel in files]
    missing = [rel for rel, state in states if state == "missing"]
    conflicts = [rel for rel, state in states if state == "conflicted"]
    linked = sum(state in ("linked", "broken") for _, state in states)
    broken = sum(state == "broken" for _, state in states)
    status = "deployed" if not (missing or conflicts or broken) else "partial" if linked else "retracted"
    return {"files": len(files), "linked": linked, "missing": missing, "conflicts": conflicts, "status": status}


def scan(repo):
    root, home = os.path.join(repo, "dotfiles", "mutable"), os.environ.get("HOME", "")
    notices = []
    if not STOW_BIN: notices.append({"level": "warn", "text": "PATH 中没有 stow，部署与撤出会失败"})
    packages = discover(root)
    if not packages: notices.append({"level": "info", "text": "没有找到 stow 包：" + root})
    rows = []
    for name, _group, path in packages:
        try: state = package_state(path, home) if STOW_BIN else UNKNOWN
        except RuntimeError as exc:
            notices.append({"level": "warn", "text": "%s: %s" % (name, exc)})
            state = UNKNOWN
        detail = (["冲突：" + "、".join(state["conflicts"][:8])] if state["conflicts"] else []) \
            + (["未部署文件：" + str(len(state["missing"]))] if state["missing"] else [])
        rows.append({"id": name, "title": name,
                     "subtitle": "%d 个文件 · %d 条链接" % (state["files"], state["linked"]),
                     "status": state["status"], "detail": "\n".join(detail),
                     "actions": [{"action": a, "args": {"package": name}} for a in ("deploy", "retract")]})
    return {"sections": [{"id": "packages", "title": "Stow 包", "kind": "rows", "rows": rows}],
            "notices": notices}


def stow(repo, package, mode="stow"):
    if not STOW_BIN: return fail("PATH 中没有 stow")
    if mode not in STOW: return fail("未知模式：%s" % mode, 2)
    dir_, name = stow_location(os.path.join(repo, "dotfiles", "mutable"), package)
    pkg_dir = os.path.join(dir_, name)
    if not os.path.isdir(pkg_dir): return fail("没有这个包：%s" % pkg_dir)
    folding = os.path.exists(os.path.join(pkg_dir, ".stow-folding"))
    args = stow_argv(dir_, name, os.environ.get("HOME", ""), folding, STOW[mode])
    dry = call_stow(args, dry=True)
    if dry.returncode:
        sys.stderr.write(dry.stdout + dry.stderr)
        return dry.returncode
    real = call_stow(args)
    sys.stdout.write(real.stdout)
    sys.stderr.write(real.stderr)
    return real.returncode


def run_action(repo, mode, package):
    root = os.path.join(repo, "dotfiles", "mutable")
    if not os.path.isdir(root): return fail("stow 源目录不存在：%s" % root)
    if package != "all": return stow(repo, package, mode)
    packages = [name for name, _group, _path in discover(root)]
    if not packages: return fail("dotfiles/mutable 下没有可用包：%s" % root)
    sys.stdout.write("stow-all: 共 %d 个包，模式=%s\n" % (len(packages), mode))
    for name in packages:
        code = stow(repo, name, mode)
        if code: return code
    return 0


def action_entry(mode):
    try: repo, args = request()
    except ValueError as exc: return fail(exc, 2)
    package = args.get("package", "")
    return run_action(repo, mode, package) if package else fail("请求里没有 package 参数", 2)


def main():
    name = os.path.basename(sys.argv[0])
    if name == "scan":
        json.dump(scan(os.environ.get("GUI_CENTER_REPO", "") or DERIVED), sys.stdout, ensure_ascii=False)
        sys.stdout.write("\n")
        return 0
    if name not in ENTRY: return fail("未知入口：%s" % name, 2)
    return action_entry(ENTRY[name])


if __name__ == "__main__":
    sys.exit(main())
