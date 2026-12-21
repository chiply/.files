"""Tests for files/.claude/claude-check-edit.py, the hook that lints an edit.

Run: python3 -m unittest tests/test_check_edit.py
"""

import json
import os
import shutil
import subprocess
import tempfile
import unittest

HOOK = os.path.join(os.path.dirname(__file__), "..", "files", ".claude", "claude-check-edit.py")


class CheckEdit(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="check-edit-")

    def tearDown(self):
        shutil.rmtree(self.dir)

    def file(self, name, text):
        path = os.path.join(self.dir, name)
        with open(path, "w") as f:
            f.write(text)
        return path

    def hook(self, tool, path, env=None, **tool_input):
        event = {"tool_name": tool, "tool_input": dict(file_path=path, **tool_input)}
        out = subprocess.run(["python3", HOOK], input=json.dumps(event), capture_output=True,
                             text=True, env=dict(os.environ, **(env or {})), timeout=60, check=False)
        return out.returncode, out.stderr

    @unittest.skipUnless(shutil.which("ruff"), "no ruff")
    def test_python_only_the_lines_written(self):
        # An old unused import far above, a new one in the edit.
        path = self.file("a.py", "import os\n" + "\n" * 10 + "import sys\n\n\ndef f():\n    return 1\n")
        code, err = self.hook("Edit", path, old_string="", new_string="import sys\n")
        self.assertEqual(code, 2)
        self.assertIn("line 12", err)
        self.assertIn("F401", err)
        self.assertNotIn("line 1:", err)
        # An edit elsewhere, clean, says nothing.
        code, err = self.hook("Edit", path, old_string="", new_string="    return 1\n")
        self.assertEqual((code, err), (0, ""))

    @unittest.skipUnless(shutil.which("ruff"), "no ruff")
    def test_write_is_the_whole_file(self):
        path = self.file("b.py", "import os\n")
        code, err = self.hook("Write", path, content="import os\n")
        self.assertEqual(code, 2)
        self.assertIn("line 1", err)

    @unittest.skipUnless(shutil.which("ruff"), "no ruff")
    def test_multi_edit(self):
        path = self.file("c.py", "x = 1\n" * 20 + "import json\n")
        code, err = self.hook("MultiEdit", path,
                              edits=[{"old_string": "", "new_string": "import json\n"}])
        self.assertEqual(code, 2)
        self.assertIn("line 21", err)

    @unittest.skipUnless(shutil.which("shellcheck"), "no shellcheck")
    def test_shell(self):
        path = self.file("run", "#!/usr/bin/env bash\nx=$1\necho $x\n")
        code, err = self.hook("Edit", path, old_string="", new_string="echo $x\n")
        self.assertEqual(code, 2)
        self.assertIn("SC2086", err)
        # zsh is not shellcheck's.
        path = self.file("z", "#!/bin/zsh\necho $x\n")
        self.assertEqual(self.hook("Write", path)[0], 0)

    @unittest.skipUnless(shutil.which("emacs"), "no emacs")
    def test_elisp_parens(self):
        path = self.file("d.el", "(defun f ()\n  (list 1 2)\n")
        code, err = self.hook("Edit", path, old_string="", new_string="  (list 1 2)\n")
        self.assertEqual(code, 2)
        self.assertIn("unbalanced parentheses", err)
        path = self.file("e.el", "(defun f ()\n  (list 1 2))\n")
        self.assertEqual(self.hook("Write", path)[0], 0)

    def test_quiet_cases(self):
        path = self.file("f.py", "import os\n")
        # Turned off, another tool, a file that is gone, a language without a linter.
        self.assertEqual(self.hook("Write", path, env={"CLAUDE_CHECK_EDIT": "0"})[0], 0)
        self.assertEqual(self.hook("Read", path)[0], 0)
        self.assertEqual(self.hook("Write", os.path.join(self.dir, "gone.py"))[0], 0)
        self.assertEqual(self.hook("Write", self.file("g.txt", "x"))[0], 0)
        # JS without an eslint config in the project.
        self.assertEqual(self.hook("Write", self.file("h.js", "var x = 1\n"))[0], 0)


if __name__ == "__main__":
    unittest.main()
