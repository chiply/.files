#!/usr/bin/env bash
# Route Claude Code hook events to the Emacs `alert' stack (see
# ~/.zetta.d/modules/tools/alert.el), falling back to osascript when no
# daemon is reachable.  Reads the hook payload as JSON on stdin.
#
# Wired up in ~/.claude/settings.json (install_claude_hooks.sh):
#   UserPromptSubmit -> stamps the turn's start, and who started it
#   Stop             -> "done" banner; $MIN_SECONDS gates it (0 = every turn)
#   Notification     -> "needs you" banner, for a permission or a question
#
# No "done" banner
#   - for a turn another agent started (`tmux-pane send' stamps
#     @spawned_sent_at on the pane just before it types): the agent that
#     sent it reads the answer;
#   - in a pane another agent started (@spawned_by): its supervisor
#     reports to you;
#   - for a pane you are looking at (~/.tmux/scripts/pane-in-view).
# Emacs gathers "done" banners that come within seconds of each other
# into one (`zetta-notify-gathered').
#
# "Needs you" goes out only inside tmux: there tmux swallows Claude Code's
# own banner (allow-passthrough is off); outside it, that one shows and
# ours would double it.  Not for the idle reminder ("waiting for your
# input"), which repeats the "done" banner a minute later.
set -uo pipefail

# 0 means every completed turn gets a banner.  Raise it (or export
# CLAUDE_NOTIFY_MIN_SECONDS) to go back to only hearing about slow ones.
MIN_SECONDS=${CLAUDE_NOTIFY_MIN_SECONDS:-0}
# A turn that starts this soon after an agent's send is that agent's.
RELAY_SECONDS=20
STATE_DIR="${TMPDIR:-/tmp}/claude-notify"
EC=${EMACSCLIENT_LIVE:-$HOME/.local/bin/emacsclient-live}
IN_VIEW=${PANE_IN_VIEW:-$HOME/.tmux/scripts/pane-in-view}
mkdir -p "$STATE_DIR"

payload=$(cat)
event=$(jq -r '.hook_event_name // ""' <<<"$payload")
session=$(jq -r '.session_id // "unknown"' <<<"$payload")
cwd=$(jq -r '.cwd // ""' <<<"$payload")
project=$(basename "${cwd:-$PWD}")
stamp="$STATE_DIR/${session}.start"
pane=${TMUX_PANE:-}

# Quote for elisp.  jq's JSON string escaping is a subset of elisp's, so the
# result drops straight into an `emacsclient --eval' form.
esc() { printf '%s' "${1-}" | jq -Rs .; }
# Trim to one line, cap the length so the notification banner stays readable.
oneline() { printf '%s' "${1-}" | tr '\n' ' ' | cut -c1-140; }
human() {
  local s=${1:-0}
  if (( s < 60 )); then printf '%ds' "$s"
  else printf '%dm %ds' $(( s / 60 )) $(( s % 60 )); fi
}
opt() { [ -n "$pane" ] && tmux show -pqv -t "$pane" "$1" 2>/dev/null; }
in_view() { [ -n "$pane" ] && [ -x "$IN_VIEW" ] && "$IN_VIEW" "$pane"; }

# Who: the agent's name in tmux, then the session's name, then the project.
who=$(opt @spawned_name)
[ -n "$who" ] || who=$(opt @agent_session)
title="${who:+$who · }$project"

notify() {                      # notify TITLE MESSAGE [gathered|high]
  local title=$1 message=$2 how=${3:-} form
  case $how in
    gathered) form="(if (fboundp 'zetta-notify-gathered) (zetta-notify-gathered \"Claude Code\" $(esc "$message") $(esc "$title")) (zetta-notify $(esc "$message") $(esc "$title")))" ;;
    high) form="(zetta-notify $(esc "$message") $(esc "$title") 'high)" ;;
    *) form="(zetta-notify $(esc "$message") $(esc "$title"))" ;;
  esac
  [ -x "$EC" ] && "$EC" --eval "$form" >/dev/null 2>&1 && return 0
  osascript -e "display notification $(esc "$message") with title $(esc "$title") sound name \"Frog\"" \
    >/dev/null 2>&1
}

case "$event" in
  UserPromptSubmit)
    now=$(date +%s) relayed=0
    sent=$(opt @spawned_sent_at)
    [[ $sent =~ ^[0-9]+$ ]] && (( now - sent <= RELAY_SECONDS && sent <= now )) && relayed=1
    printf '%s %s\n' "$now" "$relayed" > "$stamp"
    ;;
  Stop|StopFailure)
    read -r started relayed 2>/dev/null < "$stamp" || started=0
    rm -f "$stamp"
    [[ "$started" =~ ^[0-9]+$ ]] && (( started > 0 )) || exit 0
    elapsed=$(( $(date +%s) - started ))
    (( elapsed >= MIN_SECONDS )) || exit 0
    if [[ "$event" == StopFailure ]]; then
      # A failure is worth hearing about whoever started the turn.
      in_view && exit 0
      notify "$title" "failed after $(human "$elapsed")" high
      exit 0
    fi
    [ "${relayed:-0}" = 1 ] && exit 0
    [ -n "$(opt @spawned_by)" ] && exit 0
    in_view && exit 0
    summary=$(oneline "$(jq -r '.last_assistant_message // ""' <<<"$payload")")
    notify "$title" "done in $(human "$elapsed")${summary:+ — $summary}" gathered
    ;;
  Notification)
    [ -n "${TMUX:-}" ] || exit 0
    kind=$(jq -r '.notification_type // ""' <<<"$payload")
    body=$(oneline "$(jq -r '.message // ""' <<<"$payload")")
    case $kind in
      idle_prompt|auth_success) exit 0 ;;
    esac
    case $body in
      *"waiting for your input"*|*"login successful"*) exit 0 ;;
    esac
    in_view && exit 0
    notify "$title" "${body:-$kind}" high
    ;;
esac
exit 0
