"""PREFIX a goes to the agent that needs you most, and stays in your session.

Covers files/.tmux/scripts/agent-next on a tmux server of its own, with a
control-mode client standing in for tmuxel's (attached to a grouped
_tmuxel_ session, as Emacs's is).

    python3 -m unittest tests/test_agent_next.py
"""

import os
import shutil
import subprocess
import tempfile
import time
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "files", ".tmux", "scripts", "agent-next")


class AgentNext(unittest.TestCase):
    def setUp(self):
        self.dir = os.path.realpath(tempfile.mkdtemp(prefix="an", dir="/tmp"))
        self.sock = "antest-%d-%d" % (os.getpid(), id(self) % 100000)
        assert self.dir.startswith(("/private/tmp/an", "/tmp/an")), self.dir
        self.env = {k: v for k, v in os.environ.items() if k not in ("TMUX", "TMUX_PANE")}
        self.env["TMUX_TMPDIR"] = self.dir
        self.tmux("-f", "/dev/null", "new-session", "-d", "-s", "0", "-x", "80", "-y", "24", "sleep 300")
        for _ in range(3):
            self.tmux("new-window", "-d", "-t", "0:", "sleep 300")
        self.tmux("new-session", "-d", "-t", "0", "-s", "_tmuxel_0_1")
        self.panes = self.tmux("list-panes", "-s", "-t", "0", "-F", "#{pane_id}").split()
        self.client = subprocess.Popen(["tmux", "-L", self.sock, "-C", "attach", "-t", "_tmuxel_0_1"],
                                       env=self.env, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                                       stderr=subprocess.DEVNULL)
        for _ in range(50):
            self.name = self.tmux("list-clients", "-F", "#{client_name}")
            if self.name:
                break
            time.sleep(0.1)
        self.assertTrue(self.name)

    def tearDown(self):
        self.client.stdin.close()
        self.client.wait(timeout=5)
        self.tmux("kill-server")
        shutil.rmtree(self.dir, ignore_errors=True)

    def tmux(self, *args):
        # The guard: only our own socket, in our own folder.
        assert self.sock.startswith("antest-") and self.env["TMUX_TMPDIR"] == self.dir
        return subprocess.run(["tmux", "-L", self.sock, *args], env=self.env, stdin=subprocess.DEVNULL,
                              capture_output=True, text=True).stdout.strip()

    def state(self, index, value):
        self.tmux("set", "-p", "-t", self.panes[index], "@agent_state", value)

    def press(self):
        """Run agent-next as the binding does; where the client is then."""
        path = self.tmux("display", "-p", "#{socket_path}")
        env = dict(self.env, TMUX="%s,%s,0" % (path, self.tmux("display", "-p", "#{pid}")))
        subprocess.run([SCRIPT, self.name], env=env, check=True, timeout=10)
        return tuple(self.tmux("display", "-p", "-c", self.name, "#{session_name} #{pane_id}").split())

    def test_blocked_first_and_stays_in_the_tmuxel_session(self):
        self.state(1, "blocked")
        self.state(2, "done")
        self.state(3, "idle")
        self.assertEqual(self.press(), ("_tmuxel_0_1", self.panes[1]))
        # The one blocked pane is skipped when you are on it: the done one.
        self.assertEqual(self.press(), ("_tmuxel_0_1", self.panes[2]))
        self.assertEqual(self.press(), ("_tmuxel_0_1", self.panes[1]))

    def test_walks_through_every_done_one(self):
        for i in (1, 2, 3):
            self.state(i, "done")
        seen = [self.press()[1] for _ in range(4)]
        self.assertEqual(seen, [self.panes[1], self.panes[2], self.panes[3], self.panes[1]])

    def test_none(self):
        self.state(1, "idle")
        before = self.tmux("display", "-p", "-c", self.name, "#{pane_id}")
        self.press()
        self.assertEqual(self.tmux("display", "-p", "-c", self.name, "#{pane_id}"), before)


if __name__ == "__main__":
    unittest.main()
