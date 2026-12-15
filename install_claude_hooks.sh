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

command -v jq >/dev/null || { echo "install_claude_hooks: jq not found" >&2; exit 1; }

mkdir -p "$(dirname "$SETTINGS")"
[[ -f "$SETTINGS" ]] || printf '{}\n' > "$SETTINGS"

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

jq --arg cmd "$SCRIPT" --arg state "$STATE_SCRIPT" '
  # Drop any previous entries of ours, then drop hook groups left empty,
  # so re-running is a replace rather than an append.
  def without_notify:
    (. // [])
    | map(.hooks |= map(select((.command // "")
                               | test("claude-(notify|agent-state)\\.sh") | not)))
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
' "$SETTINGS" > "$tmp"

# Only overwrite once jq has produced valid JSON.
jq -e . "$tmp" >/dev/null
cat "$tmp" > "$SETTINGS"

echo "install_claude_hooks: wired $SCRIPT and $STATE_SCRIPT into $SETTINGS"
