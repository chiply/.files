#!/usr/bin/env bash
# Publish this Claude Code session's state on its tmux pane.
#
# herdr and Rex show every agent as working / blocked / done at a glance
# (the OSC 7501 idea).  Inside tmux an escape sequence cannot carry that:
# tmux swallows OSCs it does not know.  A hook can tell tmux directly
# instead, so this script sets pane user options on $TMUX_PANE:
#
#   @agent_state     working | blocked | done | idle
#   @agent_name      claude
#   @agent_state_at  epoch seconds of the last change
#
# Readers: the pane border (~/.tmux/themes/tomorrow-powerline.tmux) and
# tmuxel, which picks changes up through its refresh-client -B
# subscription and marks `done' as `idle' once you open the window.
#
# Wired in ~/.claude/settings.json (see install_claude_hooks.sh):
#   SessionStart                      -> idle
#   UserPromptSubmit, PostToolUse     -> working
#   Notification (permission/elicit)  -> blocked
#   Stop, StopFailure                 -> done
#   SessionEnd                        -> cleared
#
# Outside tmux it does nothing.  It never fails the hook.

set -uo pipefail

[ -n "${TMUX_PANE:-}" ] || exit 0
command -v tmux >/dev/null 2>&1 || exit 0

payload=$(cat)
event=$(jq -r '.hook_event_name // ""' <<<"$payload" 2>/dev/null)

case "$event" in
  SessionStart)                  state=idle ;;
  UserPromptSubmit|PostToolUse)  state=working ;;
  Stop|StopFailure)              state=done ;;
  Notification)
    # idle_prompt fires 60s after a turn ends: still `done', not a question.
    case "$(jq -r '.notification_type // ""' <<<"$payload" 2>/dev/null)" in
      idle_prompt) exit 0 ;;
      *) state=blocked ;;
    esac
    ;;
  SessionEnd)
    tmux set -pu -t "$TMUX_PANE" @agent_state \; \
         set -pu -t "$TMUX_PANE" @agent_name \; \
         set -pu -t "$TMUX_PANE" @agent_state_at >/dev/null 2>&1
    exit 0
    ;;
  *) exit 0 ;;
esac

# PostToolUse fires after every tool; skip the round trip when nothing changes.
if [ "$event" = PostToolUse ] &&
   [ "$(tmux show -pqv -t "$TMUX_PANE" @agent_state 2>/dev/null)" = working ]; then
  exit 0
fi

tmux set -p -t "$TMUX_PANE" @agent_state "$state" \; \
     set -p -t "$TMUX_PANE" @agent_name claude \; \
     set -p -t "$TMUX_PANE" @agent_state_at "$(date +%s)" >/dev/null 2>&1
exit 0
