#!/usr/bin/env python3
"""Lint what an agent just edited, and tell it what is wrong there.

A Claude Code PostToolUse hook for Edit, Write and MultiEdit.  It runs
the linter for the file's language and keeps only the problems on the
lines the edit wrote (a few lines either side), so a file's old problems
do not send the agent off fixing what it was not asked to.  Problems go
back to the agent on stderr with exit code 2; none, or no linter for the
language, is exit 0.  Type errors anywhere are the language server
plugins' work (pyright-lsp, typescript-lsp, bash-lsp), not this.

  Python         ruff check (the project's .venv ruff first, then PATH)
  JS/TS          eslint, only where the project configures it
  sh/bash        shellcheck
  Emacs Lisp     unbalanced parentheses (check-parens)

CLAUDE_CHECK_EDIT=0 turns it off.
"""

import json
import os
import re
import shutil
import subprocess
import sys

CONTEXT = 2       # lines either side of what the edit wrote
MAX_LINES = 30    # problems shown at most
TIMEOUT = 20      # seconds a linter gets


def project_root(path):
    """Return the git root above PATH, or its directory."""
    d = os.path.dirname(path)
    try:
        out = subprocess.run(["git", "-C", d, "rev-parse", "--show-toplevel"],
                             capture_output=True, text=True, timeout=5, check=False)
        if out.returncode == 0 and out.stdout.strip():
            return out.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        pass
    return d


def tool(root, name, local_dirs):
    """Return NAME from the project's LOCAL_DIRS under ROOT, else from PATH."""
    for sub in local_dirs:
        candidate = os.path.join(root, sub, name)
        if os.access(candidate, os.X_OK):
            return candidate
    return shutil.which(name)


def run(cmd, cwd):
    """Return the output of CMD, run in CWD; nothing if it cannot run."""
    try:
        out = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=TIMEOUT, check=False)
        return out.stdout + out.stderr
    except (OSError, subprocess.SubprocessError):
        return ""


def changed_lines(path, tool_name, tool_input):
    """Return the set of line numbers the edit wrote, or None for all of them."""
    if tool_name == "Write":
        return None
    news = ([e.get("new_string", "") for e in tool_input.get("edits", [])]
            if tool_name == "MultiEdit" else [tool_input.get("new_string", "")])
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:
        return set()
    lines = set()
    for new in news:
        if not new:
            continue
        start = 0
        while True:
            at = text.find(new, start)
            if at < 0:
                break
            first = text.count("\n", 0, at) + 1
            last = first + new.count("\n")
            lines.update(range(max(1, first - CONTEXT), last + CONTEXT + 1))
            start = at + max(1, len(new))
    return lines


def shell_file(path):
    """Return non-nil when PATH is an sh or bash script, not zsh."""
    if path.endswith((".sh", ".bash")):
        return True
    if "." in os.path.basename(path):
        return False
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            first = f.readline()
    except OSError:
        return False
    return first.startswith("#!") and re.search(r"\b(ba)?sh\b", first) is not None


ESLINT_CONFIGS = ("eslint.config.js", "eslint.config.mjs", "eslint.config.cjs",
                  "eslint.config.ts", ".eslintrc", ".eslintrc.js", ".eslintrc.cjs",
                  ".eslintrc.json", ".eslintrc.yml", ".eslintrc.yaml")


def problems(path):
    """Return (LINE, TEXT) for each problem a linter finds in PATH."""
    root = project_root(path)
    found = []
    pattern = re.compile(r"^(?:.*?):(\d+):(?:\d+:)?\s*(.*)$")

    def parse(output):
        for line in output.splitlines():
            m = pattern.match(line)
            if m:
                found.append((int(m.group(1)), m.group(2)))

    if path.endswith((".py", ".pyi")):
        ruff = tool(root, "ruff", [".venv/bin", "venv/bin"])
        if ruff:
            parse(run([ruff, "check", "--no-fix", "--output-format", "concise", path], root))
    elif path.endswith((".js", ".jsx", ".mjs", ".cjs", ".ts", ".tsx", ".mts", ".cts")):
        if any(os.path.exists(os.path.join(root, c)) for c in ESLINT_CONFIGS):
            eslint = tool(root, "eslint", ["node_modules/.bin"])
            if eslint:
                parse(run([eslint, "--format", "unix", path], root))
    elif path.endswith(".el"):
        emacs = shutil.which("emacs")
        if emacs:
            form = ("(with-temp-buffer (insert-file-contents (car command-line-args-left))"
                    " (emacs-lisp-mode)"
                    " (condition-case err (check-parens)"
                    "  (error (princ (format \"x:%d: unbalanced parentheses\\n\""
                    "   (line-number-at-pos (or (nth 2 err) (point))))))))")
            parse(run([emacs, "-Q", "--batch", "--eval", form, path], root))
    elif shell_file(path):
        shellcheck = shutil.which("shellcheck")
        if shellcheck:
            parse(run([shellcheck, "--format", "gcc", path], root))
    return found


def main():
    if os.environ.get("CLAUDE_CHECK_EDIT") == "0":
        return 0
    try:
        event = json.load(sys.stdin)
    except ValueError:
        return 0
    tool_name = event.get("tool_name", "")
    tool_input = event.get("tool_input") or {}
    path = tool_input.get("file_path") or ""
    if tool_name not in ("Edit", "Write", "MultiEdit") or not os.path.isfile(path):
        return 0
    lines = changed_lines(path, tool_name, tool_input)
    if lines is not None and not lines:
        return 0
    mine = [(n, text) for n, text in problems(path)
            if lines is None or n in lines or "unbalanced parentheses" in text]
    if not mine:
        return 0
    shown = mine[:MAX_LINES]
    print(f"Lint found {len(mine)} problem(s) in the lines you just wrote in {path}:",
          file=sys.stderr)
    for n, text in shown:
        print(f"  line {n}: {text}", file=sys.stderr)
    if len(mine) > len(shown):
        print(f"  ... and {len(mine) - len(shown)} more", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
