"""Tests for ~/.tmux/scripts/keys, the key sheet.

Every tmux server here is the test's own: -L tktest-PID-N in a fresh
TMUX_TMPDIR, never the default socket.  The script's own throwaway server
(tmux's stock keys) runs in that TMUX_TMPDIR too.
"""

import json
import os
import re
import shlex
import shutil
import subprocess
import tempfile
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KEYS = os.path.join(REPO, "files", ".tmux", "scripts", "keys")
CONF = os.path.join(REPO, "files", ".tmux.conf")
N = [0]


class Keys(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.mkdtemp(prefix="tk", dir="/tmp")
        self.home = os.path.realpath(self.home)
        assert re.match(r"^/private/tmp/tk|^/tmp/tk", self.home), self.home
        N[0] += 1
        self.sock = "tktest-%d-%d" % (os.getpid(), N[0])
        os.makedirs(os.path.join(self.home, ".tmux", "plugins", "demo-plugin"))
        with open(os.path.join(self.home, ".tmux.conf"), "w") as f:
            f.write('bind -N "Panes: my split" | split-window -h\n'
                    "bind Z display-message hi\n"
                    "bind f run-shell -b '%s/.tmux/plugins/demo-plugin/x.sh'\n"
                    "unbind '\"'\n" % self.home)
        self.env = {k: v for k, v in os.environ.items()
                    if not k.startswith("TMUX") and not k.startswith("XDG_")}
        self.env.update(HOME=self.home, TMUX_TMPDIR=self.home,
                        XDG_STATE_HOME=os.path.join(self.home, "state"),
                        XDG_CACHE_HOME=os.path.join(self.home, "cache"))
        self.tmux("-f", os.path.join(self.home, ".tmux.conf"), "new", "-d", "-s", "t",
                  "-x", "100", "-y", "20", "sleep 300")

    def tearDown(self):
        self.tmux("kill-server")
        shutil.rmtree(self.home, ignore_errors=True)

    def guard(self, args):
        assert self.sock.startswith("tktest-") and self.env["TMUX_TMPDIR"] == self.home
        assert "TMUX" not in self.env

    def tmux(self, *args):
        self.guard(args)
        return subprocess.run(["tmux", "-L", self.sock] + list(args), env=self.env,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              universal_newlines=True, timeout=20)

    def keys(self, *args):
        self.guard(args)
        return subprocess.run(["python3", "-I", KEYS, "-L", self.sock] + list(args),
                              env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              universal_newlines=True, timeout=60)

    def sheet(self, *extra):
        r = self.keys("sheet", "--plain", "--width", "130", *extra)
        self.assertEqual(r.returncode, 0, r.stderr)
        return r.stdout

    def test_groups_by_where_keys_come_from(self):
        out = self.sheet()
        self.assertIn("[ yours ]", out)
        self.assertIn("[ demo-plugin ]", out)
        self.assertIn("[ tmux ]", out)
        self.assertIn("my split", out)                      # a note is the description
        self.assertRegex(out, r'"\s+split window vertically \(unbound\)')
        self.assertIn("Taken by other keys", out)
        self.assertIn("0-9", out)                           # the numbers on one row
        # The stock server went away, and left only our own socket behind
        socks = os.listdir(os.path.join(self.home, "tmux-%d" % os.getuid()))
        self.assertEqual(socks, [self.sock])

    def test_check_lists_keys_with_no_note(self):
        r = self.keys("check")
        self.assertEqual(r.returncode, 1)
        self.assertIn("prefix Z", r.stdout)
        self.assertIn("~/.tmux.conf:2", r.stdout)
        self.assertNotIn("prefix |", r.stdout)
        self.assertNotIn("prefix f", r.stdout)              # the plugin's, not yours
        self.tmux("bind", "-N", "Misc: say hi", "Z", "display-message", "hi")
        self.assertEqual(self.keys("check").returncode, 0)

    def test_whats_new(self):
        self.assertIn("nothing new this week", self.sheet())   # the first look: all seen
        self.tmux("bind", "-N", "Misc: something fresh", "Q", "display-message", "q")
        self.tmux("bind", "-N", "Panes: my split, changed", "|", "split-window", "-v")
        out = self.sheet()
        self.assertIn("2 new this week", out)
        self.assertRegex(out, r"\+ C-b Q\s+something fresh")
        self.assertRegex(out, r"~ C-b \|\s+my split, changed")
        self.tmux("unbind", "Q")
        self.assertRegex(self.sheet(), r"- Q\s+something fresh\s+yours, gone from prefix")
        # A week on, the marks are gone
        path = os.path.join(self.home, "state", "tmux-keys", "seen.json")
        with open(path) as f:
            state = json.load(f)
        for v in list(state["keys"].values()) + list(state["gone"].values()):
            if v["since"]:
                v["since"] -= 8 * 86400
        with open(path, "w") as f:
            json.dump(state, f)
        out = self.sheet()
        self.assertIn("nothing new this week", out)
        self.assertNotIn("gone from", out)

    def test_copy_mode_keys_count_once_shown(self):
        self.sheet()
        out = self.sheet("--all")
        self.assertIn("IN COPY MODE", out)
        self.assertIn("nothing new this week", out)   # tracked from the first look

    def test_every_binding_in_the_config_has_a_note(self):
        bare = []
        with open(CONF) as f:
            for i, line in enumerate(f, 1):
                if re.match(r"\s*bind(-key)?\s", line) and " -N " not in line:
                    bare.append("%d: %s" % (i, line.strip()))
        self.assertEqual(bare, [], "give these a note, -N \"Section: what it does\"")


    def test_no_key_is_bound_twice(self):
        """A second bind of a key silently wins: L once lost its resize so."""
        seen, twice = {}, []
        with open(CONF) as f:
            for i, line in enumerate(f, 1):
                # Top level only: a bind inside an `if' may be an alternative.
                if not re.match(r"bind(-key)?\s", line):
                    continue
                try:
                    words = shlex.split(line, comments=True)[1:]
                except ValueError:
                    continue
                table = "prefix"
                while words and words[0].startswith("-") and len(words[0]) > 1:
                    flag = words.pop(0)
                    if flag in ("-N", "-T"):
                        value = words.pop(0)
                        if flag == "-T":
                            table = value
                    elif "n" in flag[1:]:
                        table = "root"
                if words:
                    key = (table, words[0])
                    if key in seen:
                        twice.append("%s %s: lines %d and %d" % (table, words[0], seen[key], i))
                    seen[key] = i
        self.assertEqual(twice, [])


if __name__ == "__main__":
    unittest.main()
