# Agents in tmux

How coding agents run, show up and work together in this setup: what
feeds the dashboard, the two skills that let one agent drive another, and
what stops an agent from answering for you. For tmux itself see
[TMUX.md](TMUX.md). `PREFIX` is `C-,`.

## The idea

tmux is the shared store. Every agent runs in a pane, hooks write its
state onto the pane as tmux user options, and everything else only reads
them: the status bar, [tmuxel](https://github.com/chiply/tmuxel)'s sidebar
in Emacs, and other agents. No program owns the state, so any part can be
replaced, and any harness that sets the same options joins in.

```
agent ── hooks, status line ──▶ pane options ──▶ status bar, PREFIX a
                                (@agent_…)   ──▶ tmuxel sidebar
                                             ──▶ tmux-pane (other agents)
```

| option | holds | set by |
|---|---|---|
| `@agent_state`, `@agent_state_at` | `working`, `blocked`, `done` or `idle`, and since when | `claude-agent-state.sh` |
| `@agent_tasks` | a log of subagents and background commands | `claude-agent-state.sh` |
| `@agent_model`, `@agent_effort`, `@agent_cost`, `@agent_ctx`, `@agent_session` | model, effort, dollars, context, session name | `statusline-command.sh` |
| `@spawned_by`, `@spawned_name`, `@spawned_kind` | which agent opened the pane, and as what | `tmux-pane` |
| `@agent_links` | who this agent waits for or wrote to, and until when | `tmux-pane`, `claude-agent-link.sh` |
| `@agent_control` | `on`: you let agents type into this pane | you, `PREFIX C-y` |
| `@companion_of`, `@companion_name` | a terminal of yours beside an agent: which agent, and its name | tmuxel (`tmuxel-companion`) |
| `@agent_private` | `on`: agents may not read this pane (your terminals start so) | tmuxel, you |

tmuxel's README, "What feeds the agents section", has the full format.

## Who is connected to whom

tmuxel's sidebar nests an agent under the one that started it. Other
links are lines to the right of the agents, and take no room when there
are none:

| line | means | from |
|---|---|---|
| heavy, with an arrow | waits for that agent, right now | `tmux-pane wait-agent` |
| thin, with an arrow | sent it a message in the last 15 minutes; not drawn between an agent and one it started | `tmux-pane send`, and Claude's own `SendMessage` through `claude-agent-link.sh` |
| faint, no arrow | both edited the same file in the last hour: they may clash | the log of `agent-diff-hook.sh` |

Settings: `tmuxel-sidebar-links` (how many lines side by side, nil for
none) in `modules/term/tmuxel.el` of `.zetta.d`, and
`zetta-agent-diff-shared-seconds` in its `modules/tools/agent-diff.el`.
When two agents run shell commands at the same time the hook cannot tell
whose change it was, so such a file is not counted.

## Keys

| key | action |
|---|---|
| `PREFIX a` | go to the agent that wants you most: blocked, then done |
| `PREFIX A` | agent rows in the status bar, on or off |
| `PREFIX C-y` | let agents type into this pane, or stop letting them |

## Skill: `tmux-panes`

For anything you want to watch: servers, test runs, logs, a helper agent.
Ask for it "in a pane" or "where I can see it". It is a script,
`tmux-pane`, that agents run and you can run too, from inside tmux:

```sh
P=~/.claude/skills/tmux-panes/tmux-pane
$P run --name api -- 'npm run dev'
$P wait api 'listening on' 90
$P agent --name reviewer --model sonnet --effort high -- 'Review the diff against main.'
$P wait-agent reviewer 900      # prints done, idle or blocked
$P capture reviewer 200
$P send reviewer 'Now check the tests.'
$P effort reviewer xhigh        # this session only
$P list                         # state, model, effort, context, cost
$P kill reviewer
```

`$P --help` lists everything. Exit code 4 means refused: your decision.

## Skill: `agent-supervisor`

One agent leads, others do the work in windows you can see. Ask for it in
words, such as:

- "Supervise a Sonnet worker on this refactor."
- "Delegate the test fixes, and escalate if it gets stuck."
- "Have one agent write it and another review it."

The lead writes a brief, starts a worker on the cheapest model likely to
manage, waits, and checks the result itself. When the worker struggles it
goes up one step at a time:

1. one precise correction;
2. more effort, same session;
3. the lead takes the task back, or starts a stronger agent from a fresh
   ten-line brief, not from the worker's transcript.

At most three workers at once, no workers of workers, and it stops after
two escalations. Codex works with `--cmd codex`, in principle: that part
is written but has not been tried, nor has a long supervised task.

### Why it works this way

- **Raise effort before changing model.** Each model has its own prompt
  cache, so switching re-reads the whole conversation. On current models
  (Opus, Sonnet and Haiku 5.5, Fable 5.1 and later, with a subscription or
  an API key) changing effort keeps it.
  ([prompt caching](https://code.claude.com/docs/en/prompt-caching.md))
- **Never `/model X` or `/effort X` in a worker.** Both also save
  themselves as *your* default for new sessions (checked 2026-12-15,
  Claude Code 2.1.348). `--model` and `--effort` at the start do not, nor
  does `s` in the effort slider, which is what `tmux-pane effort` presses.
- **A fresh brief, not the transcript.** A stronger model that carries on
  from a weaker one's transcript recovers less than half the quality gap,
  at a large extra cost.
  ([The Handoff Tax](https://arxiv.org/abs/2608.24358), abstract only)
- **Lead and worker in separate sessions** each keep their own cache.
- **Alternative inside Claude Code:** the experimental
  [advisor](https://code.claude.com/docs/en/advisor.md) consults a
  stronger model in mid-task without touching the main model's cache.

## The guard

An agent that can type into any pane can also approve another agent's
permission prompt. State alone does not prevent it: the pane goes on
saying `working` for about 5 seconds after a prompt appears, and Enter in
that time means "Yes". So:

| rule | enforced by |
|---|---|
| Type only into panes the agent opened, or you allowed (`PREFIX C-y`) | `tmux-pane` |
| Never type into an agent showing a permission, a question or a folder-trust dialog; leaving it (`Escape`, `C-c`) is fine | `tmux-pane`, which reads the screen |
| No `/model`, `/effort`, `/config` or `/permissions` sent to an agent | `tmux-pane` |
| No agent started without permission checks | `tmux-pane` |
| Agents started by agents start no more | `tmux-pane` |
| No `tmux send-keys`, `paste-buffer` or `pipe-pane -I` directly, and no granting itself the consent above | `claude-tmux-guard.sh`, a hook |
| No reading a pane you keep private (`@agent_private on`) | `tmux-pane` (`capture`, `wait`), the hook (`capture-pane`, `pipe-pane`) |
| A private pane's text is not saved | `tmux-recover` |

The hook holds with permissions bypassed too. It leaves alone
`send-keys -X` (copy mode) and tmux servers named with `-L` or `-S`, so
tests can use one of their own.

To let agents start others without permission checks, set it yourself:
`tmux set -g @agent_bypass on`.

**It is a guard rail, not a sandbox.** A script that calls tmux itself, or
Emacs, gets past the hook, and other harnesses do not run it.  A private
pane is kept from agents reading it by mistake: anything running as you
can still read it. A dialog
worded in a way `dialog_open` does not know goes unseen.

### When something is refused and should not be

- *"you did not open %12"*: press `PREFIX C-y` in that pane.
- *"is asking the user something"*: answer it in its window. If there is
  no dialog, its last lines look like one; see `dialog_open` in `tmux-pane`.
- The hook blocks a harmless command: see the patterns in
  `claude-tmux-guard.sh`, and add the case to the tests.

## Files

| file | what |
|---|---|
| `files/.claude/skills/tmux-panes/` | the skill and `tmux-pane` |
| `files/.claude/skills/agent-supervisor/` | the skill, instructions only |
| `files/.claude/claude-tmux-guard.sh` | the hook behind the guard |
| `files/.claude/claude-agent-link.sh` | the hook that links an agent to the session it sent a message to |
| `files/.claude/claude-agent-state.sh` | publishes state and tasks; watches for an interrupt, which runs no hook |
| `files/.claude/statusline-command.sh` | publishes model, effort, cost, context |
| `install_claude_hooks.sh` | wires the hooks into `~/.claude/settings.json`; safe to run again |
| `files/.tmux/scripts/agent-next`, `agent-rows` | `PREFIX a`, and the agent rows |
| `tests/test_tmux_guard.py`, `tests/test_agent_link.py`, `tests/test_agent_state.py` | `python3 -m unittest tests/test_tmux_guard.py tests/test_agent_link.py tests/test_agent_state.py` |

On a new machine `main.py` links the files and `install_claude_hooks.sh`
wires the hooks. The Emacs side, the sidebar and the live diff beside an
agent, is in [`.zetta.d`](https://github.com/chiply/.zetta.d):
`modules/term/tmuxel.el` and `modules/tools/agent-diff.el`.

Agents on another machine are not supported; what that would take is in
tmuxel's `DESIGN.org`, "Remote tmux".

## If tmux goes down

`tmux-recover` brings back the sessions, windows and panes, and every agent
in its own pane with its conversation (`claude --resume ID` and the flags it
was started with), from a plain shell:

    tmux-recover --dry-run    what would come back
    tmux-recover              that, after asking
    tmux-recover list         the saves; --from N restores an older one

It saves every minute (a loop in `.tmux.conf`) and when an agent starts or
ends (`claude-agent-state.sh`), per tmux server, so a fresh server never
overwrites the one that died. Agents you quit stay closed; those that died
with tmux come back. Nothing is sent to them, and only when you run it.
Sessions with a tmuxinator project and no agents (`emacs`, `fun`) are
started through tmuxinator. Background commands, subagents and a turn under
way do not come back.

Tests: `tests/test_tmux_recover.py`, on tmux servers of their own (`-L`).

