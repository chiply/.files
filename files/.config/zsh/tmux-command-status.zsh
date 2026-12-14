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
# Sourced at the end of ~/.zshrc, after its own precmd is defined: that
# precmd runs before any precmd hook and changes $?, so the status is
# captured by a wrapper around it rather than by a hook.

[[ -n ${TMUX_PANE:-} ]] || return 0
(( $+commands[tmux] )) || return 0
zmodload zsh/datetime
autoload -Uz add-zsh-hook

typeset -gi _tcs_running=0

_tcs_set() { tmux "$@" >/dev/null 2>&1 }

_tcs_preexec() {
  local cmd=${${1//$'\n'/ }[1,120]}
  _tcs_running=1
  _tcs_set set -p -t "$TMUX_PANE" @cmd_state running \; \
           set -p -t "$TMUX_PANE" @cmd "$cmd" \; \
           set -p -t "$TMUX_PANE" @cmd_started $EPOCHSECONDS \; \
           set -pu -t "$TMUX_PANE" @cmd_status
}

# _tcs_finish STATUS: record the end of the command preexec announced.
# An empty Enter runs no preexec, so it leaves the last result alone.
_tcs_finish() {
  (( _tcs_running )) || return 0
  _tcs_running=0
  local state=ok
  (( $1 == 0 )) || state=failed
  _tcs_set set -p -t "$TMUX_PANE" @cmd_state $state \; \
           set -p -t "$TMUX_PANE" @cmd_status "$1" \; \
           set -p -t "$TMUX_PANE" @cmd_finished $EPOCHSECONDS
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
