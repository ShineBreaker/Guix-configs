#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT
"""mutable-stow 的测试：临时仓库 + 临时 HOME，覆盖包发现、忽略规则、链接状态与
部署/撤出闭环。不需要 guix，只需要 PATH 里有 stow。

跑法：python3 guix-center/plugins/mutable-stow/test.py
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import mutable_stow  # noqa: E402


def write(path, content=""):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as port:
        port.write(content)


class MutableStowTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="mutable-stow-test-")
        self.repo = os.path.join(self.tmp, "repo")
        self.root = os.path.join(self.repo, "dotfiles", "mutable")
        self.home = os.path.join(self.tmp, "home")
        os.makedirs(self.home, exist_ok=True)
        self.old_env = dict(os.environ)
        os.environ["GUI_CENTER_REPO"] = self.repo
        os.environ["HOME"] = self.home

    def tearDown(self):
        os.environ.clear()
        os.environ.update(self.old_env)
        shutil.rmtree(self.tmp, ignore_errors=True)

    def package(self, name, files, markers=(".stow-package",)):
        base = os.path.join(self.root, name)
        for marker in markers:
            write(os.path.join(base, marker), "")
        for rel, content in files.items():
            write(os.path.join(base, rel), content)
        return base

    def stow(self, package, mode="stow"):
        return mutable_stow.stow(self.repo, package, mode)

    def state_of(self, package):
        for name, _group, path in mutable_stow.discover(self.root):
            if name == package:
                return mutable_stow.package_state(path, self.home)
        raise AssertionError("没有这个包: " + package)

    def test_package_without_marker_is_not_a_package(self):
        write(os.path.join(self.root, "draft", "file"), "x")
        self.assertEqual(mutable_stow.discover(self.root), [])

    def test_grouped_package_name(self):
        self.package("tools/child", {".config/x": "x"})
        names = [name for name, _group, _path in mutable_stow.discover(self.root)]
        self.assertEqual(names, ["tools/child"])

    def test_fresh_package_is_retracted(self):
        self.package("pkg", {".config/app/conf": "x"})
        state = self.state_of("pkg")
        self.assertEqual(state["status"], "retracted")
        self.assertEqual(state["files"], 1)

    def test_ignore_list_replaces_defaults(self):
        # 带 .stow-local-ignore 的包只按它自己的清单忽略：.gitignore 会被部署。
        self.package(
            "pkg",
            {".stow-local-ignore": ".git\n", ".gitignore": "x", "README.md": "x"},
        )
        state = self.state_of("pkg")
        self.assertEqual(state["files"], 2)  # .gitignore 与 README.md

    def test_default_ignore_is_anchored(self):
        # 内置清单的 ^/README.* 只匹配包根：根 README 被忽略，子目录的同名文件
        # 照常部署；不带斜杠的名字模式整名匹配，.git 不会误伤 .gitignore。
        base = self.package(
            "pkg",
            {"keep": "x", "README.md": "x", "sub/README.md": "x", ".gitignore": "x"},
        )
        write(os.path.join(base, ".git", "config"), "x")
        state = self.state_of("pkg")
        # keep + sub/README.md 部署；根 README 与 .gitignore 被默认清单忽略；.git 被忽略。
        self.assertEqual(state["files"], 2)

    def test_markers_are_never_deployed(self):
        self.package("pkg", {"keep": "x"}, markers=(".stow-package", ".stow-folding"))
        state = self.state_of("pkg")
        self.assertEqual(state["files"], 1)

    def test_deploy_and_retract_cycle(self):
        self.package("pkg", {".config/app/conf": "x"})
        self.assertEqual(self.stow("pkg"), 0)
        self.assertEqual(self.state_of("pkg")["status"], "deployed")
        home_conf = os.path.join(self.home, ".config", "app", "conf")
        self.assertTrue(os.path.islink(home_conf))
        self.assertEqual(self.stow("pkg", mode="delete"), 0)
        self.assertEqual(self.state_of("pkg")["status"], "retracted")
        self.assertFalse(os.path.lexists(home_conf))

    def test_restow_rebuilds_removed_link(self):
        self.package("pkg", {".config/app/conf": "x"})
        self.assertEqual(self.stow("pkg"), 0)
        home_conf = os.path.join(self.home, ".config", "app", "conf")
        os.unlink(home_conf)
        self.assertEqual(self.state_of("pkg")["status"], "retracted")
        self.assertEqual(self.stow("pkg", mode="restow"), 0)
        self.assertTrue(os.path.islink(home_conf))
        self.assertEqual(self.state_of("pkg")["status"], "deployed")

    def test_adopt_moves_home_file_into_package(self):
        self.package("pkg", {".config/app/conf": "package version"})
        home_conf = os.path.join(self.home, ".config/app/conf")
        write(home_conf, "home version")
        self.assertEqual(self.stow("pkg", mode="adopt"), 0)
        self.assertTrue(os.path.islink(home_conf))
        with open(home_conf, encoding="utf-8") as port:
            self.assertEqual(port.read(), "home version")
        self.assertEqual(self.state_of("pkg")["status"], "deployed")

    def test_all_deploys_every_package(self):
        self.package("alpha", {".config/a": "a"})
        self.package("beta", {".config/b": "b"})
        self.assertEqual(mutable_stow.run_action(self.repo, "stow", "all"), 0)
        self.assertEqual(self.state_of("alpha")["status"], "deployed")
        self.assertEqual(self.state_of("beta")["status"], "deployed")

    def test_all_stops_on_first_error(self):
        self.package("a-good", {".config/a": "a"})
        self.package("b-bad", {".config/b": "b"})
        self.package("c-good", {".config/c": "c"})
        write(os.path.join(self.home, ".config", "b"), "foreign")
        self.assertNotEqual(mutable_stow.run_action(self.repo, "stow", "all"), 0)
        self.assertEqual(self.state_of("a-good")["status"], "deployed")
        self.assertEqual(self.state_of("c-good")["status"], "retracted")

    def test_direct_mode_entry_without_stdin(self):
        self.package("pkg", {".config/app/conf": "x"})
        out = subprocess.run(
            [os.path.join(HERE, "deploy"), "--direct", "--repo=" + self.repo,
             "package=pkg"],
            capture_output=True,
            text=True,
            stdin=subprocess.DEVNULL,
            env=dict(os.environ),
        )
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertTrue(os.path.islink(
            os.path.join(self.home, ".config", "app", "conf")))

    def test_foreign_file_blocks_deploy(self):
        self.package("pkg", {".config/app/conf": "x"})
        write(os.path.join(self.home, ".config", "app", "conf"), "not ours")
        self.assertNotEqual(self.stow("pkg"), 0)
        self.assertEqual(self.state_of("pkg")["status"], "retracted")
        self.assertTrue(self.state_of("pkg")["conflicts"])

    def test_protocol_scan_output(self):
        self.package("pkg", {".config/app/conf": "x"})
        out = subprocess.run(
            [os.path.join(HERE, "scan")],
            capture_output=True,
            text=True,
            env=dict(os.environ),
        )
        self.assertEqual(out.returncode, 0, out.stderr)
        report = json.loads(out.stdout)
        rows = report["sections"][0]["rows"]
        self.assertEqual(rows[0]["id"], "pkg")
        self.assertEqual(rows[0]["status"], "retracted")


if __name__ == "__main__":
    unittest.main(verbosity=2)
