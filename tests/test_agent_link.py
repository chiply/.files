"""Claude's SendMessage to another session shows as a link in the sidebar.

Covers files/.claude/claude-agent-link.sh, on a tmux server of its own.

    python3 -m unittest tests/test_agent_link.py
"""

import json
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "files", ".claude")
HOOK = os.path.join(ROOT, "claude-agent-link.sh")
SENT = {"success": True, "message": "“hi” → worker (another Claude session on this machine)", "msg_id": "1"}


class Link(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="al", dir="/tmp")
        self.sock = os.path.join(self.dir, "s")
        self.sessions = os.path.join(self.dir, ".claude", "sessions")
        os.makedirs(self.sessions)
        self.tmux("-f", "/dev/null", "new-session", "-d", "-x", "100", "-y", "30", "cat")
        self.me = self.tmux("list-panes", "-F", "#{pane_id}")
        self.other = self.split()
        self.session("worker", self.other)

    def tearDown(self):
        self.tmux("kill-server")
        shutil.rmtree(self.dir)

    def tmux(self, *args):
        env = {k: v for k, v in os.environ.items() if k not in ("TMUX", "TMUX_PANE")}
        return subprocess.run(["tmux", "-S", self.sock, *args], env=env, stdin=subprocess.DEVNULL,
                              capture_output=True, text=True).stdout.strip()

    def split(self):
        return self.tmux("split-window", "-d", "-P", "-F", "#{pane_id}", "cat")

    def session(self, name, pane, pid=None, file=None):
        pid = pid or int(self.tmux("display", "-p", "-t", pane, "#{pane_pid}"))
        with open(os.path.join(self.sessions, f"{file or pid}.json"), "w") as f:
            json.dump({"pid": pid, "name": name, "tmux": f"0:@1.{pane}", "sessionId": f"id-{name}",
                       "messagingSocketPath": f"/tmp/cc-socks/{pid}.sock"}, f)

    def links(self, to, response=SENT, message="hi"):
        payload = {"hook_event_name": "PostToolUse", "tool_name": "SendMessage",
                   "tool_input": {"to": to, "message": message}, "tool_response": response}
        env = dict(os.environ, HOME=self.dir, TMUX=f"{self.sock},0,0", TMUX_PANE=self.me)
        out = subprocess.run([HOOK], input=json.dumps(payload), env=env, capture_output=True, text=True)
        self.assertEqual((out.returncode, out.stdout), (0, ""))
        return self.tmux("show", "-pqv", "-t", self.me, "@agent_links")

    def test_sent(self):
        pid = self.tmux("display", "-p", "-t", self.other, "#{pane_pid}")
        # The last is the address a reply goes to.
        for to in ("worker", "worker [3fa9c1]", "id-worker", f"uds:/tmp/cc-socks/{pid}.sock"):
            with self.subTest(to):
                self.tmux("set", "-pu", "-t", self.me, "@agent_links")
                self.assertRegex(self.links(to), rf"^message:{self.other}:\d+$")

    def test_text_response(self):
        self.assertRegex(self.links("worker", json.dumps(SENT)), rf"^message:{self.other}:\d+$")

    def test_two_sessions(self):
        third = self.split()
        self.session("docs", third)
        self.links("worker")
        self.assertRegex(self.links("docs"), rf"^message:{self.other}:\d+ message:{third}:\d+$")

    def test_no_link(self):
        self.session("gone", self.other, pid=99999999)
        self.session("elsewhere", self.other, pid=os.getpid(), file="elsewhere")
        self.session("me", self.me)
        cases = {
            "unknown": ("nobody",),
            "ended": ("gone",),
            "not in that pane": ("elsewhere",),
            "itself": ("me",),
            "failed": ("worker", {"success": False, "message": "no such agent"}),
            "teammate": ("worker", dict(SENT, routing={"target": "@worker"})),
            "subagent": ("worker", dict(SENT, resumedAgentId="a1")),
            "only subscribed": ("worker", SENT, ""),
        }
        for name, args in cases.items():
            with self.subTest(name):
                self.assertEqual(self.links(*args), "")

    def test_namesakes(self):
        self.session("worker", self.split())
        self.assertEqual(self.links("worker"), "")


if __name__ == "__main__":
    unittest.main()
