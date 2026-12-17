#!/usr/bin/env bash
# Link this agent to the Claude session it sent a message to.
#
# `tmux-pane send' publishes such a link itself.  Claude's own
# SendMessage does not go through tmux, so this PostToolUse hook on it
# finds the pane of the session written to and has `tmux-pane' publish
# the same link, in @agent_links: tmuxel's sidebar draws it for 15
# minutes.
#
# Claude Code keeps a file for each running session,
# ~/.claude/sessions/PID.json, with its name and its tmux pane
# ("SESSION:@WINDOW.%PANE").  That is not documented; if it goes, the
# links go and nothing else does.
#
# No link for a subagent or teammate of this session (the tree shows
# those), for a session outside this tmux server, or when two sessions
# have the name.  It never fails the hook.

[ -n "${TMUX_PANE:-}" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
payload=$(cat)

# The name, without the " [ref]" that tells namesakes apart.  Agents
# within this session answer with routing or an agent id.
to=$(jq -r '
  (.tool_response | if type == "string" then (fromjson? // {}) else . end) as $r
  | select(.tool_name == "SendMessage" and (.tool_input.message // "") != ""
           and $r.success == true
           and ($r | has("routing") or has("resumedAgentId") or has("inlineHandback") | not))
  | .tool_input.to // "" | sub(" \\[[0-9a-f]+\\]$"; "")' <<<"$payload" 2>/dev/null)
[ -n "$to" ] || exit 0

# Whether pane $2 of this server is where process $1 runs.
runs_in() {
  local pid=$1 top
  top=$(tmux display -p -t "$2" '#{pane_pid}' 2>/dev/null)
  [ -n "$top" ] || return 1
  while [ "${pid:-0}" -gt 1 ] 2>/dev/null; do
    [ "$pid" = "$top" ] && return 0
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
  done
  return 1
}

# Sessions that are gone leave their files behind, so check each.
found=""
for file in "$HOME"/.claude/sessions/*.json; do
  IFS=$'\t' read -r pid pane < <(jq -r --arg to "$to" '
    select([.name, .sessionId, .messagingSocketPath, "uds:\(.messagingSocketPath)"] | index($to))
    | [.pid, (.tmux // "" | capture("(?<p>%[0-9]+)$").p)] | @tsv' "$file" 2>/dev/null)
  [ -n "${pane:-}" ] && runs_in "$pid" "$pane" || continue
  [ -z "$found" ] || exit 0
  found=$pane
done
[ -n "$found" ] &&
  "$(dirname "$0")/skills/tmux-panes/tmux-pane" linked "$found" >/dev/null 2>&1
exit 0
