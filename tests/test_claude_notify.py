"""Which agent turns give a banner.

Covers files/.claude/claude-notify.sh on a tmux server of its own, with
stand-ins for emacsclient-live (records the form it is given) and
pane-in-view (says what a file says).

    python3 -m unittest tests/test_claude_notify.py
"""

import json
import os
import shutil
import subprocess
import tempfile
import time
import unittest

HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "files", ".claude", "claude-notify.sh")


class Notify(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="cn", dir="/tmp")
        self.sock = os.path.join(self.dir, "s")
        self.tmux("-f", "/dev/null", "new-session", "-d", "cat")
        self.pane = self.tmux("list-panes", "-F", "#{pane_id}")
        self.sent = os.path.join(self.dir, "sent")
        self.view = os.path.join(self.dir, "view")
        self.ec = self.script("ec", f'printf "%s\\n" "$2" >> {self.sent}')
        self.in_view = self.script("iv", f'[ -e {self.view} ]')

    def tearDown(self):
        self.tmux("kill-server")
        shutil.rmtree(self.dir, ignore_errors=True)

    def script(self, name, body):
        path = os.path.join(self.dir, name)
        with open(path, "w") as f:
            f.write("#!/bin/sh\n" + body + "\n")
        os.chmod(path, 0o755)
        return path

    def tmux(self, *args):
        env = {k: v for k, v in os.environ.items() if k not in ("TMUX", "TMUX_PANE")}
        return subprocess.run(["tmux", "-S", self.sock, *args], env=env, stdin=subprocess.DEVNULL,
                              capture_output=True, text=True, check=False).stdout.strip()

    def hook(self, event, tmux=True, **more):
        env = dict(os.environ, TMPDIR=self.dir, EMACSCLIENT_LIVE=self.ec, PANE_IN_VIEW=self.in_view,
                   CLAUDE_NOTIFY_MIN_SECONDS="0")
        env.pop("TMUX", None)
        env.pop("TMUX_PANE", None)
        if tmux:
            env.update(TMUX=f"{self.sock},0,0", TMUX_PANE=self.pane)
        payload = {"hook_event_name": event, "session_id": "abc", "cwd": "/x/proj", **more}
        subprocess.run([HOOK], input=json.dumps(payload), env=env, text=True, check=True, timeout=10)

    def banners(self):
        try:
            with open(self.sent) as f:
                return f.read().splitlines()
        except FileNotFoundError:
            return []

    def turn(self, **more):
        self.hook("UserPromptSubmit")
        self.hook("Stop", last_assistant_message="All done.", **more)

    def test_a_turn_you_started_gives_one_gathered_banner(self):
        self.tmux("set", "-p", "-t", self.pane, "@agent_session", "Fix the build")
        self.turn()
        [form] = self.banners()
        self.assertIn("zetta-notify-gathered", form)
        self.assertIn('"Fix the build · proj"', form)
        self.assertIn("All done.", form)

    def test_a_turn_another_agent_sent_gives_none(self):
        self.tmux("set", "-p", "-t", self.pane, "@spawned_sent_at", str(int(time.time())))
        self.turn()
        self.assertEqual(self.banners(), [])

    def test_an_old_send_does_not_count(self):
        self.tmux("set", "-p", "-t", self.pane, "@spawned_sent_at", str(int(time.time()) - 600))
        self.turn()
        self.assertEqual(len(self.banners()), 1)

    def test_a_worker_pane_gives_none(self):
        self.tmux("set", "-p", "-t", self.pane, "@spawned_by", "%9")
        self.turn()
        self.assertEqual(self.banners(), [])

    def test_a_pane_in_view_gives_none(self):
        open(self.view, "w").close()
        self.turn()
        self.assertEqual(self.banners(), [])

    def test_a_permission_prompt_gives_an_urgent_banner(self):
        self.hook("Notification", notification_type="permission_prompt",
                  message="Claude needs your permission to use Bash")
        [form] = self.banners()
        self.assertIn("'high", form)
        self.assertIn("permission to use Bash", form)

    def test_a_worker_asking_permission_still_tells_you(self):
        self.tmux("set", "-p", "-t", self.pane, "@spawned_by", "%9")
        self.hook("Notification", notification_type="permission_prompt", message="Claude needs your permission")
        self.assertEqual(len(self.banners()), 1)

    def test_the_idle_reminder_gives_none(self):
        self.hook("Notification", notification_type="idle_prompt", message="Claude is waiting for your input")
        self.hook("Notification", message="Claude is waiting for your input")
        self.assertEqual(self.banners(), [])

    def test_outside_tmux_claude_code_banners_itself(self):
        self.hook("Notification", tmux=False, notification_type="permission_prompt", message="Claude needs your permission")
        self.assertEqual(self.banners(), [])


if __name__ == "__main__":
    unittest.main()
