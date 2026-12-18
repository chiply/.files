# Publish each command's state on this shell's tmux pane.
#
# tmux knows which program a pane runs, but not whether the last command
# failed or how long the current one has run.  These hooks set pane user
# options that tmuxel's sidebar (and anything else) can read:
#
#   @cmd_state     running | ok | failed
#   @cmd           the command line (one line, at most 120 chars)
#   @cmd_status    exit status of the last command
#   @cmd_started   epoch seconds the command started
#   @cmd_finished  epoch seconds it finished
#
# With tmux 3.8 the shell only marks its prompts and commands with OSC
# 133 (A: a prompt starts, C: the output starts, D;N: it ended with N),
# which costs nothing; tmux's pane-command-started and -finished hooks in
# ~/.tmux.conf set the options, and the marks also let copy mode jump
# from prompt to prompt ([ and ]).  The command line is not in the marks,
# so preexec still sets @cmd itself.  An older tmux has no such hooks:
# then the shell sets everything, as it did before.
#
# Sourced at the end of ~/.zshrc, after its own precmd is defined: that
# precmd runs before any precmd hook and changes $?, so the status is
# captured by a wrapper around it rather than by a hook.

[[ -n ${TMUX_PANE:-} ]] || return 0
(( $+commands[tmux] )) || return 0
zmodload zsh/datetime
autoload -Uz add-zsh-hook

typeset -gi _tcs_running=0 _tcs_osc=0
# The config defines the hook only on a tmux that has it.
[[ -n $(tmux show-hooks -g pane-command-finished 2>/dev/null) ]] && _tcs_osc=1

_tcs_set() { tmux "$@" >/dev/null 2>&1 }

_tcs_preexec() {
  local cmd=${${1//$'\n'/ }[1,120]}
  _tcs_running=1
  if (( _tcs_osc )); then
    printf '\e]133;C\e\\'
    _tcs_set set -p -t "$TMUX_PANE" @cmd "$cmd"
    return
  fi
  _tcs_set set -p -t "$TMUX_PANE" @cmd_state running \; \
           set -p -t "$TMUX_PANE" @cmd "$cmd" \; \
           set -p -t "$TMUX_PANE" @cmd_started $EPOCHSECONDS \; \
           set -pu -t "$TMUX_PANE" @cmd_status
}

# _tcs_finish STATUS: record the end of the command preexec announced.
# An empty Enter runs no preexec, so it leaves the last result alone.
_tcs_finish() {
  if (( _tcs_running )); then
    _tcs_running=0
    if (( _tcs_osc )); then
      printf '\e]133;D;%d\e\\' $1
    else
      local state=ok
      (( $1 == 0 )) || state=failed
      _tcs_set set -p -t "$TMUX_PANE" @cmd_state $state \; \
               set -p -t "$TMUX_PANE" @cmd_status "$1" \; \
               set -p -t "$TMUX_PANE" @cmd_finished $EPOCHSECONDS
    fi
  fi
  (( _tcs_osc )) && printf '\e]133;A\e\\'
  return 0
}

add-zsh-hook preexec _tcs_preexec

# Wrap the existing precmd so it still sees the command's $?.
_tcs_return() { return $1 }
if (( $+functions[precmd] )); then
  functions[_tcs_user_precmd]=$functions[precmd]
  precmd() {
    local s=$?
    _tcs_finish $s
    _tcs_return $s
    _tcs_user_precmd "$@"
  }
else
  precmd() { local s=$?; _tcs_finish $s; _tcs_return $s }
fi
