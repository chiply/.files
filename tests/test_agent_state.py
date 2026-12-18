"""An interrupted agent must not go on showing as working.

Covers the --watch part of files/.claude/claude-agent-state.sh, on a tmux
server of its own.

    python3 -m unittest tests/test_agent_state.py
"""

import json
import os
import shutil
import subprocess
import tempfile
import time
import unittest

HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "files", ".claude", "claude-agent-state.sh")


class State(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="as", dir="/tmp")
        self.sock = os.path.join(self.dir, "s")
        # Named for a live process, as Claude Code's own files are: this one.
        self.file = os.path.join(self.dir, ".claude", "sessions", "%d.json" % os.getpid())
        os.makedirs(os.path.dirname(self.file))
        self.tmux("-f", "/dev/null", "new-session", "-d", "cat")
        self.me = self.tmux("list-panes", "-F", "#{pane_id}")
        self.claude("busy")

    def tearDown(self):
        self.tmux("kill-server")
        time.sleep(1.2)
        shutil.rmtree(self.dir, ignore_errors=True)

    def tmux(self, *args):
        env = {k: v for k, v in os.environ.items() if k not in ("TMUX", "TMUX_PANE")}
        return subprocess.run(["tmux", "-S", self.sock, *args], env=env, stdin=subprocess.DEVNULL,
                              capture_output=True, text=True).stdout.strip()

    def claude(self, status):
        with open(self.file, "w") as f:
            json.dump({"pid": os.getpid(), "sessionId": "abc", "status": status}, f, separators=(",", ":"))

    def dead_pid(self):
        p = subprocess.Popen(["true"])
        p.wait()
        return p.pid

    def hook(self, event, **more):
        env = dict(os.environ, HOME=self.dir, XDG_STATE_HOME=self.dir, TMUX=f"{self.sock},0,0", TMUX_PANE=self.me)
        subprocess.run([HOOK], input=json.dumps({"hook_event_name": event, "session_id": "abc", **more}),
                       env=env, text=True, check=True, timeout=5)

    def option(self, name):
        return self.tmux("show", "-pqv", "-t", self.me, name)

    def after(self, seconds):
        time.sleep(seconds)
        return self.option("@agent_state")

    def test_interrupted(self):
        self.hook("UserPromptSubmit", prompt="go")
        self.assertEqual(self.after(3), "working")
        self.claude("idle")
        self.assertEqual(self.after(4), "idle")

    def test_permission_turned_down(self):
        self.hook("UserPromptSubmit", prompt="go")
        self.claude("waiting")
        self.hook("Notification", notification_type="permission_prompt")
        self.assertEqual(self.after(3), "blocked")
        self.claude("idle")
        self.assertEqual(self.after(4), "idle")

    def test_died(self):
        """An agent killed without SessionEnd: no hook comes, the watcher sees it."""
        dead = self.dead_pid()
        os.rename(self.file, os.path.join(os.path.dirname(self.file), "%d.json" % dead))
        self.hook("UserPromptSubmit", prompt="go")
        self.assertEqual(self.after(4), "idle")

    def test_stale_file_after_resume(self):
        """The dead process's file for the same session sorts first; the live one counts."""
        stale = os.path.join(os.path.dirname(self.file), "0%d.json" % self.dead_pid())
        with open(stale, "w") as f:
            json.dump({"pid": 1, "sessionId": "abc", "status": "busy"}, f, separators=(",", ":"))
        self.hook("UserPromptSubmit", prompt="go")
        self.assertEqual(self.after(3), "working")
        self.claude("idle")
        self.assertEqual(self.after(4), "idle")

    def test_finished(self):
        self.hook("UserPromptSubmit", prompt="go")
        self.hook("Stop")
        self.claude("idle")
        self.assertEqual(self.after(4), "done")

    def test_one_watcher(self):
        self.hook("UserPromptSubmit", prompt="go")
        first = self.option("@agent_watch")
        self.hook("Notification", notification_type="permission_prompt")
        self.hook("PostToolUse", tool_name="Read")
        self.assertEqual(self.option("@agent_watch"), first)

    def test_no_session_file(self):
        os.remove(self.file)
        self.hook("UserPromptSubmit", prompt="go")
        self.assertEqual(self.after(3), "working")


if __name__ == "__main__":
    unittest.main()
