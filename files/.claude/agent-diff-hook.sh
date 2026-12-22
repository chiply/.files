#!/usr/bin/env bash
# Log each file a Claude Code agent edits, for Emacs' agent-diff.
#
# agent-diff (in ~/.zetta.d, source/zettapkg/agent-diff) shows a
# repository's live diff.  fswatch tells it that a file changed; this
# log tells it at once that an agent changed it, and which agent: the
# diff labels files with the agents that touched them.
#
# One JSON object per line, appended to
#   ${XDG_STATE_HOME:-~/.local/state}/agent-diff/<root>.jsonl
# where <root> is the repository's real path with each / as !.  Every
# line has "event", "at" (epoch seconds), "session" (the session id),
# "pane" ($TMUX_PANE) and "agent" (@spawned_name or @agent_session,
# may be empty):
#
#   {"event": "edit", "path": "dir/file.el" (from the root), "tool": "Edit"}
#       after Edit, Write, MultiEdit and NotebookEdit (PostToolUse, async);
#       and after Bash, one per file the command changed ("tool": "Bash"):
#       PreToolUse snapshots the tree before the command, synchronously,
#       and PostToolUse compares a snapshot after it.  A file someone
#       else changes while the command runs is put down to the agent
#       too; a command left running in the background is compared when
#       it starts, so its later changes are not.  Such a line also has
#       "start", when the command started: an edit of the same file by
#       another agent since then makes it uncertain whose it was.
#   {"event": "session", "tree": "<id>"}
#       when the session starts in the repository (SessionStart; a
#       resumed session keeps its first one)
#   {"event": "turn", "tree": "<id>"}
#       when you send a prompt (UserPromptSubmit; not a background
#       task's result, which reaches Claude as a prompt too)
#
# An agent can work in more than one repository.  The one it started in
# gets its session and turn lines as above; another gets them just
# before the agent's first change there in the turn (PreToolUse on its
# edits, and on Bash for every repository the session has worked in),
# dated when the turn began.  A shell command is compared in each of
# those repositories, so `cd ../infra && make fmt' is seen too; a
# repository the session has never edited is not watched that way.
#
# A tree is a snapshot of the working tree, untracked files included,
# made through a temporary index: your index is untouched.  agent-diff
# diffs against them to show what changed this turn or this session.
# They are unreferenced objects, which git gc keeps for two weeks.
# SessionStart and UserPromptSubmit run synchronously, so the snapshot
# is taken before the agent edits anything (20-300 ms).
#
# Wired in ~/.claude/settings.json by install_claude_hooks.sh.  It works
# outside tmux too (no pane or agent name then).  It never fails the
# hook.

set -uo pipefail
command -v jq >/dev/null 2>&1 || exit 0

payload=$(cat)
IFS=$'\x1f' read -r event tool file session cwd prompt_kind source use_id < <(
  jq -r '[.hook_event_name // "", .tool_name // "",
          (.tool_input.file_path // .tool_input.notebook_path // ""),
          .session_id // "", .cwd // "",
          (if (.prompt // "" | test("^\\s*<(task-notification|system-reminder)"))
           then "notification" else "" end),
          .source // "", .tool_use_id // ""]
         | map(tostring | gsub("[\u001f\n]"; " ")) | join("\u001f")' <<<"$payload" 2>/dev/null)

case "${event:-}:${tool:-}" in
  PreToolUse:Bash|PostToolUse:Bash)
    dir=${cwd:-$PWD} ;;
  PreToolUse:Edit|PreToolUse:Write|PreToolUse:MultiEdit|PreToolUse:NotebookEdit|\
  PostToolUse:Edit|PostToolUse:Write|PostToolUse:MultiEdit|PostToolUse:NotebookEdit)
    [ -n "${file:-}" ] || exit 0
    case "$file" in /*) ;; *) file="${cwd:-.}/$file" ;; esac
    # Through symlinks (~/.tmux.conf links into ~/.files): the
    # repository is the target's.
    file=$(realpath "$file" 2>/dev/null || printf '%s' "$file")
    dir=$(dirname "$file")
    # Before a Write that makes a directory, it is not there yet.
    while [ ! -d "$dir" ] && [ "$dir" != / ] && [ "$dir" != . ]; do dir=$(dirname "$dir"); done ;;
  SessionStart:*|UserPromptSubmit:*)
    [ "$event" = UserPromptSubmit ] && [ "$prompt_kind" = notification ] && exit 0
    dir=${cwd:-$PWD} ;;
  *) exit 0 ;;
esac

log_dir="${XDG_STATE_HOME:-$HOME/.local/state}/agent-diff"
mkdir -p "$log_dir" 2>/dev/null || exit 0

# What a session has done, across repositories:
#   SESSION.turn    when your last prompt to it was sent (epoch seconds)
#   SESSION.turned  the repositories with a snapshot of that turn
#   SESSION.roots   every repository it has worked in
# An agent can edit more than one repository; the one it started in is
# snapshotted at each prompt, the others just before its first change
# there in the turn (ensure_turn, below).
state_dir="$log_dir/sessions"
mkdir -p "$state_dir" 2>/dev/null || exit 0
sstate="$state_dir/$(printf '%s' "${session:-none}" | tr -c 'A-Za-z0-9_.-' _)"
case "$event" in
  UserPromptSubmit)
    date +%s > "$sstate.turn"
    : > "$sstate.turned" ;;
  SessionStart)
    find "$state_dir" -type f -mtime +30 -delete 2>/dev/null ;;
esac

root=""
if [ -d "$dir" ] && root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null); then
  # Real paths on both sides, so the log's name and the path agree with
  # what Emacs' file-truename gives.
  root=$(cd "$root" && pwd -P) || root=""
fi
# A shell command can change repositories other than the one it starts
# in (below).
[ -n "$root" ] || [ "$tool" = Bash ] || exit 0

pane=${TMUX_PANE:-}
agent=""
if [ -n "$pane" ] && command -v tmux >/dev/null 2>&1; then
  agent=$(tmux show -pqv -t "$pane" @spawned_name 2>/dev/null)
  [ -n "$agent" ] || agent=$(tmux show -pqv -t "$pane" @agent_session 2>/dev/null)
fi

log_of() { printf '%s/%s.jsonl' "$log_dir" "$(printf '%s' "$1" | tr / '!')"; }
log=""
[ -n "$root" ] && log=$(log_of "$root")

# snapshot: print the tree of the working tree of $root, untracked files
# included.
snapshot() {
  local tmp gd tree
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/agent-diff.XXXXXX") || return 1
  gd=$(git -C "$root" rev-parse --absolute-git-dir) || { rm -rf "$tmp"; return 1; }
  [ -f "$gd/index" ] && cp "$gd/index" "$tmp/index"
  tree=$(cd "$root" && GIT_INDEX_FILE="$tmp/index" git add -A >/dev/null 2>&1 &&
         GIT_INDEX_FILE="$tmp/index" git write-tree 2>/dev/null)
  rm -rf "$tmp"
  [ -n "$tree" ] && printf '%s\n' "$tree"
}

# The log is appended to by hooks running at once, and trimmed (below):
# both hold this lock, a directory, so no line is lost to a trim.  One
# left behind by a killed hook is broken after about two seconds.
lock() {
  local tries=0
  until mkdir "$log.lock" 2>/dev/null; do
    tries=$((tries + 1))
    if [ "$tries" -gt 200 ]; then rm -rf "$log.lock"; tries=0; fi
    sleep 0.01
  done
}
unlock() { rmdir "$log.lock" 2>/dev/null; }

# line EVENT [PATH TOOL TREE START AT]: append a line to $log.  AT, when
# given, stands for now.
line() {
  local json
  json=$(jq -cn --arg event "$1" --argjson at "${6:-$(date +%s)}" --arg session "${session:-}" \
     --arg pane "$pane" --arg agent "$agent" --arg path "${2:-}" --arg tool "${3:-}" \
     --arg tree "${4:-}" --arg start "${5:-}" \
     '{event: $event, session: $session, at: $at, pane: $pane, agent: $agent}
      + (if $path == "" then {} else {path: $path, tool: $tool} end)
      + (if $start == "" then {} else {start: ($start | tonumber)} end)
      + (if $tree == "" then {} else {tree: $tree} end)' 2>/dev/null) || return 0
  lock
  printf '%s\n' "$json" >> "$log" 2>/dev/null
  unlock
}

remember_root() {
  grep -qxF "$root" "$1" 2>/dev/null || printf '%s\n' "$root" >> "$1"
}

turned() { grep -qxF "$root" "$sstate.turned" 2>/dev/null; }

# ensure_turn TREE: give $root this turn's baseline, TREE, unless it has
# one: TREE is taken before the agent's first change there in the turn.
# Dated when the turn began, so the turn's edits there count from then.
# A repository the session never worked in also gets its session line.
ensure_turn() {
  local at
  [ -n "${session:-}" ] && [ -n "$root" ] || return 0
  turned && return 0
  grep -qF "\"event\":\"session\",\"session\":\"$session\"" "$log" 2>/dev/null ||
    line session "" "" "$1"
  at=$(cat "$sstate.turn" 2>/dev/null)
  [[ $at =~ ^[0-9]+$ ]] || at=""
  line turn "" "" "$1" "" "$at"
  remember_root "$sstate.turned"
  remember_root "$sstate.roots"
}

# Where the snapshots taken before a Bash command wait for its result.
pending_dir="$log_dir/pending"
pending="$pending_dir/$(printf '%s' "${session:-none}-${use_id:-none}" | tr -c 'A-Za-z0-9_.-' _)"

case "$event:$tool" in
  PreToolUse:Bash)
    mkdir -p "$pending_dir" 2>/dev/null || exit 0
    # Forget snapshots whose command never reported back.
    find "$pending_dir" -type f -mmin +1440 -delete 2>/dev/null
    : > "$pending"
    started=$(date +%s)
    # Every repository the session has worked in, not only this one: a
    # command can `cd ../other' and change it.
    roots=$( { [ -n "$root" ] && printf '%s\n' "$root"; cat "$sstate.roots" 2>/dev/null; } |
             awk 'NF && !seen[$0]++')
    while IFS= read -r root; do
      [ -n "$root" ] && [ -d "$root" ] || continue
      log=$(log_of "$root")
      tree=$(snapshot) || continue
      ensure_turn "$tree"
      printf '%s\t%s\t%s\n' "$tree" "$root" "$started" >> "$pending"
    done <<<"$roots"
    exit 0 ;;
  PostToolUse:Bash)
    [ -f "$pending" ] || exit 0
    while IFS=$'\t' read -r before root started; do
      [ -n "$root" ] && [ -d "$root" ] || continue
      log=$(log_of "$root")
      after=$(snapshot) || continue
      [ "$before" = "$after" ] && continue
      git -C "$root" -c core.quotepath=off diff-tree -r --name-only --no-renames "$before" "$after" \
          2>/dev/null |
        while IFS= read -r path; do line edit "$path" Bash "" "${started:-}"; done
    done < "$pending"
    rm -f "$pending"
    [ -n "$log" ] || exit 0 ;;
  PreToolUse:*)
    turned || { tree=$(snapshot) && ensure_turn "$tree"; } ;;
  PostToolUse:*)
    real_dir=$(cd "$dir" && pwd -P) || exit 0
    rel="${real_dir#"$root"}/$(basename "$file")"
    remember_root "$sstate.roots"
    line edit "${rel#/}" "$tool" ;;
  SessionStart:*)
    remember_root "$sstate.roots"
    # A resumed session keeps the snapshot of its start.
    if [ -n "${session:-}" ] && [ "$source" != startup ] &&
       grep -qF "\"event\":\"session\",\"session\":\"$session\"" "$log" 2>/dev/null; then
      exit 0
    fi
    tree=$(snapshot) && line session "" "" "$tree" ;;
  UserPromptSubmit:*)
    remember_root "$sstate.roots"
    remember_root "$sstate.turned"
    tree=$(snapshot) && line turn "" "" "$tree" ;;
esac

# Keep the log short: the last 2000 lines, and every session and turn
# line of the last 30 days, which are the baselines (and what tells a
# resumed session it has one).  The trimmed log is a new file: Emacs
# sees its inode change and reads it again from the start.
if [ -f "$log" ] && [ "$(wc -l < "$log")" -gt 5000 ]; then
  lock
  total=$(wc -l < "$log")
  awk -v from=$((total - 2000)) -v cutoff=$(( $(date +%s) - 30 * 86400 )) '
    NR > from { print; next }
    /"event":"(session|turn)"/ && match($0, /"at":[0-9]+/) {
      if (substr($0, RSTART + 5, RLENGTH - 5) + 0 >= cutoff) print
    }' "$log" > "$log.tmp" 2>/dev/null && mv "$log.tmp" "$log"
  unlock
fi
exit 0
