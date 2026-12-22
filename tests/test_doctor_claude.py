"""Tests for doctor_claude.sh: it passes a sound setup and names what is broken.

A fake `claude` answers `plugin list --json` and `mcp get`; HOME is a
temporary directory, so nothing real is read.

    python3 -m unittest tests/test_doctor_claude.py
"""

import json
import os
import shutil
import stat
import subprocess
import tempfile
import unittest

DOCTOR = os.path.join(os.path.dirname(__file__), "..", "doctor_claude.sh")
HOOKS = {
    "claude-agent-state.sh": ["SessionStart", "UserPromptSubmit", "Stop", "SessionEnd"],
    "claude-notify.sh": ["UserPromptSubmit", "Stop", "Notification"],
    "agent-diff-hook.sh": ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse"],
    "claude-tmux-guard.sh": ["PreToolUse"],
    "claude-agent-link.sh": ["PostToolUse"],
    "claude-check-edit.py": ["PostToolUse"],
}
PLUGINS = ["pyright-lsp@claude-plugins-official", "typescript-lsp@claude-plugins-official",
           "bash-lsp@local", "emacs-eval@local", "review-loop@local", "ralph@local",
           "backlog@dev-agent-backlog"]
TOOLS = ["pyright-langserver", "typescript-language-server", "bash-language-server",
         "ruff", "shellcheck", "chiasmus"]


def executable(path, text):
    with open(path, "w") as f:
        f.write(text)
    os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)


class Doctor(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.mkdtemp(prefix="doctor-home-")
        self.bin = os.path.join(self.home, "bin")
        os.makedirs(os.path.join(self.home, ".claude"))
        os.makedirs(self.bin)
        self.plugins = [{"id": p, "enabled": True} for p in PLUGINS]
        self.mcp = "chiasmus:\n  Status: ✔ Connected\n"
        hooks = {}
        for script, events in HOOKS.items():
            path = os.path.join(self.home, ".claude", script)
            executable(path, "#!/bin/sh\n")
            for event in events:
                hooks.setdefault(event, []).append({"hooks": [{"type": "command", "command": path}]})
        self.settings = {
            "hooks": hooks,
            "permissions": {
                "allow": ["mcp__chiasmus__chiasmus_graph", "mcp__chiasmus__chiasmus_map"],
                "deny": ["mcp__chiasmus__chiasmus_search", "mcp__chiasmus__chiasmus_solve"],
            },
        }
        for tool in TOOLS:
            executable(os.path.join(self.bin, tool), "#!/bin/sh\n")

    def tearDown(self):
        shutil.rmtree(self.home)

    def run_doctor(self, *args, profile="personal"):
        with open(os.path.join(self.home, ".claude", "settings.json"), "w") as f:
            json.dump(self.settings, f)
        with open(os.path.join(self.home, "plugins.json"), "w") as f:
            json.dump(self.plugins, f)
        with open(os.path.join(self.home, "mcp.txt"), "w") as f:
            f.write(self.mcp)
        executable(os.path.join(self.bin, "claude"), f"""#!/bin/sh
case "$1 $2" in
  "--version ") echo "9.9.9 (Claude Code)" ;;
  "plugin list") cat "{self.home}/plugins.json" ;;
  "mcp get") [ -s "{self.home}/mcp.txt" ] || exit 1; cat "{self.home}/mcp.txt" ;;
esac
""")
        path = os.pathsep.join([self.bin, "/usr/bin", "/bin",
                                os.path.dirname(shutil.which("jq"))])
        env = {"HOME": self.home, "PATH": path, "DOTFILES_PROFILE": profile,
               "KB_DIR": os.path.join(self.home, "kb")}
        out = subprocess.run(["bash", DOCTOR, *args], capture_output=True, text=True,
                             env=env, timeout=60, check=False)
        return out.returncode, out.stdout

    def test_sound(self):
        code, out = self.run_doctor()
        self.assertEqual(code, 0, out)
        self.assertNotIn("✗", out)
        self.assertIn("MCP chiasmus connects", out)

    def test_hook_not_wired_or_missing(self):
        del self.settings["hooks"]["Stop"]
        os.remove(os.path.join(self.home, ".claude", "claude-check-edit.py"))
        code, out = self.run_doctor()
        self.assertEqual(code, 1)
        self.assertIn("hook claude-agent-state.sh not wired on: Stop", out)
        self.assertIn("hook claude-notify.sh not wired on: Stop", out)
        self.assertIn("claude-check-edit.py is missing or not executable", out)

    def test_plugins(self):
        self.plugins = [p for p in self.plugins if p["id"] != "bash-lsp@local"]
        self.plugins[0]["errors"] = ["Plugin not loaded: manifest outside the plugin"]
        self.plugins.append({"id": "stray@elsewhere", "enabled": True, "errors": ["broken"]})
        code, out = self.run_doctor()
        self.assertEqual(code, 1)
        self.assertIn("plugin bash-lsp@local is not installed", out)
        self.assertIn("plugin pyright-lsp@claude-plugins-official: error: Plugin not loaded", out)
        self.assertIn("plugin stray@elsewhere does not load", out)

    def test_tools_and_mcp(self):
        os.remove(os.path.join(self.bin, "ruff"))
        self.mcp = "chiasmus:\n  Status: ✗ Failed to connect\n"
        del self.settings["permissions"]
        code, out = self.run_doctor()
        self.assertEqual(code, 1)
        self.assertIn("ruff is not on PATH", out)
        self.assertIn("registered but does not connect", out)
        self.assertIn("chiasmus permissions are not set", out)
        # --quick does not try to connect.
        self.mcp = "chiasmus:\n"
        code, out = self.run_doctor("--quick")
        self.assertIn("MCP chiasmus registered", out)
        self.mcp = ""
        code, out = self.run_doctor("--quick")
        self.assertIn("MCP chiasmus is not registered", out)

    def test_work_profile(self):
        # backlog is personal only.
        self.plugins = [p for p in self.plugins if p["id"] != "backlog@dev-agent-backlog"]
        code, out = self.run_doctor(profile="work")
        self.assertEqual(code, 0, out)
        self.assertIn("no kb on the work profile", out)
        os.makedirs(os.path.join(self.home, "kb"))
        code, out = self.run_doctor(profile="work")
        self.assertEqual(code, 1)
        self.assertIn("exists on the work profile", out)


if __name__ == "__main__":
    unittest.main()
