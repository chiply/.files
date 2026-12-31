"""tmux-recover must bring back every agent in its own pane, and only those.

Runs tmux servers of its own, with a stand-in for `claude'.  Every tmux
call here names a socket of the test's own (-L trtest-PID-N, in a fresh
TMUX_TMPDIR): never the default one, where the real agents run.

    python3 -m unittest tests/test_tmux_recover.py
"""

import glob
import json
import os
import shutil
import signal
import subprocess
import tempfile
import time
import unittest
import uuid

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "files")
RECOVER = os.path.abspath(os.path.join(ROOT, ".local", "bin", "tmux-recover"))
HOOK = os.path.abspath(os.path.join(ROOT, ".claude", "claude-agent-state.sh"))

# Keeps the session file Claude Code keeps, and logs how it was started.
CLAUDE = """#!/bin/bash
printf '%s\\x1f' "$PWD" "$@" >> "$HOME/starts"; echo >> "$HOME/starts"
id=
while [ $# -gt 0 ]; do
  case "$1" in --session-id|--resume) id=$2; shift ;; esac
  shift
done
[ -n "$id" ] || id=$(uuidgen | tr A-Z a-z)
f="$HOME/.claude/sessions/$$.json"
mkdir -p "$HOME/.claude/sessions" "$HOME/.claude/projects/p"
touch "$HOME/.claude/projects/p/$id.jsonl"
echo "{\\"pid\\":$$,\\"sessionId\\":\\"$id\\",\\"cwd\\":\\"$PWD\\",\\"kind\\":\\"interactive\\"}" > "$f"
trap 'rm -f "$f"; exit' HUP TERM INT
while :; do sleep 0.2; done
"""


class Recover(unittest.TestCase):
    maxDiff = None

    def setUp(self):
        self.home = os.path.realpath(tempfile.mkdtemp(prefix="tr", dir="/tmp"))
        Recover.n = getattr(Recover, "n", 0) + 1
        self.sock = "trtest-%d-%d" % (os.getpid(), Recover.n)
        assert self.home.startswith("/private/tmp/tr") or self.home.startswith("/tmp/tr"), self.home
        os.makedirs(os.path.join(self.home, "bin"))
        for d in ("one", "two dirs"):
            os.makedirs(os.path.join(self.home, d))
        fake = os.path.join(self.home, "bin", "claude")
        with open(fake, "w") as f:
            f.write(CLAUDE)
        os.chmod(fake, 0o755)
        self.env = {k: v for k, v in os.environ.items()
                    if k not in ("TMUX", "TMUX_PANE", "XDG_STATE_HOME", "XDG_CONFIG_HOME") and not k.startswith("CLAUDE")}
        self.env.update(HOME=self.home, SHELL="/bin/bash", TMUX_TMPDIR=self.home,
                        PATH=os.path.join(self.home, "bin") + ":" + os.environ["PATH"])
        with open(os.path.join(self.home, ".tmux.conf"), "w") as f:
            f.write("set -g base-index 1\nset -g pane-base-index 1\nset -g default-shell /bin/bash\n")

    def tearDown(self):
        self.tmux("kill-server")
        time.sleep(0.5)
        shutil.rmtree(self.home, ignore_errors=True)

    def run_(self, *args, **kw):
        # The guard: no tmux, and no tmux-recover, without our own socket.
        name = os.path.basename(args[0])
        if name in ("tmux", "tmux-recover"):
            assert args[1:3] == ("-L", self.sock) and self.sock.startswith("trtest-"), args
        assert self.env["TMUX_TMPDIR"] == self.home and "TMUX" not in self.env
        return subprocess.run(args, env=self.env, stdin=subprocess.DEVNULL, capture_output=True, text=True, **kw)

    def tmux(self, *args):
        return self.run_("tmux", "-L", self.sock, *args).stdout.strip()

    def recover(self, *args):
        return self.run_(RECOVER, "-L", self.sock, *args, timeout=90)

    def path(self, d):
        return os.path.join(self.home, d)

    def agent(self, where, d, *flags):
        """An agent in a new window WHERE; returns its conversation id."""
        sid = str(uuid.uuid4())
        new = ["new-window", "-d", "-t", where] if self.tmux("ls") else ["new-session", "-d", "-s", where, "-x", "120", "-y", "40"]
        self.tmux(*new, "-c", self.path(d), "claude", "--session-id", sid, *flags)
        return sid

    def where(self):
        """{conversation id: (session:window.pane, directory)}."""
        out = {}
        panes = dict(line.split(" ", 1) for line in self.tmux(
            "list-panes", "-a", "-F", "#{pane_pid} #{session_name}:#{window_index}.#{pane_index}").splitlines()
            if "_tmuxel_" not in line)
        up = dict(line.split() for line in self.run_("ps", "-axo", "pid=,ppid=").stdout.splitlines())
        for f in glob.glob(self.path(".claude/sessions/*.json")):
            with open(f) as fh:
                d = json.load(fh)
            at = str(d["pid"])
            while at in up and at not in panes:
                at = up[at]
            if at in panes:
                out[d["sessionId"]] = (panes[at], d["cwd"])
        return out

    def crash(self):
        os.kill(int(self.tmux("display", "-p", "#{pid}")), signal.SIGKILL)
        time.sleep(1.5)

    def starts(self):
        with open(self.path("starts")) as f:
            return [line.rstrip("\n").split("\x1f")[1:-1] for line in f if line.strip()]

    def end(self, sid, reason):
        pane = self.tmux("list-panes", "-a", "-F", "#{pane_id}").split()[0]
        # The hook's own tmux calls go where $TMUX points: our server.
        env = dict(self.env, TMUX_PANE=pane,
                   TMUX="%s,%s,0" % (os.path.join(self.home, "tmux-%d" % os.getuid(), self.sock),
                                     self.tmux("display", "-p", "#{pid}")))
        subprocess.run([HOOK], env=env, text=True, check=True,
                       input=json.dumps({"hook_event_name": "SessionEnd", "session_id": sid, "reason": reason}))

    def build(self):
        ids = [self.agent("0", "one", "--dangerously-skip-permissions", "do this --model now"),
               self.agent("0:3", "one", "--effort", "high", "--add-dir", self.path("two dirs")),
               self.agent("0:4", "two dirs")]
        self.tmux("split-window", "-d", "-h", "-t", "0:4", "-c", self.path("one"))
        self.tmux("rename-window", "-t", "0:3", "it's named")
        self.tmux("set", "-p", "-t", "0:3.1", "@agent_note", 'ask "Bo" about $PATH; #{x}')
        self.tmux("select-window", "-t", "0:3")
        self.tmux("new-session", "-d", "-s", "_tmuxel_0_1", "-t", "0")
        self.tmux("new-session", "-d", "-s", "work", "-c", self.path("two dirs"))
        time.sleep(1.5)
        return ids

    def test_crash(self):
        for end in ("crash", "kill"):
            with self.subTest(end):
                ids = self.build()
                before, layout = self.where(), self.tmux("list-windows", "-a", "-F", "#{window_index} #{window_panes}")
                self.assertEqual(set(before), set(ids))
                self.recover("save")
                if end == "crash":
                    self.crash()
                else:
                    self.tmux("kill-server")
                    time.sleep(1.5)
                self.assertEqual(self.where(), {})
                n = len(self.starts())
                done = self.recover("--yes")
                self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
                self.assertEqual(self.where(), before)
                self.assertEqual(sorted(self.tmux("ls", "-F", "#{session_name}").split()), ["0", "work"])
                self.assertIn("3 it's named", self.tmux("list-windows", "-t", "0", "-F", "#{window_index} #{window_name}"))
                self.assertEqual(self.tmux("display", "-p", "-t", "0", "#{window_index}"), "3")
                self.assertEqual(self.tmux("show", "-pv", "-t", "0:3.1", "@agent_note"), 'ask "Bo" about $PATH; #{x}')
                self.assertEqual(self.tmux("list-panes", "-t", "0:4", "-F", "#{pane_index}").split(), ["1", "2"])
                # The flags, not the first prompt, and nothing like --continue.
                again = {s[1]: s[2:] for s in self.starts()[n:]}
                self.assertEqual(again[ids[0]], ["--dangerously-skip-permissions"])
                self.assertEqual(again[ids[1]], ["--effort", "high", "--add-dir", self.path("two dirs")])
                self.assertEqual(again[ids[2]], [])
                self.assertTrue(layout)
                # A second time there is nothing left to do.
                self.assertNotEqual(self.recover("--yes").returncode, 0)
                self.tmux("kill-server")
                time.sleep(1)

    def test_quit_stays_closed_and_died_comes_back(self):
        ids = self.build()
        self.tmux("set", "-g", "remain-on-exit", "on")
        self.recover("save")
        pids = {}
        for f in glob.glob(self.path(".claude/sessions/*.json")):
            with open(f) as fh:
                d = json.load(fh)
            pids[d["sessionId"]] = d["pid"]
        self.end(ids[0], "prompt_input_exit")
        self.end(ids[1], "other")
        os.kill(pids[ids[0]], signal.SIGTERM)
        os.kill(pids[ids[1]], signal.SIGKILL)
        time.sleep(1)
        self.recover("save")
        self.recover("save")
        self.crash()
        self.recover("--yes")
        self.assertEqual(set(self.where()), set(ids[1:]))

    def test_pending_is_per_socket_and_once(self):
        self.build()
        self.recover("save")
        self.assertNotEqual(self.recover("pending").returncode, 0)   # it is running
        self.crash()
        out = self.recover("pending")
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("3 agents", out.stdout)
        self.assertIn("Run tmux-recover", out.stdout)
        # A server on another socket is offered none of it
        mine, self.sock = self.sock, self.sock + "-other"
        try:
            self.assertNotEqual(self.recover("pending").returncode, 0)
            self.assertNotEqual(self.recover("--dry-run").returncode, 0)
        finally:
            self.sock = mine
        # As a message: once per server
        self.tmux("new-session", "-d", "-s", "x")
        self.assertEqual(self.recover("pending", "--message").returncode, 0)
        self.assertEqual(self.tmux("show", "-gv", "@recover-noticed"), "on")
        self.assertEqual(self.recover("pending", "--message").returncode, 0)

    def test_private_terminal(self):
        """A terminal of yours comes back tied to its agent, its text unsaved."""
        self.agent("0", "one")
        agent = self.tmux("display", "-p", "-t", "0:0.0", "#{pane_id}")
        term = self.tmux("new-session", "-d", "-s", "terminals", "-P", "-F", "#{pane_id}",
                         "-c", self.path("one"))
        self.tmux("set", "-p", "-t", term, "@companion_of", agent)
        self.tmux("set", "-p", "-t", term, "@companion_name", "db")
        open_ = self.tmux("split-window", "-d", "-P", "-F", "#{pane_id}", "-t", "terminals")
        time.sleep(1.5)
        self.recover("save")
        folder = glob.glob(self.path(".local/state/tmux-recover/servers/*/text"))[0]
        self.assertIn(term, os.listdir(folder))
        # Made private: what was written goes, and nothing more is.
        self.tmux("set", "-p", "-t", term, "@agent_private", "on")
        self.recover("save")
        self.assertNotIn(term, os.listdir(folder))
        self.assertIn(open_, os.listdir(folder))
        self.crash()
        done = self.recover("--yes")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        agent = self.tmux("display", "-p", "-t", "0:0.0", "#{pane_id}")
        term = self.tmux("display", "-p", "-t", "terminals:0.0", "#{pane_id}")
        self.assertEqual(self.tmux("show", "-pv", "-t", term, "@companion_of"), agent)
        self.assertEqual(self.tmux("show", "-pv", "-t", term, "@companion_name"), "db")
        self.assertEqual(self.tmux("show", "-pv", "-t", term, "@agent_private"), "on")

    def test_text_of_closed_panes_is_pruned(self):
        self.tmux("new-session", "-d", "-s", "0", "-x", "80", "-y", "20")
        self.tmux("split-window", "-d", "-t", "0")
        self.recover("save")
        folder = glob.glob(self.path(".local/state/tmux-recover/servers/*/text"))[0]
        first = set(os.listdir(folder))
        self.assertEqual(len(first), 2)
        gone = self.tmux("list-panes", "-t", "0", "-F", "#{pane_id}").split()[-1]
        self.tmux("kill-pane", "-t", gone)
        self.tmux("split-window", "-d", "-t", "0")      # a new shape: a new save
        for _ in range(11):                             # past KEEP_SAVES of them
            self.tmux("split-window", "-d", "-t", "0")
            self.recover("save")
            self.tmux("kill-pane", "-t", self.tmux("list-panes", "-t", "0", "-F", "#{pane_id}").split()[-1])
        self.recover("save")
        self.assertNotIn(gone, os.listdir(folder))

    def test_new_server_does_not_hide_the_old(self):
        ids = self.build()
        self.recover("save")
        self.crash()
        self.tmux("new-session", "-d", "-s", "0")
        self.recover("save")
        self.assertEqual(self.recover("--yes").returncode, 0)
        self.assertEqual(set(self.where()), set(ids))
        self.assertIn("0-2", self.tmux("ls", "-F", "#{session_name}").split())

    def test_not_twice_and_not_without_a_transcript(self):
        ids = self.build()
        self.recover("save")
        self.crash()
        os.remove(self.path(".claude/projects/p/%s.jsonl" % ids[0]))
        other = subprocess.Popen([self.path("bin/claude"), "--resume", ids[1]], env=self.env, cwd=self.home)
        time.sleep(1)
        try:
            out = self.recover("--yes").stdout
            self.assertIn("already open", out)
            self.assertIn("transcript is gone", out)
            self.assertEqual(set(self.where()), {ids[2]})
            self.assertEqual(len(self.tmux("list-windows", "-t", "0").splitlines()), 3)
        finally:
            other.terminate()
            other.wait()

    @unittest.skipUnless(os.environ.get("TR_NEWER_TMUX"), "TR_NEWER_TMUX: a directory with a newer tmux")
    def test_restore_on_newer_tmux(self):
        """Saved by this tmux, restored by the one an upgrade brings."""
        ids = self.build()
        self.recover("save")
        self.crash()
        self.env["PATH"] = os.environ["TR_NEWER_TMUX"] + ":" + self.env["PATH"]
        self.assertNotEqual(self.run_("tmux", "-L", self.sock, "-V").stdout, subprocess.run(
            ["tmux", "-V"], capture_output=True, text=True).stdout)
        done = self.recover("--yes")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(set(self.where()), set(ids))
        self.assertEqual(self.tmux("list-panes", "-t", "0:4", "-F", "#{pane_index}").split(), ["1", "2"])
        self.assertIn("3 it's named", self.tmux("list-windows", "-t", "0", "-F", "#{window_index} #{window_name}"))

    def test_dry_run_changes_nothing(self):
        self.build()
        self.recover("save")
        self.crash()
        self.assertEqual(self.recover("--dry-run").returncode, 0)
        self.assertEqual(self.tmux("ls"), "")


if __name__ == "__main__":
    unittest.main()
