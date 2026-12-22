"""An agent that works in two repositories gets a baseline in each.

Covers files/.claude/agent-diff-hook.sh with two scratch repositories,
outside tmux.

    python3 -m unittest tests/test_agent_diff_hook.py
"""

import json
import os
import shutil
import subprocess
import tempfile
import time
import unittest

HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "files", ".claude", "agent-diff-hook.sh")


class TwoRepos(unittest.TestCase):
    def setUp(self):
        self.dir = os.path.realpath(tempfile.mkdtemp(prefix="adh"))
        self.state = os.path.join(self.dir, "state")
        self.pipes = self.repo("pipelines")
        self.infra = self.repo("infra")

    def tearDown(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def repo(self, name):
        path = os.path.join(self.dir, name)
        os.makedirs(path)
        for args in (["init", "-q"], ["config", "user.email", "t@t"], ["config", "user.name", "t"]):
            subprocess.run(["git", "-C", path, *args], check=True)
        self.write(path, "a.txt", "one\n")
        subprocess.run(["git", "-C", path, "add", "-A"], check=True)
        subprocess.run(["git", "-C", path, "commit", "-qm", "init"], check=True)
        return path

    def write(self, repo, name, text):
        with open(os.path.join(repo, name), "w") as f:
            f.write(text)

    def hook(self, event, cwd=None, **more):
        env = {k: v for k, v in os.environ.items() if k not in ("TMUX", "TMUX_PANE")}
        env.update(XDG_STATE_HOME=self.state, TMPDIR=self.dir)
        payload = {"hook_event_name": event, "session_id": "s1", "cwd": cwd or self.pipes, **more}
        subprocess.run([HOOK], input=json.dumps(payload), env=env, text=True, check=True, timeout=20)

    def log(self, repo):
        path = os.path.join(self.state, "agent-diff", repo.replace("/", "!") + ".jsonl")
        if not os.path.exists(path):
            return []
        with open(path) as f:
            return [json.loads(line) for line in f]

    def events(self, repo, kind):
        return [e for e in self.log(repo) if e["event"] == kind]

    def tree_has(self, repo, tree, name, text):
        out = subprocess.run(["git", "-C", repo, "show", f"{tree}:{name}"],
                             capture_output=True, text=True, check=False).stdout
        return out == text

    def edit(self, repo, name, text, tool="Edit", use="u1"):
        path = os.path.join(repo, name)
        self.hook("PreToolUse", tool_name=tool, tool_input={"file_path": path}, tool_use_id=use)
        self.write(repo, name, text)
        self.hook("PostToolUse", tool_name=tool, tool_input={"file_path": path}, tool_use_id=use)

    def test_the_second_repository_gets_a_baseline_from_before_the_edit(self):
        self.hook("SessionStart", source="startup")
        self.hook("UserPromptSubmit", prompt="go")
        turn_at = self.events(self.pipes, "turn")[0]["at"]
        time.sleep(1.1)
        self.edit(self.infra, "a.txt", "two\n")
        [session] = self.events(self.infra, "session")
        [turn] = self.events(self.infra, "turn")
        # Taken before the edit, dated when the turn began.
        self.assertTrue(self.tree_has(self.infra, turn["tree"], "a.txt", "one\n"))
        self.assertEqual(turn["at"], turn_at)
        self.assertEqual(session["tree"], turn["tree"])
        self.assertEqual([e["path"] for e in self.events(self.infra, "edit")], ["a.txt"])

    def test_one_baseline_per_turn_and_repository(self):
        self.hook("UserPromptSubmit", prompt="go")
        self.edit(self.infra, "a.txt", "two\n", use="u1")
        self.edit(self.infra, "a.txt", "three\n", use="u2")
        self.assertEqual(len(self.events(self.infra, "turn")), 1)
        # The launch repository's own came from the prompt, not an edit.
        self.edit(self.pipes, "a.txt", "two\n", use="u3")
        self.assertEqual(len(self.events(self.pipes, "turn")), 1)
        # The next prompt: a new one at the first edit.
        self.hook("UserPromptSubmit", prompt="again")
        self.edit(self.infra, "a.txt", "four\n", use="u4")
        turns = self.events(self.infra, "turn")
        self.assertEqual(len(turns), 2)
        self.assertTrue(self.tree_has(self.infra, turns[1]["tree"], "a.txt", "three\n"))

    def test_a_new_file_in_a_new_directory(self):
        self.hook("UserPromptSubmit", prompt="go")
        path = os.path.join(self.infra, "new", "deep", "b.txt")
        self.hook("PreToolUse", tool_name="Write", tool_input={"file_path": path}, tool_use_id="w")
        self.assertEqual(len(self.events(self.infra, "turn")), 1)

    def test_a_shell_command_that_changes_another_repository(self):
        self.hook("UserPromptSubmit", prompt="go")
        self.edit(self.infra, "a.txt", "two\n", use="u1")
        # Started in pipelines, it changes infra.
        self.hook("PreToolUse", tool_name="Bash", tool_input={"command": "x"}, tool_use_id="b1")
        self.write(self.infra, "c.txt", "made by a command\n")
        self.hook("PostToolUse", tool_name="Bash", tool_input={"command": "x"}, tool_use_id="b1")
        edits = [(e["path"], e["tool"]) for e in self.events(self.infra, "edit")]
        self.assertIn(("c.txt", "Bash"), edits)
        self.assertEqual(self.events(self.pipes, "edit"), [])

    def test_a_session_started_outside_any_repository(self):
        self.hook("UserPromptSubmit", cwd=self.dir, prompt="go")
        self.edit(self.infra, "a.txt", "two\n")
        self.assertEqual(len(self.events(self.infra, "turn")), 1)
        self.assertEqual(len(self.events(self.infra, "session")), 1)


if __name__ == "__main__":
    unittest.main()
