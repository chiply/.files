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
#   @agent_tasks     a JSON-lines log of this session's subagents and
#                    background commands (see "Tasks" below)
#   @agent_tasks_at  epoch seconds of the last line written to it
#   @agent_transcript  the session's transcript (tmuxel-to-org reads it)
#   @agent_prompt_at epoch seconds of your last prompt: the sidebar shows
#                    that prompt's tasks and any still running
#
# The model, effort, cost and context options come from the status line
# (statusline-command.sh), which is the only place Claude Code hands
# them out.
#
# Readers: the pane border and the agent rows of the status bar
# (~/.tmux/themes/tomorrow-powerline.tmux, ~/.tmux/scripts/agent-rows)
# and tmuxel's sidebar, which picks changes up through its
# refresh-client -B subscription and marks `done' as `idle' once you
# open the window.
#
# Wired in ~/.claude/settings.json (see install_claude_hooks.sh):
#   SessionStart                      -> idle
#   UserPromptSubmit, PostToolUse     -> working
#   Notification (permission/elicit)  -> blocked
#   Stop, StopFailure                 -> done
#   SessionEnd                        -> cleared
#   SubagentStart, SubagentStop       -> task log only
#
# Interrupting Claude, or turning down a permission with Escape, runs no
# hook.  So while a turn runs, one `--watch' per pane looks at Claude
# Code's own file on the session, ~/.claude/sessions/PID.json, and sets
# `idle' once that says so.  The file is not documented: without it the
# state just stays, as it did before.
#
# Tasks: one JSON object per line, {id, kind, status, ...}; a later line
# with the same id updates the task.  kind is agent (a subagent: path is
# its transcript, which has a .meta.json with its description beside
# it), bash (a background command: path is its output file, which ends
# "[exited with code N]") or monitor.  The ids and output paths of
# background commands are not documented fields: the reply carries them
# as backgroundTaskId and backgroundOutputPath (Claude Code 2.1), and
# failing those they are read from its text ("ID: X ... PATH.output").
#
# tmux-recover brings agents back when tmux goes down.  It needs to know
# which ones you quit yourself (SessionEnd says why a session ended), and
# is told to save when one starts or ends.
#
# Outside tmux it does nothing.  It never fails the hook.

set -uo pipefail

[ -n "${TMUX_PANE:-}" ] || exit 0
command -v tmux >/dev/null 2>&1 || exit 0

# --watch SESSION: until the turn ends, see whether it was interrupted,
# or whether the agent died (no hook comes then: it would stay working).
# It asks tmux nothing until then; the `if' below sets idle only if the
# pane is still working or blocked.
if [ "${1:-}" = --watch ]; then
  file="" quiet=0
  while sleep 1; do
    # The file of the process that is alive: after --resume the dead
    # one's file, for the same session, can still be there.
    if [ -z "$file" ]; then
      any=""
      for f in $(grep -lE "\"sessionId\": *\"$2\"" "$HOME"/.claude/sessions/*.json 2>/dev/null); do
        any=$f; p=${f##*/}; kill -0 "${p%.json}" 2>/dev/null && { file=$f; break; }
      done
      # Files for the session, none of them alive: it died.
      [ -n "$file" ] || { [ -n "$any" ] || exit 0; file=$any; }
    fi
    [ -f "$file" ] || exit 0
    p=${file##*/}
    if ! kill -0 "${p%.json}" 2>/dev/null; then
      quiet=2
    # Twice in a row: at the start of a turn the file can lag behind the
    # hook, and at its end the Stop hook may be about to say `done'.
    elif [[ $(<"$file") =~ \"status\":\ *\"idle\" ]]; then quiet=$((quiet + 1)); else quiet=0; fi
    [ $quiet -ge 2 ] || continue
    tmux if -F -t "$TMUX_PANE" '#{m/r:^(working|blocked)$,#{@agent_state}}' \
      "set -p -t $TMUX_PANE @agent_state idle ; set -p -t $TMUX_PANE @agent_state_at $(date +%s) ; set-hook -E @agent-state" 2>/dev/null
    [ -x "$HOME/.tmux/scripts/agent-rows" ] && "$HOME/.tmux/scripts/agent-rows"
    exit 0
  done
fi

payload=$(cat)
now=$(date +%s)

# One jq pass: the event, the notification type, the session id and,
# when the event starts or ends a task, that task's log line.
{ IFS= read -r event; IFS= read -r ntype; IFS= read -r session; IFS= read -r transcript; IFS= read -r reason; IFS= read -r task; } < <(
  jq -r --argjson now "$now" '
    def reply: (.tool_response // "" | if type == "string" then . else tojson end);
    def grab($re): [match($re).captures[0].string][0];
    def background: reply | test("background (with ID|\\(ID)");
    (.hook_event_name // ""),
    # Background results reach Claude as a prompt too; they are not yours.
    (if .hook_event_name == "UserPromptSubmit"
        and (.prompt // "" | test("^\\s*<(task-notification|system-reminder)"))
     then "notification" else (.notification_type // "") end),
    (.session_id // ""),
    (.transcript_path // ""),
    (.reason // ""),
    ((if .hook_event_name == "SubagentStart" then
        {id: .agent_id, kind: "agent", type: .agent_type, status: "running", at: $now,
         path: ((.transcript_path // "" | sub("\\.jsonl$"; "")) + "/subagents/agent-" + .agent_id + ".jsonl")}
      elif .hook_event_name == "SubagentStop" then
        {id: .agent_id, kind: "agent", type: .agent_type, status: "done", end: $now}
        + (if .agent_transcript_path then {path: .agent_transcript_path} else {} end)
      elif .hook_event_name == "UserPromptSubmit" then
        # A background task ending reaches Claude as a <task-notification>
        # prompt: the one completion signal for every kind of task,
        # monitors included (they write no output file).
        (.prompt // "") as $p
        | ($p | grab("<task-id>([^<]+)</task-id>")) as $id
        | ($p | grab("<status>([^<]+)</status>")) as $st
        | if $id == null or $st == null or $st == "running" then null
          else {id: $id, end: $now,
                status: (if $st == "completed" then "done"
                         elif $st == "failed" or $st == "error" then "failed"
                         else "stopped" end)}
               + (($p | grab("exit code (-?[0-9]+)")) as $c
                  | if $c then {code: ($c | tonumber)} else {} end)
               + (($p | grab("<output-file>([^<]+)</output-file>")) as $f
                  | if $f then {path: $f} else {} end)
          end
      elif .hook_event_name != "PostToolUse" then null
      elif .tool_name == "Agent" or .tool_name == "Task" then
        (.tool_response | if type == "object" then . else {} end) as $o
        | ($o.agentId // null) as $id
        | if $id == null then null
          else {id: $id, kind: "agent", desc: .tool_input.description,
                type: .tool_input.subagent_type}
               + (if $o.status == "async_launched"
                  then {status: "running", at: $now}
                  else {status: "done", end: $now} end)
          end
      elif (.tool_name == "Bash" or .tool_name == "Monitor") and
           ((.tool_input.run_in_background // false) or .tool_name == "Monitor" or background) then
        (reply) as $r
        | (.tool_response | if type == "object" then . else {} end) as $o
        | {id: ($o.backgroundTaskId // $o.taskId // ($r | grab("ID: ([A-Za-z0-9_-]+)"))
                // ($r | grab("\\(task ([A-Za-z0-9_-]+)")) // .tool_use_id),
           kind: (if .tool_name == "Monitor" then "monitor" else "bash" end),
           desc: (.tool_input.description // null),
           cmd: ((.tool_input.command // .tool_input.url // "") | .[0:300]),
           status: "running", at: $now,
           path: ($o.backgroundOutputPath // $o.outputPath
                  // ($r | grab("(/[^ \"]+\\.output)")))}
      elif .tool_name == "TaskStop" then
        (.tool_input.task_id // .tool_input.shell_id // .tool_input.id // null) as $id
        | if $id == null then null else {id: $id, status: "stopped", end: $now} end
      else null end)
     | if . == null then "" else (with_entries(select(.value != null)) | tojson) end)
  ' <<<"$payload" 2>/dev/null)

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/claude-agent-tasks"
tasks_file="$state_dir/${session:-unknown}.jsonl"

rows() {
  # Lay the status bar's agent rows out again, without waiting for it.
  [ -x "$HOME/.tmux/scripts/agent-rows" ] && ("$HOME/.tmux/scripts/agent-rows" >/dev/null 2>&1 &)
}

recover_save() {
  # In a moment: Claude Code is still writing its own file on the session.
  [ -x "$HOME/.local/bin/tmux-recover" ] &&
    (sleep 3; exec "$HOME/.local/bin/tmux-recover" save) </dev/null >/dev/null 2>&1 &
}
ended="${XDG_STATE_HOME:-$HOME/.local/state}/tmux-recover/ended"

# An ending is only news for a task already in the log (a workflow's own
# id, say, is not one).
if [ "$event" = UserPromptSubmit ] && [ -n "$task" ]; then
  id=$(jq -r .id <<<"$task" 2>/dev/null)
  grep -q "\"id\":\"$id\"" "$tasks_file" 2>/dev/null || task=""
fi

if [ -n "$task" ] && [ -n "$session" ]; then
  mkdir -p "$state_dir" 2>/dev/null
  printf '%s\n' "$task" >> "$tasks_file"
  tmux set -p -t "$TMUX_PANE" @agent_tasks "$tasks_file" \; \
       set -p -t "$TMUX_PANE" @agent_tasks_at "$now" >/dev/null 2>&1
fi

case "$event" in
  SessionStart)
    state=idle
    [ -n "$session" ] && rm -f "$ended/$session"
    recover_save
    ;;
  UserPromptSubmit|PostToolUse)  state=working ;;
  Stop|StopFailure)              state=done ;;
  Notification)
    # idle_prompt fires 60s after a turn ends: still `done', not a question.
    case "$ntype" in
      idle_prompt) exit 0 ;;
      *) state=blocked ;;
    esac
    ;;
  SessionEnd)
    [ -n "$session" ] && rm -f "$tasks_file"
    # `other' is how it ends when tmux, the terminal or the machine goes
    # down: that one is to come back.
    case "$reason" in
      prompt_input_exit|logout|clear|resume)
        [ -n "$session" ] && mkdir -p "$ended" && : > "$ended/$session"
        recover_save
        ;;
    esac
    tmux set -pu -t "$TMUX_PANE" @agent_state \; \
         set -pu -t "$TMUX_PANE" @agent_name \; \
         set -pu -t "$TMUX_PANE" @agent_state_at \; \
         set -pu -t "$TMUX_PANE" @agent_transcript \; \
         set -pu -t "$TMUX_PANE" @agent_tasks \; \
         set -pu -t "$TMUX_PANE" @agent_tasks_at \; \
         set -pu -t "$TMUX_PANE" @agent_prompt_at \; \
         set -pu -t "$TMUX_PANE" @agent_model \; \
         set -pu -t "$TMUX_PANE" @agent_effort \; \
         set -pu -t "$TMUX_PANE" @agent_cost \; \
         set -pu -t "$TMUX_PANE" @agent_ctx \; \
         set -pu -t "$TMUX_PANE" @agent_session \; \
         set -pu -t "$TMUX_PANE" @agent_watch \; \
         set -pu -t "$TMUX_PANE" @agent_links >/dev/null 2>&1
    # The status line publishes only changes: let it publish afresh.
    sock=${TMUX%%,*}
    rm -f "${TMPDIR:-/tmp}/claude-sl-${sock//[^[:alnum:]]/_}-${TMUX_PANE#%}"
    rows
    exit 0
    ;;
  *) exit 0 ;;
esac

# PostToolUse fires after every tool; skip the round trip when nothing changes.
if [ "$event" = PostToolUse ] &&
   [ "$(tmux show -pqv -t "$TMUX_PANE" @agent_state 2>/dev/null)" = working ]; then
  exit 0
fi

# A new prompt of yours starts a new set of tasks: the sidebar lists
# those that started or ended since @agent_prompt_at, and any still
# running.  A background task's result arrives as a prompt too
# (<task-notification>); that one keeps the list.
# Expanded as ${prompt[@]+...}: an empty array is unbound to bash 3.2's set -u.
prompt=()
[ "$event" = UserPromptSubmit ] && [ "$ntype" != notification ] &&
  prompt=(\; set -p -t "$TMUX_PANE" @agent_prompt_at "$now")

[ -n "$transcript" ] && prompt+=(\; set -p -t "$TMUX_PANE" @agent_transcript "$transcript")

# Blocked within a second (tmux 3.8): a monitor on the pane looks at its
# screen once a second and, when a dialog shows while it is working, says
# blocked; the Notification hook says so only after some seconds.  The
# phrases are tmux-pane's dialog_open ones.  Set each time (it replaces
# itself), last, so a tmux without monitors fails only this.
prompt+=(\; set-hook -p -t "$TMUX_PANE" -T -B \
  "@agent-dialog:$TMUX_PANE:#{&&:#{==:#{@agent_state},working},#{C/ri:esc to cancel|enter to confirm|enter to select}}" \
  "set -p -t $TMUX_PANE @agent_state blocked ; set -pF -t $TMUX_PANE @agent_state_at '#{T:@now}' ; set-hook -E @agent-state ; run-shell -b ~/.tmux/scripts/agent-rows")

# @agent-state: an event for whoever waits on a change (tmux-pane
# wait-agent, through `wait-for -E'); before the monitor, which an older
# tmux refuses.
tmux set -p -t "$TMUX_PANE" @agent_state "$state" \; \
     set -p -t "$TMUX_PANE" @agent_name claude \; \
     set -p -t "$TMUX_PANE" @agent_state_at "$now" \; \
     set-hook -E @agent-state ${prompt[@]+"${prompt[@]}"} >/dev/null 2>&1
rows

if [ "$state" = working ] && [ -n "$session" ] &&
   ! kill -0 "$(tmux show -pqv -t "$TMUX_PANE" @agent_watch 2>/dev/null)" 2>/dev/null; then
  nohup "$0" --watch "$session" </dev/null >/dev/null 2>&1 &
  tmux set -p -t "$TMUX_PANE" @agent_watch $! 2>/dev/null
fi
exit 0
