#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT
"""mutable-stow 冒烟测试：临时仓库 + 临时 HOME，覆盖发现、忽略、动作与 scan 协议。"""
import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import mutable_stow  # noqa: E402

TMP = tempfile.mkdtemp(prefix="mutable-stow-test-")
REPO = os.path.join(TMP, "repo")
ROOT = os.path.join(REPO, "dotfiles", "mutable")
HOME = os.path.join(TMP, "home")
os.makedirs(HOME)
OLD_ENV = dict(os.environ)
os.environ.update(GUI_CENTER_REPO=REPO, HOME=HOME)


def write(path, content=""):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as port:
        port.write(content)


def package(name, files, markers=(".stow-package",)):
    base = os.path.join(ROOT, name)
    for marker in markers:
        write(os.path.join(base, marker))
    for rel, content in files.items():
        write(os.path.join(base, rel), content)
    return base


def state(name):
    return next(mutable_stow.package_state(path, HOME)
                for pkg, _group, path in mutable_stow.discover(ROOT) if pkg == name)


def entry(name, *args):
    return subprocess.run([os.path.join(HERE, name), *args], capture_output=True,
                          text=True, stdin=subprocess.DEVNULL, env=dict(os.environ))


def main():
    package("draft", {"x": "x"}, markers=())
    package("tools/child", {".stow-local-ignore": ".git\n", ".gitignore": "x", "README.md": "x"})
    package("pkg", {".config/app/conf": "package", "sub/README.md": "x"})
    package("folded", {"keep": "x", "README.md": "x", "sub/README.md": "x"},
            markers=(".stow-package", ".stow-folding"))
    assert [n for n, _g, _p in mutable_stow.discover(ROOT)] == ["folded", "pkg", "tools/child"]
    assert (state("pkg")["files"], state("pkg")["status"]) == (2, "retracted")
    assert state("folded")["files"] == 2
    assert state("tools/child")["files"] == 2  # .stow-local-ignore 替换默认清单

    link = os.path.join(HOME, ".config/app/conf")
    assert mutable_stow.stow(REPO, "pkg") == 0 and os.path.islink(link)
    assert state("pkg")["status"] == "deployed"
    assert mutable_stow.stow(REPO, "pkg", "delete") == 0 and not os.path.lexists(link)
    assert state("pkg")["status"] == "retracted"
    os.makedirs(os.path.dirname(link), exist_ok=True)
    write(link, "home")
    assert mutable_stow.stow(REPO, "pkg", "adopt") == 0 and os.path.islink(link)
    with open(link, encoding="utf-8") as port:
        assert port.read() == "home"
    os.unlink(link)
    assert mutable_stow.stow(REPO, "pkg", "restow") == 0 and os.path.islink(link)

    package("a", {".config/a": "a"})
    package("b", {".config/b": "b"})
    write(os.path.join(HOME, ".config/b"), "foreign")
    assert mutable_stow.run_action(REPO, "stow", "all") != 0
    assert state("a")["status"] == "deployed"
    assert (state("b")["status"], state("b")["conflicts"]) == ("retracted", [".config/b"])

    out = entry("deploy", "--direct", "--repo=" + REPO, "package=pkg")
    assert out.returncode == 0, out.stderr
    out = entry("scan")
    assert out.returncode == 0, out.stderr
    row = next(r for r in json.loads(out.stdout)["sections"][0]["rows"] if r["id"] == "pkg")
    assert (row["status"], row["actions"][0]["action"]) == ("deployed", "deploy")
    print("ok")


try:
    main()
finally:
    os.environ.clear()
    os.environ.update(OLD_ENV)
    shutil.rmtree(TMP, ignore_errors=True)
