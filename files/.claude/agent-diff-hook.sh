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
  PostToolUse:Edit|PostToolUse:Write|PostToolUse:MultiEdit|PostToolUse:NotebookEdit)
    [ -n "${file:-}" ] || exit 0
    case "$file" in /*) ;; *) file="${cwd:-.}/$file" ;; esac
    # Through symlinks (~/.tmux.conf links into ~/.files): the
    # repository is the target's.
    file=$(realpath "$file" 2>/dev/null || printf '%s' "$file")
    dir=$(dirname "$file") ;;
  SessionStart:*|UserPromptSubmit:*)
    [ "$event" = UserPromptSubmit ] && [ "$prompt_kind" = notification ] && exit 0
    dir=${cwd:-$PWD} ;;
  *) exit 0 ;;
esac

root=""
if [ -d "$dir" ] && root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null); then
  # Real paths on both sides, so the log's name and the path agree with
  # what Emacs' file-truename gives.
  root=$(cd "$root" && pwd -P) || root=""
fi
# After Bash the repository is the one the command started in (below).
[ -n "$root" ] || [ "$event:$tool" = PostToolUse:Bash ] || exit 0

pane=${TMUX_PANE:-}
agent=""
if [ -n "$pane" ] && command -v tmux >/dev/null 2>&1; then
  agent=$(tmux show -pqv -t "$pane" @spawned_name 2>/dev/null)
  [ -n "$agent" ] || agent=$(tmux show -pqv -t "$pane" @agent_session 2>/dev/null)
fi

log_dir="${XDG_STATE_HOME:-$HOME/.local/state}/agent-diff"
mkdir -p "$log_dir" 2>/dev/null || exit 0
log="$log_dir/$(printf '%s' "$root" | tr / '!').jsonl"

# snapshot: print the tree of the working tree, untracked files included.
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

line() {
  local json
  json=$(jq -cn --arg event "$1" --argjson at "$(date +%s)" --arg session "${session:-}" \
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

# Where the snapshot taken before a Bash command waits for its result.
pending_dir="$log_dir/pending"
pending="$pending_dir/$(printf '%s' "${session:-none}-${use_id:-none}" | tr -c 'A-Za-z0-9_.-' _)"

case "$event:$tool" in
  PreToolUse:Bash)
    mkdir -p "$pending_dir" 2>/dev/null || exit 0
    # Forget snapshots whose command never reported back.
    find "$pending_dir" -type f -mmin +1440 -delete 2>/dev/null
    tree=$(snapshot) && printf '%s\t%s\t%s\n' "$tree" "$root" "$(date +%s)" > "$pending" ;;
  PostToolUse:Bash)
    [ -f "$pending" ] || exit 0
    IFS=$'\t' read -r before before_root started < "$pending"; rm -f "$pending"
    # The command may have moved the agent (cd): compare in the
    # repository the first snapshot was of.
    if [ -n "$before_root" ] && [ "$before_root" != "$root" ]; then
      [ -d "$before_root" ] || exit 0
      root=$before_root
      log="$log_dir/$(printf '%s' "$root" | tr / '!').jsonl"
    fi
    after=$(snapshot) || exit 0
    [ "$before" = "$after" ] && exit 0
    git -C "$root" -c core.quotepath=off diff-tree -r --name-only --no-renames "$before" "$after" \
        2>/dev/null |
      while IFS= read -r path; do line edit "$path" Bash "" "${started:-}"; done ;;
  PostToolUse:*)
    real_dir=$(cd "$dir" && pwd -P) || exit 0
    rel="${real_dir#"$root"}/$(basename "$file")"
    line edit "${rel#/}" "$tool" ;;
  SessionStart:*)
    # A resumed session keeps the snapshot of its start.
    if [ -n "${session:-}" ] && [ "$source" != startup ] &&
       grep -qF "\"event\":\"session\",\"session\":\"$session\"" "$log" 2>/dev/null; then
      exit 0
    fi
    tree=$(snapshot) && line session "" "" "$tree" ;;
  UserPromptSubmit:*)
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
