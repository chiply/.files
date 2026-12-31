"""One agent must not type into another's pane, or answer a dialog for you.

Covers files/.claude/claude-tmux-guard.sh (the hook) and the checks in
files/.claude/skills/tmux-panes/tmux-pane, on a tmux server of its own.

    python3 -m unittest tests/test_tmux_guard.py
"""

import json
import os
import shutil
import subprocess
import tempfile
import time
import unittest

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "files", ".claude")
HOOK = os.path.join(ROOT, "claude-tmux-guard.sh")
PANE = os.path.join(ROOT, "skills", "tmux-panes", "tmux-pane")

ALLOWED = [
    "tmux list-panes -a",
    "tmux capture-pane -p -t %3",
    "tmux send-keys -t %3 -X page-up",
    "tmux -L test send-keys -t x hello Enter",
    "tmux -f /dev/null -L test send-keys hello",
    "tmux -S /tmp/s send-keys hello",
    "grep -rn 'tmux send-keys' .",
    "echo \"run tmux send-keys yourself\"",
    "cat > notes.md <<'EOF'\ntmux send-keys -t %1 y\nEOF",
    "git commit -m 'docs: tmux send-keys'",
    "tmux set -p @mine 1",
    "tmux -L rr-12-x run-shell 'tmux -L rr-12-x send-keys -t x y'",
    "tmux run-shell 'echo hi'",
    "tmux bind -n F5 send-keys -X cancel",
    "tmux -S /tmp/scratch-sock send-keys y",
    "~/.claude/skills/tmux-panes/tmux-pane send worker hi",
    "ls",
]
DENIED = [
    "tmux send-keys -t %3 y Enter",
    "tmux send -t %3 y",
    "cd /tmp && tmux send-keys -t %3 1",
    "/opt/homebrew/bin/tmux send-keys -t %3 1",
    "FOO=1 tmux send-keys -t %3 1",
    "for p in %1 %2\\; do tmux send-keys -t $p y\\; done",
    "tmux list-panes \; send-keys -t %3 y",
    "tmux set-buffer y \; paste-buffer -t %3",
    "tmux paste-buffer -t %3",
    "tmux pipe-pane -I -t %3 'echo y'",
    "tmux set -p -t %3 @agent_control on",
    "tmux set -g @agent_bypass on",
    "tmux set-option -p -t %3 @spawned_by %1",
    "tmux set -p -t %3 @agent_private off",
    "tmux set -pu -t %3 @agent_private",
    "tmux set -p -t %3 @companion_of %1",
    "bash <<'EOF'\ntmux send-keys -t %3 y\nEOF",
    "tmux send-keys \\\n  -t %3 y",
    "x=$(tmux send-keys -t %3 y)",
    # the default socket, by name or by path
    "tmux -L default send-keys -t %3 y",
    "tmux -S /tmp/tmux-%d/default send-keys -t %%3 y" % os.getuid(),
    "tmux -S \"$(tmux display -p '#{socket_path}')\" send-keys -t %3 y",
    "tmux -S ${TMUX%%,*} send-keys -t %3 y",
    # commands tmux runs itself
    "tmux run-shell 'tmux send-keys -t %3 y'",
    "tmux run -b \"send-keys -t %3 y\"",
    "tmux if -F 1 'send-keys -t %3 y'",
    "tmux set-hook -g pane-focus-in 'send-keys -t %3 y'",
    "tmux bind -n F5 send-keys -t %3 y",
    "tmux new-window 'tmux send-keys -t %3 y'",
    "tmux display-popup -E 'tmux paste-buffer -t %3'",
    "tmux confirm-before 'pipe-pane -I -t %3 \"echo y\"'",
]


# Claude Code's input box, as far as tmux-pane reads it.
BOX = """#!/usr/bin/env python3
import os, re, sys, tty
tty.setraw(0)
sent, text, left = [], "", NEWLINES
os.write(1, b"\\x1b[?2004h")
while True:
    rule = "─" * 60
    out = ["SENT %d" % len(sent)] + ["❯ " + s for s in sent] + [rule, "❯ " + text, rule, "  footer y"]
    os.write(1, ("\\x1b[H\\x1b[2J" + "\\n".join(out).replace("\\n", "\\r\\n")).encode())
    for part in re.findall("\\x1b\\\\[200~.*?\\x1b\\\\[201~|.", os.read(0, 65536).decode(), re.S):
        if part.startswith("\\x1b[200~"):
            text += part[6:-6].replace("\\r", "\\n")
        elif part != "\\r":
            text += part
        elif left:
            text, left = text + "\\n", left - 1
        elif text.strip():
            sent.append(text)
            text = ""
"""


class Hook(unittest.TestCase):
    def denied(self, command):
        # No server: whether a pane is private is never asked of the real one.
        env = dict(os.environ, TMUX="/nonexistent/tmux-guard-test,0,0")
        out = subprocess.run([HOOK], input=json.dumps({"tool_input": {"command": command}}),
                             capture_output=True, text=True, check=True, env=env).stdout
        return bool(out) and json.loads(out)["hookSpecificOutput"]["permissionDecision"] == "deny"

    def test_allowed(self):
        for command in ALLOWED:
            with self.subTest(command):
                self.assertFalse(self.denied(command))

    def test_denied(self):
        for command in DENIED:
            with self.subTest(command):
                self.assertTrue(self.denied(command))

    def test_garbage(self):
        self.assertEqual(subprocess.run([HOOK], input="tmux {", capture_output=True, text=True).returncode, 0)


@unittest.skipUnless(shutil.which("tmux"), "no tmux")
class Pane(unittest.TestCase):
    def tmux(self, *args):
        return subprocess.run(["tmux", "-S", self.sock, *args], capture_output=True, text=True).stdout.strip()

    def pane(self, *args, me=None):
        env = dict(os.environ, TMUX=f"{self.sock},0,0", TMUX_PANE=me or self.me, SHELL="/bin/sh")
        return subprocess.run([PANE, *args], capture_output=True, text=True, env=env)

    def screen(self, pane):
        return self.tmux("capture-pane", "-p", "-t", pane)

    def until(self, pane, text):
        for _ in range(50):
            if text in self.screen(pane):
                return
            time.sleep(0.1)
        self.fail(f"{text!r} never showed: {self.screen(pane)}")

    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="tg", dir="/tmp")
        self.sock = os.path.join(self.dir, "s")
        self.tmux("-f", "/dev/null", "new-session", "-d", "-x", "100", "-y", "30", "cat")
        self.me = self.tmux("list-panes", "-F", "#{pane_id}")
        # Shows what it was started with and what it is sent\\; "ask" opens a dialog.
        self.agent = os.path.join(self.dir, "claude")
        with open(self.agent, "w") as f:
            f.write("""#!/bin/sh
echo "started: $*"
while read -r line; do
  echo "got: $line"
  if [ "$line" = ask ]; then
    echo "Do you want to proceed?"
    echo " > 1. Yes"
    echo "   2. No"
  fi
done
""")
        os.chmod(self.agent, 0o755)

    def tearDown(self):
        self.tmux("kill-server")
        shutil.rmtree(self.dir)

    def hook(self, command):
        env = dict(os.environ, TMUX=f"{self.sock},0,0", TMUX_PANE=self.me)
        out = subprocess.run([HOOK], input=json.dumps({"tool_input": {"command": command}}),
                             capture_output=True, text=True, check=True, env=env).stdout
        return json.loads(out)["hookSpecificOutput"]["permissionDecisionReason"] if out else None

    def test_private(self):
        mine = self.tmux("split-window", "-d", "-P", "-F", "#{pane_id}", "cat")
        self.tmux("set", "-p", "-t", mine, "@agent_control", "on")
        self.assertEqual(self.pane("send", mine, "secret-row").returncode, 0)
        self.until(mine, "secret-row")
        self.assertEqual(self.pane("capture", mine).returncode, 0)
        self.assertIsNone(self.hook(f"tmux capture-pane -p -t {mine}"))
        # Kept private: neither the script nor tmux itself reads it.
        self.tmux("set", "-p", "-t", mine, "@agent_private", "on")
        for args in (("capture", mine), ("wait", mine, "secret", "1")):
            with self.subTest(args):
                out = self.pane(*args)
                self.assertEqual(out.returncode, 4, out.stderr)
                self.assertIn("private", out.stderr)
                self.assertNotIn("secret-row", out.stdout)
        for command in (f"tmux capture-pane -p -t {mine}", f"tmux capturep -pt{mine}",
                        f"tmux pipe-pane -O -t {mine} 'cat >> /tmp/x'",
                        f"tmux list-panes \\; capture-pane -p -t {mine}"):
            with self.subTest(command):
                self.assertIn("private", self.hook(command) or "")
        # Another pane is still readable.
        self.assertIsNone(self.hook(f"tmux capture-pane -p -t {self.me}"))

    def spawn(self, *flags):
        out = self.pane("agent", "--name", "w", "--cmd", self.agent, *flags, "--", "go")
        self.assertEqual(out.returncode, 0, out.stderr)
        self.until(out.stdout.strip(), "started:")
        return out.stdout.strip()

    def test_own_agent(self):
        w = self.spawn("--model", "haiku", "--effort", "low")
        self.assertIn("--model haiku --effort low go", self.screen(w))
        self.assertEqual(self.pane("send", "w", "hello").returncode, 0)
        self.until(w, "got: hello")
        self.assertEqual(self.pane("send", "w", "/model opus").returncode, 4)

    def test_dialog_while_state_says_working(self):
        w = self.spawn()
        self.pane("send", "w", "ask")
        self.until(w, "2. No")
        self.tmux("set", "-p", "-t", w, "@agent_state", "working")
        for args in (("send", "w", "carry on"), ("keys", "w", "Enter"), ("keys", "w", "1"), ("effort", "w", "high")):
            with self.subTest(args):
                self.assertNotEqual(self.pane(*args).returncode, 0)
        self.assertNotIn("carry on", self.screen(w))
        self.assertEqual(self.pane("keys", "w", "Escape").returncode, 0)

    def test_in_copy_mode(self):
        w = self.spawn()
        self.tmux("copy-mode", "-t", w)
        for args in (("send", "w", "hello"), ("keys", "w", "Enter"), ("effort", "w", "high")):
            with self.subTest(args):
                out = self.pane(*args)
                self.assertEqual(out.returncode, 4, out.stderr)
                self.assertIn("copy-mode", out.stderr)
        self.tmux("send-keys", "-t", w, "-X", "cancel")
        self.assertEqual(self.pane("keys", "w", "Escape").returncode, 0)

    def test_blocked(self):
        w = self.spawn()
        self.tmux("set", "-p", "-t", w, "@agent_state", "blocked")
        self.assertEqual(self.pane("send", "w", "yes").returncode, 4)

    def test_pane_of_another(self):
        other = self.tmux("split-window", "-d", "-P", "-F", "#{pane_id}", "cat")
        self.assertEqual(self.pane("send", other, "hi").returncode, 4)
        self.assertEqual(self.pane("keys", other, "C-c").returncode, 4)
        self.tmux("set", "-p", "-t", other, "@agent_control", "on")
        self.assertEqual(self.pane("send", other, "hi").returncode, 0)
        self.until(other, "hi")

    def test_no_name(self):
        self.tmux("split-window", "-d", "cat")
        for args in (("send", "", "hi"), ("keys", "", "C-c"), ("kill", "")):
            with self.subTest(args):
                self.assertNotEqual(self.pane(*args).returncode, 0)
        self.assertEqual(len(self.tmux("list-panes").splitlines()), 2)

    def test_links(self):
        """Waits and messages are published while they hold."""
        w = self.spawn()
        links = lambda: self.tmux("show", "-pqv", "-t", self.me, "@agent_links")
        self.pane("send", "w", "hello")
        self.assertRegex(links(), rf"^message:{w}:\d+$")
        env = dict(os.environ, TMUX=f"{self.sock},0,0", TMUX_PANE=self.me)
        wait = subprocess.Popen([PANE, "wait-agent", "w", "30"], env=env, stdout=subprocess.PIPE, text=True)
        for _ in range(50):
            if "waits" in links():
                break
            time.sleep(0.1)
        self.assertRegex(links(), rf"waits:{w}:\d+$")
        self.tmux("set", "-p", "-t", w, "@agent_state", "blocked")
        self.assertEqual(wait.communicate(timeout=10)[0], "blocked\n")
        self.assertNotIn("waits", links())

    def box(self, newlines):
        """Start an agent with an input box that takes NEWLINES Enters for newlines."""
        with open(self.agent, "w") as f:
            f.write(BOX.replace("NEWLINES", str(newlines)))
        out = self.pane("agent", "--name", "w", "--cmd", self.agent, "--", "go")
        self.until(out.stdout.strip(), "❯")
        return out.stdout.strip()

    def test_enter_taken_for_newline(self):
        for newlines in (0, 1, 2):
            for text in ("hello there", "first\nsecond line", "y", "word " * 60):
                with self.subTest(newlines=newlines, text=text):
                    w = self.box(newlines)
                    out = self.pane("send", "w", text)
                    self.assertEqual(out.returncode, 0, out.stderr)
                    self.until(w, "SENT 1")
                    time.sleep(0.3)
                    self.assertNotIn("SENT 2", self.screen(w))
                    self.tmux("kill-pane", "-t", w)

    def test_enter_never_submits(self):
        w = self.box(99)
        out = self.pane("send", "w", "hello there")
        self.assertEqual(out.returncode, 1)
        self.assertIn("not sent", out.stderr)
        self.assertEqual(self.tmux("show", "-pqv", "-t", self.me, "@agent_links"), "")

    def test_starting_agents(self):
        for flag in ("--dangerously-skip-permissions", "--permission-mode bypassPermissions"):
            out = self.pane("agent", "--cmd", f"{self.agent} {flag}", "--", "go")
            self.assertEqual(out.returncode, 4, flag)
        # An agent started by an agent starts no more.
        self.assertEqual(self.pane("agent", "--cmd", self.agent, "--", "go", me=self.spawn()).returncode, 4)


if __name__ == "__main__":
    unittest.main()
