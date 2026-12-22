#!/usr/bin/env bash
#
# Wire the Claude Code notification hooks into ~/.claude/settings.json.
#
# The script itself (files/.claude/claude-notify.sh) is symlinked by main.py
# like any other dotfile, but the settings entry that *invokes* it cannot be:
# settings.json also carries machine- and account-specific keys (env, model,
# effortLevel, enabledPlugins, extraKnownMarketplaces, theme), so the file is
# deliberately untracked.  This merges in just the two hook entries and leaves
# every other key untouched.
#
# Idempotent: re-running replaces the claude-notify entries rather than
# stacking duplicates, so it is safe to call from bootstrap.sh every time.

set -euo pipefail

SETTINGS="$HOME/.claude/settings.json"
# Resolved now rather than left as a literal $HOME, so the value in the JSON
# never depends on how Claude Code chooses to invoke the command.
SCRIPT="$HOME/.claude/claude-notify.sh"
STATE_SCRIPT="$HOME/.claude/claude-agent-state.sh"
DIFF_SCRIPT="$HOME/.claude/agent-diff-hook.sh"
GUARD_SCRIPT="$HOME/.claude/claude-tmux-guard.sh"
LINK_SCRIPT="$HOME/.claude/claude-agent-link.sh"
CHECK_SCRIPT="$HOME/.claude/claude-check-edit.py"

command -v jq >/dev/null || { echo "install_claude_hooks: jq not found" >&2; exit 1; }

mkdir -p "$(dirname "$SETTINGS")"
[[ -f "$SETTINGS" ]] || printf '{}\n' > "$SETTINGS"

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

jq --arg cmd "$SCRIPT" --arg state "$STATE_SCRIPT" --arg diff "$DIFF_SCRIPT" \
   --arg guard "$GUARD_SCRIPT" --arg link "$LINK_SCRIPT" --arg check "$CHECK_SCRIPT" '
  # Drop any previous entries of ours, then drop hook groups left empty,
  # so re-running is a replace rather than an append.
  def without_notify:
    (. // [])
    | map(.hooks |= map(select((.command // "")
                               | test("claude-(notify|agent-state|tmux-guard|agent-link)\\.sh|agent-diff-hook\\.sh|claude-check-edit\\.py") | not)))
    | map(select((.hooks | length) > 0));
  # claude-agent-state.sh publishes working/blocked/done on the tmux pane,
  # and logs subagents and background commands.
  # Synchronous: one tmux call, and async runs could land out of order.
  def with_state: . + [{ hooks: [{ type: "command", command: $state }] }];

  .hooks //= {}
  # UserPromptSubmit stamps the turn start time; Stop reads it and notifies.
  # Stop is async so a slow notification never delays the turn ending.
  | .hooks.UserPromptSubmit =
      (.hooks.UserPromptSubmit | without_notify)
      + [{ hooks: [{ type: "command", command: $cmd }] }]
  | .hooks.Stop =
      (.hooks.Stop | without_notify)
      + [{ hooks: [{ type: "command", command: $cmd, async: true }] }]
  | .hooks.UserPromptSubmit |= with_state
  | .hooks.Stop |= with_state
  # SubagentStart/SubagentStop only feed its task log (subagents and
  # background commands, read by the tmuxel sidebar).
  | reduce ("SessionStart", "SessionEnd", "PostToolUse", "Notification",
            "StopFailure", "SubagentStart", "SubagentStop") as $e
      (.; .hooks[$e] = ((.hooks[$e] | without_notify) | with_state))
  # Notification: a "needs you" banner (a permission, a question) where
  # tmux swallows the banner of Claude Code itself.  Async, as Stop.
  | .hooks.Notification += [{ hooks: [{ type: "command", command: $cmd, async: true }] }]
  # agent-diff-hook.sh logs each file an agent edits, for the Emacs
  # agent-diff; async, so it never slows the agent down.
  # After Bash too: the files a shell command changed, found against a
  # snapshot taken before it (PreToolUse, synchronous: it must finish
  # before the command starts, 20-90 ms, up to ~300 ms in big trees).
  | .hooks.PostToolUse += [{ matcher: "Edit|Write|MultiEdit|NotebookEdit|Bash",
                             hooks: [{ type: "command", command: $diff, async: true }] }]
  # Lints the lines an agent just wrote and hands it what is wrong there
  # (exit 2).  Synchronous: its answer has to reach the agent.
  | .hooks.PostToolUse += [{ matcher: "Edit|Write|MultiEdit",
                             hooks: [{ type: "command", command: $check, timeout: 30 }] }]
  # Links this agent to the session it sent a message to, for the sidebar.
  | .hooks.PostToolUse += [{ matcher: "SendMessage",
                             hooks: [{ type: "command", command: $link, async: true }] }]
  | .hooks.PreToolUse = ((.hooks.PreToolUse | without_notify)
                         # Before a shell command, and before an edit in a repository
                         # with no snapshot of this turn yet.
                         + [{ matcher: "Bash|Edit|Write|MultiEdit|NotebookEdit",
                              hooks: [{ type: "command", command: $diff }] }]
                         # Keeps one agent from typing into the pane of another.
                         + [{ matcher: "Bash", hooks: [{ type: "command", command: $guard }] }])
  # It also snapshots the working tree when a session starts and when
  # you send a prompt, synchronously: before the agent edits anything.
  | .hooks.SessionStart += [{ hooks: [{ type: "command", command: $diff }] }]
  | .hooks.UserPromptSubmit += [{ hooks: [{ type: "command", command: $diff }] }]
' "$SETTINGS" > "$tmp"

# Only overwrite once jq has produced valid JSON.
jq -e . "$tmp" >/dev/null
cat "$tmp" > "$SETTINGS"

echo "install_claude_hooks: wired $SCRIPT, $STATE_SCRIPT, $DIFF_SCRIPT, $GUARD_SCRIPT, $LINK_SCRIPT and $CHECK_SCRIPT into $SETTINGS"
