---
name: tmux-panes
description: Run long-lived or noisy processes (dev servers, watchers, test runs, log tails, REPLs) and helper agents in their own tmux windows or panes so the user can watch them live. Use when the user asks to run something "in a pane", "in a window", "where I can see it", or "so I can see the logs"; when starting anything that keeps running (a server, a watcher) while working inside tmux; or when asked to spin up a sub-agent the user can watch. Prefer this over background shell tasks whenever $TMUX_PANE is set.
---

# tmux-panes

The user runs agents inside tmux and watches them from Emacs, where
every tmux window is its own buffer. Anything you start here is
visible to them in real time, can be scrolled and taken over, and
shows up in their agent sidebar. This makes your work **visible**, and
visibility is the point: when in doubt, put it in a window.

Helper script (absolute path; run it with Bash):

    ~/.claude/skills/tmux-panes/tmux-pane

It only works inside tmux. If it exits with code 3 (`$TMUX_PANE` is
unset), fall back to your usual tools and say so.

## Commands

| Command | What it does |
|---|---|
| `run [--split\|--vsplit] [--name N] [--cwd D] -- 'CMD'` | Open a pane running CMD; prints the pane id |
| `agent [--name N] [--cwd D] [--cmd claude] [--model M] [--effort E] -- 'PROMPT'` | Open a pane running a new agent with PROMPT |
| `wait PANE REGEX [SECS]` | Block until the output matches (default 60s); prints the matching line |
| `wait-agent PANE [SECS]` | Block until a sub-agent finishes (`done`) or needs the user (`blocked`) |
| `capture PANE [LINES]` | Print the last LINES lines of output (default 100) |
| `effort PANE LEVEL` | Set a Claude agent's effort, for its session only |
| `send PANE TEXT` | Type TEXT and press Enter |
| `keys PANE KEY...` | Send raw keys, e.g. `C-c` to stop a server |
| `list [--all]` | The panes you opened (`--all`: the whole session) |
| `kill PANE` | Close a pane you opened (refuses anyone else's) |

PANE is the id that `run`/`agent` printed (`%12`) or the `--name` you
gave it. Exit codes: 0 ok, 1 timeout or not found, 2 usage, 3 not in
tmux, 4 refused.

## What it refuses

`send`, `keys` and `effort` type only into panes you opened, and never
into an agent that is asking the user something: Enter there would
approve it in their name. Exit code 4 means the decision is the user's.
Tell them which window and what it wants; they can let you into a pane
with PREFIX C-y. Do not use `tmux send-keys` instead: a hook blocks it,
and for the same reason. To test something against tmux, use a server of
your own (`tmux -L NAME`).

`capture` and `wait` refuse a pane the user keeps private (exit 4): their
own terminals are, by default. Do not read it some other way; ask them to
paste what you need, or to let you read it.

## How to use it well

- **Always pass `--name`**: a short, specific label (`api-server`,
  `pytest-watch`, `reviewer`). It becomes the window name and pane
  title the user sees in their sidebar.
- **Default to a new window** (no flag). The user sees each window as its own
  Emacs buffer. Use `--split`/`--vsplit` only when they ask to see
  it next to you, because splitting shrinks your own pane.
- **Pass CMD as one quoted string.** It runs in the user's interactive
  shell (their PATH, mise, aliases), and when it ends the pane drops
  to a shell, so output stays on screen and the user can rerun it.
- **Wait on output, never `sleep`.** After starting a server:
  `tmux-pane wait api-server 'Listening on|ready in' 90`. On a timeout,
  `capture` it and look at what went wrong before retrying.
- **Read before you claim.** Use `capture` to check output instead of
  assuming a command succeeded.
- **Tell the user where things are**, e.g. "dev server is running in
  window `api-server`". Leave long-lived things running unless asked to
  stop them; stop with `keys NAME C-c`, and `kill` only panes you opened.
- **Don't duplicate**: run `list` before starting a second copy of
  something you may already have running.

## Sub-agents

`agent` starts a new interactive agent session (Claude Code by default)
in its own window with your prompt. It reports `working`, `blocked` and
`done` to the user's sidebar like any agent.

1. Write a self-contained prompt: the sub-agent has none of your
   context. Name the files, the goal, the constraints and what to report back.
2. `tmux-pane agent --name reviewer -- 'Review the diff in ~/src/app against main for correctness bugs. Do not edit files. End with a numbered list of findings.'`
3. `tmux-pane wait-agent reviewer 900`
   - `done`: `capture reviewer 200` and read its answer from the output.
   - `blocked`: it is waiting for a permission or a question. Tell the
     user which window needs them; do not answer on their behalf.
4. Follow up with `send reviewer 'text'`, then `wait-agent` again.

To lead workers on other models, check their work and escalate, see the
`agent-supervisor` skill.

Start several sub-agents only when the work is genuinely independent, and
tell the user how many windows you opened.
