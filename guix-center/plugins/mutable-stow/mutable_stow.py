# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT
"""mutable-stow 的扫描与部署逻辑。

从 guix-center 核心的 internal/dotfiles 搬出，规则与它一致：

- 带 .stow-package 的目录才是包；不带标记但子目录带标记的目录是分组容器，
  组内包名写成 "组/子包"（GNU Stow 只认一层，调用时 --dir=组 名字=子包）。
- .stow-folding 让包参与目录折叠；没有它时 stow 用 --no-folding，应用写进
  目标目录的状态就不会漏回仓库。
- .stow-local-ignore 存在时完全替换忽略清单（内置清单或 ~/.stow-global-ignore）；
  嵌套的同名文件是普通文件，会被部署。
- 包根下的三个标记文件从不部署（stow 的 --ignore=\\.stow-(folding|package)$）。
- 一个文件被链接、经折叠父链接覆盖、链接断了、被别人的文件挡住、还是根本没有，
  分别记为 linked / broken / conflicted / missing。
"""

import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

MARKER_PACKAGE = ".stow-package"
MARKER_FOLDING = ".stow-folding"
MARKER_IGNORE = ".stow-local-ignore"

# GNU Stow 2.4.1 的内置忽略清单（DATA 段原文）。
DEFAULT_IGNORE = [
    "RCS",
    ".+,v",
    "CVS",
    r"\.\#.+",
    r"\.cvsignore",
    r"\.svn",
    "_darcs",
    r"\.hg",
    r"\.git",
    r"\.gitignore",
    r"\.gitmodules",
    ".+~",
    r"\#.*\#",
    r"^/README.*",
    r"^/LICENSE.*",
    r"^/COPYING",
]

# 包根里的这个文件永远不部署（stow 也是这样加的）。
LOCAL_IGNORE_ALWAYS = r"^/\.stow-local-ignore$"

# 标记文件按包相对路径忽略，嵌套的标记也跳过。
MARKER_IN_PATH = re.compile(r"\.stow-(folding|package)$")

# 发现阶段永不进入的目录。
META_NAMES = {".git"}


def derived_repo():
    """插件目录位于 <仓库根>/guix-center/plugins/<id>，向上三级即仓库根。"""
    return os.path.dirname(os.path.dirname(os.path.dirname(HERE)))


def repo_root():
    """配置仓库根：协议用 GUI_CENTER_REPO 传进来，缺省从插件目录推导。"""
    return os.environ.get("GUI_CENTER_REPO", "") or derived_repo()


def parse_direct_args(argv):
    """直接模式：--repo=PATH 可选，其余参数为扁平的 key=value。"""
    repo = ""
    args = {}
    rest = [token for token in argv if token != "--direct"]
    index = 0
    while index < len(rest):
        token = rest[index]
        if token == "--repo":
            index += 1
            if index >= len(rest):
                raise ValueError("--repo 缺少路径")
            repo = rest[index]
        elif token.startswith("--repo="):
            repo = token[len("--repo="):]
        elif "=" in token and not token.startswith("--"):
            key, value = token.split("=", 1)
            args[key] = value
        else:
            raise ValueError("直接模式参数须为 key=value：%s" % token)
        index += 1
    return repo or derived_repo(), args


def request():
    """解析一次动作调用，返回 (仓库根, 参数字典)。

    命令行出现 --direct 即直接模式，参数按 key=value 解析；否则是插件模式，
    从 stdin 读 JSON。不用「有没有参数」猜模式：插件模式无参时 stdin 仍有 JSON。
    """
    argv = sys.argv[1:]
    if "--direct" in argv:
        return parse_direct_args(argv)
    payload = json.load(sys.stdin)
    args = payload.get("args") or {}
    repo = (os.environ.get("GUI_CENTER_REPO", "")
            or payload.get("repo")
            or derived_repo())
    return repo, {str(key): str(value) for key, value in args.items()}


def stow_root(repo):
    """stow 目录是 dotfiles/mutable，不是仓库根。"""
    return os.path.join(repo, "dotfiles", "mutable")


class IgnoreList:
    """stow 的忽略清单：含 "/" 的模式匹配包相对路径，其余只匹配文件名。"""

    def __init__(self, patterns):
        # 与 stow 一致：路径模式匹配 "…/路径/…" 的整段，名字模式整名匹配，
        # 都带锚点，`\.git` 不会误伤 `.gitignore`。
        self.paths = [
            re.compile(r"(?:^|/)(?:" + p + r")(?:/|$)") for p in patterns if "/" in p
        ]
        self.names = [re.compile(r"^(?:" + p + r")$") for p in patterns if "/" not in p]

    def ignored(self, rel):
        # stow 匹配路径模式时前面补一个 "/"，所以 ^/README.* 这类锚点能对上。
        text = "/" + rel
        base = rel.rsplit("/", 1)[-1]
        return any(p.search(text) for p in self.paths) or any(
            p.search(base) for p in self.names
        )


def parse_ignore_file(text):
    """读一份忽略清单：空行与 # 开头的注释跳过，行尾注释剥掉。"""
    patterns = []
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        line = re.sub(r"\s+#.*$", "", line)
        line = line.replace(r"\#", "#")
        if line:
            patterns.append(line)
    return patterns


def load_ignore(pkg_dir, home):
    """包的 .stow-local-ignore 优先，其次 ~/.stow-global-ignore，最后内置清单。"""
    patterns = list(DEFAULT_IGNORE)
    for path in (
        os.path.join(pkg_dir, MARKER_IGNORE),
        os.path.join(home, ".stow-global-ignore"),
    ):
        if os.path.isfile(path):
            try:
                with open(path, encoding="utf-8", errors="replace") as port:
                    patterns = parse_ignore_file(port.read())
            except OSError:
                pass
            break
    patterns.append(LOCAL_IGNORE_ALWAYS)
    return IgnoreList(patterns)


def discover(root):
    """列出一个 stow 目录里的包，返回 [(name, group, dir)]，按名字排序。"""
    out = []
    try:
        entries = sorted(os.listdir(root))
    except OSError:
        return out
    for name in entries:
        if name in META_NAMES:
            continue
        path = os.path.join(root, name)
        if not os.path.isdir(path):
            continue
        if is_package(path):
            out.append((name, "", path))
            continue
        try:
            children = sorted(os.listdir(path))
        except OSError:
            continue
        for child in children:
            if child in META_NAMES:
                continue
            child_path = os.path.join(path, child)
            if os.path.isdir(child_path) and is_package(child_path):
                out.append((name + "/" + child, name, child_path))
    out.sort(key=lambda item: item[0])
    return out


def is_package(path):
    return os.path.exists(os.path.join(path, MARKER_PACKAGE))


def walk_package(pkg_dir, rule):
    """列出包里的可部署节点；忽略的目录不进入（与 stow 一致）。"""
    out = []

    def walk(abs_dir, rel):
        try:
            nodes = sorted(os.listdir(abs_dir))
        except OSError:
            return
        for node in nodes:
            crel = rel + "/" + node if rel else node
            if rule.ignored(crel) or MARKER_IN_PATH.search(crel):
                continue
            node_abs = os.path.join(abs_dir, node)
            if os.path.isdir(node_abs) and not os.path.islink(node_abs):
                out.append((crel, True))
                walk(node_abs, crel)
            else:
                out.append((crel, False))

    walk(pkg_dir, "")
    return out


def covering_link(home_path, pkg_dir, rel):
    """读 home_path 的符号链接，判断它是否指向这个包。

    返回 (link_dict, ours)。ours 为真时 link_dict 里带 home/rel/target/broken。
    """
    try:
        target = os.readlink(home_path)
    except OSError:
        return None, False
    resolved = target if os.path.isabs(target) else os.path.join(
        os.path.dirname(home_path), target
    )
    resolved = os.path.normpath(resolved)
    ours = resolved == os.path.normpath(pkg_dir) or resolved.startswith(
        os.path.normpath(pkg_dir) + os.sep
    )
    if not ours:
        return None, False
    broken = not os.path.exists(resolved)
    return {
        "home": home_path,
        "rel": rel,
        "target": target,
        "broken": broken,
    }, True


def resolve(pkg_dir, home, rel):
    """判定一个文件的 home 状态：linked / broken / conflicted / missing。"""
    parts = rel.split("/")
    for i in range(1, len(parts)):
        prel = "/".join(parts[:i])
        prefix = os.path.join(home, prel)
        if not os.path.lexists(prefix):
            return "missing", None
        if os.path.islink(prefix):
            link, ours = covering_link(prefix, pkg_dir, prel)
            if not ours:
                return "conflicted", None
            return ("broken" if link["broken"] else "linked"), link
        if os.path.isdir(prefix):
            continue
        return "conflicted", None

    home_path = os.path.join(home, rel)
    if not os.path.lexists(home_path):
        return "missing", None
    if not os.path.islink(home_path):
        return "conflicted", None
    link, ours = covering_link(home_path, pkg_dir, rel)
    if not ours:
        return "conflicted", None
    target = os.path.join(home, rel)
    resolved = link["target"]
    if not os.path.isabs(resolved):
        resolved = os.path.join(os.path.dirname(target), resolved)
    if link["broken"] or os.path.normpath(resolved) != os.path.normpath(
        os.path.join(pkg_dir, rel)
    ):
        link["broken"] = True
        return "broken", link
    return "linked", link


def package_state(pkg_dir, home):
    """一个包的扫描结果：链接数、缺失、冲突、状态与明细。"""
    rule = load_ignore(pkg_dir, home)
    entries = walk_package(pkg_dir, rule)
    linked = broken = 0
    missing = []
    conflicts = []
    for rel, is_dir in entries:
        if is_dir:
            continue
        state, _link = resolve(pkg_dir, home, rel)
        if state in ("linked", "broken"):
            linked += 1
        elif state == "missing":
            missing.append(rel)
        elif state == "conflicted":
            conflicts.append(rel)
        if state == "broken":
            broken += 1
    complete = not missing and not conflicts and not broken
    if complete:
        status = "deployed"
    elif linked:
        status = "partial"
    else:
        status = "retracted"
    return {
        "files": len([1 for rel, is_dir in entries if not is_dir]),
        "linked": linked,
        "missing": missing,
        "conflicts": conflicts,
        "status": status,
    }


def stow_binary():
    for dirname in os.environ.get("PATH", "").split(os.pathsep):
        candidate = os.path.join(dirname, "stow")
        if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return ""


def scan(repo):
    """scan 协议：返回 {"sections": [...], "notices": [...]}。"""
    root = stow_root(repo)
    home = os.environ.get("HOME", "")
    notices = []
    if not stow_binary():
        notices.append({"level": "warn", "text": "PATH 中没有 stow，部署与撤出会失败"})
    packages = discover(root)
    if not packages:
        notices.append({"level": "info", "text": "没有找到 stow 包：" + root})
    rows = []
    for name, _group, path in packages:
        state = package_state(path, home)
        detail = []
        if state["conflicts"]:
            detail.append("冲突：" + "、".join(state["conflicts"][:8]))
        if state["missing"]:
            detail.append("未部署文件：" + str(len(state["missing"])))
        rows.append(
            {
                "id": name,
                "title": name,
                "subtitle": "%d 个文件 · %d 条链接" % (state["files"], state["linked"]),
                "status": state["status"],
                "detail": "\n".join(detail),
                "actions": [
                    {"action": "deploy", "args": {"package": name}},
                    {"action": "retract", "args": {"package": name}},
                ],
            }
        )
    return {
        "sections": [
            {"id": "packages", "title": "Stow 包", "kind": "rows", "rows": rows}
        ],
        "notices": notices,
    }


def stow_location(root, package):
    """包名到 (stow --dir, 包名)：分组包交给组的目录与子包名。"""
    if "/" in package:
        group, child = package.split("/", 1)
        return os.path.join(root, group), child
    return root, package


STOW_FLAGS = {
    "stow": [],
    "delete": ["--delete"],
    "restow": ["--restow"],
    "adopt": ["--adopt"],
}


def stow(repo, package, mode="stow"):
    """调 stow 部署、重建、收养或撤出；先干跑，再真跑；返回退出码。"""
    root = stow_root(repo)
    home = os.environ.get("HOME", "")
    binary = stow_binary()
    if not binary:
        sys.stderr.write("mutable-stow: PATH 中没有 stow\n")
        return 1
    if mode not in STOW_FLAGS:
        sys.stderr.write("mutable-stow: 未知模式：%s\n" % mode)
        return 2
    dir_, name = stow_location(root, package)
    pkg_dir = os.path.join(dir_, name)
    if not os.path.isdir(pkg_dir):
        sys.stderr.write("mutable-stow: 没有这个包：%s\n" % pkg_dir)
        return 1
    argv = ["--ignore=" + r"\.stow-(folding|package)$"]
    folding = os.path.exists(os.path.join(pkg_dir, MARKER_FOLDING))
    if not folding:
        argv.append("--no-folding")
    argv += ["--dir=" + dir_, "--target=" + home]
    argv += STOW_FLAGS[mode]
    argv.append(name)
    dry = subprocess.run(
        [binary, "--no", "--verbose"] + argv,
        capture_output=True,
        text=True,
    )
    if dry.returncode != 0:
        sys.stderr.write(dry.stdout + dry.stderr)
        return dry.returncode
    real = subprocess.run([binary, "--verbose"] + argv, capture_output=True, text=True)
    sys.stdout.write(real.stdout)
    sys.stderr.write(real.stderr)
    return real.returncode


def run_action(repo, mode, package):
    """执行一次部署类动作；package=all 枚举全部包，逐个执行、遇错即停。"""
    root = stow_root(repo)
    if not os.path.isdir(root):
        sys.stderr.write("mutable-stow: stow 源目录不存在：%s\n" % root)
        return 1
    if package == "all":
        packages = [name for name, _group, _path in discover(root)]
        if not packages:
            sys.stderr.write("mutable-stow: dotfiles/mutable 下没有可用包：%s\n" % root)
            return 1
        sys.stdout.write("stow-all: 共 %d 个包，模式=%s\n" % (len(packages), mode))
        for name in packages:
            code = stow(repo, name, mode)
            if code:
                return code
        return 0
    return stow(repo, package, mode)


def action_entry(mode):
    """动作入口：解析请求、取 package、执行；返回进程退出码。"""
    try:
        repo, args = request()
    except ValueError as exc:
        sys.stderr.write("mutable-stow: %s\n" % exc)
        return 2
    package = args.get("package", "")
    if not package:
        sys.stderr.write("mutable-stow: 请求里没有 package 参数\n")
        return 2
    return run_action(repo, mode, package)
