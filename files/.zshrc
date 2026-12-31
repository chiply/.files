#source ~/.localsecrets
#source ~/.tokens

# History
HISTFILE=~/.zsh_history
HISTSIZE=50000
SAVEHIST=50000
setopt SHARE_HISTORY          # share history across tmux panes/sessions
setopt APPEND_HISTORY         # append rather than overwrite
setopt INC_APPEND_HISTORY     # write after each command, not on exit
setopt HIST_IGNORE_ALL_DUPS   # deduplicate
setopt HIST_REDUCE_BLANKS     # trim whitespace

# disable flow control so C-s is available for keybinding
stty -ixon

# this script assumes things have already been bootstrapped
export PATH=$HOME/bin:/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/local/sbin:$PATH

# ============================================================================
# PROFILE
# ============================================================================
# `personal' (the default) or `work': set once in ~/.zshenv.local (sourced
# by .zshenv before this file).  Read by main.py (the exclude manifest),
# bootstrap.sh (the personal blocks), the Brewfile (the personal list) and
# the gates below, whose defaults it flips.  See README.md, "Profiles".
export DOTFILES_PROFILE="${DOTFILES_PROFILE:-personal}"
if [ "$DOTFILES_PROFILE" = "work" ]; then
    _gate_default=f
else
    _gate_default=t
fi

# ============================================================================
# EMACS-MAC (experimental side-by-side trial)
# ============================================================================
# Gates the jdtsmith emacs-mac fork (Emacs 30, retina-correct image
# rendering) alongside the emacs-plus@31 daily driver.  Consumed by
# the Brewfile (build deps) and install_emacs_distros.sh (build +
# ~/.zetta-mac.d profile).  Set to anything other than "t" to skip.  A
# value from ~/.zshenv.local wins; the default is t on the personal
# profile and f at work.
export INCLUDE_EMACS_MAC="${INCLUDE_EMACS_MAC:-$_gate_default}"
if [ "$INCLUDE_EMACS_MAC" = "t" ]; then
    # GUI launch on the isolated chemacs profile
    alias emacs-mac='zemacs run mac-latest --zetta-mac'
    # daemon + client on a separate socket, never colliding with the main daemon
    alias emacs-mac-daemon='zemacs run mac-latest --zetta-mac --daemon'
    alias ecm='emacsclient -s mac'
fi

# ============================================================================
# EMACS FROM SOURCE (upstream master)
# ============================================================================
# Gates the from-source build of GNU Emacs master (32.0.50 -- the release
# where canvas landed) alongside the emacs-plus@31 daily driver.  Consumed by
# the Brewfile (build deps) and install_emacs_distros.sh, which delegates to
# install_emacs_source.sh.  Since 2026-09-06 this is the daily driver:
# reproduces emacs-plus@31's feature set so the two are interchangeable.
# Set to anything other than "t" to skip.  A value from ~/.zshenv.local
# wins; the default is t on the personal profile and f at work.
export INCLUDE_EMACS_SRC="${INCLUDE_EMACS_SRC:-$_gate_default}"
if [ "$INCLUDE_EMACS_SRC" = "t" ]; then
    # GUI launch on the isolated chemacs profile
    alias emacs-src='zemacs run src-latest --zetta'
    # daemon + client on a separate socket, never colliding with the main daemon
    alias emacs-src-daemon='zemacs run src-latest --zetta --daemon'
    alias ecs='emacsclient -s src'
    # move the pinned revision forward and rebuild (~45-70 min, AOT native comp)
    alias emacs-src-update='"$HOME/.files/install_emacs_source.sh" --bump'
    alias emacs-src-version='cat "$HOME/.local/state/emacs-src/build-info"'
    # swap back to the previously built bundle (seconds, not a rebuild); the
    # pin moves with it, so commit files/.config/emacs-src/revision to keep it
    alias emacs-src-rollback='"$HOME/.files/install_emacs_source.sh" --rollback'
fi
unset _gate_default
# `brew' drops every non-HOMEBREW_* variable before it reads the Brewfile,
# so the two gates reach its conditional blocks only through these mirrors.
export HOMEBREW_INCLUDE_EMACS_MAC="$INCLUDE_EMACS_MAC"
export HOMEBREW_INCLUDE_EMACS_SRC="$INCLUDE_EMACS_SRC"
# INCLUDE_EMACS_PLUS=f (in ~/.zshenv.local) leaves the Homebrew Emacs out on a
# machine that runs the source build alone.
export INCLUDE_EMACS_PLUS="${INCLUDE_EMACS_PLUS:-t}"
export HOMEBREW_INCLUDE_EMACS_PLUS="$INCLUDE_EMACS_PLUS"

# ============================================================================
# ZINIT SETUP (replaces oh-my-zsh for faster startup)
# ============================================================================
ZINIT_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}/zinit/zinit.git"

# Auto-install zinit if not present
if [[ ! -d "$ZINIT_HOME" ]]; then
  mkdir -p "$(dirname $ZINIT_HOME)"
  git clone https://github.com/zdharma-continuum/zinit.git "$ZINIT_HOME"
fi
source "${ZINIT_HOME}/zinit.zsh"

# ============================================================================
# BANNER (random ASCII art on shell start)
# ============================================================================
_banner_dir="${XDG_CONFIG_HOME:-$HOME/.config}/zsh/banner"
if [[ -d "$_banner_dir" ]]; then
  # awk, not shuf: coreutils is only installed with the Emacs build gates
  _banner_file=$(find -L "$_banner_dir" -type f -name '*.asc' | awk 'BEGIN{srand()} {a[NR]=$0} END{if (NR) print a[int(rand()*NR)+1]}')
  [[ -n "$_banner_file" ]] && cat "$_banner_file"
fi

# ============================================================================
# DEFERRED COMPINIT (runs after prompt shows)
# ============================================================================
# Skip global compinit on Ubuntu/Debian
skip_global_compinit=1

# Deferred completion initialization
zinit ice wait'0' lucid atinit'
  autoload -Uz compinit
  autoload -Uz bashcompinit
  # Use cached completions if less than 24h old
  if [[ -n ~/.zcompdump(#qN.mh+24) ]]; then
    compinit
    bashcompinit
  else
    compinit -C
    bashcompinit -C
  fi
  # Completion settings
  zstyle ":completion:*" completer _expand_alias _complete _ignored
  zstyle ":completion:*" regular true
  zstyle ":completion:*" list-colors "${(s.:.)LS_COLORS}"

  # fzf-tab settings
  # fzf-tab's colours come from ~/.config/fzf/fzfrc like every fzf's.
  zstyle ":fzf-tab:complete:cd:*" fzf-preview "eza --icons=auto -1 --color=always \$realpath"
  zstyle ":fzf-tab:complete:ls:*" fzf-preview "eza --icons=auto -1 --color=always \$realpath"
  zstyle ":fzf-tab:complete:cat:*" fzf-preview "bat --style=numbers --color=always --line-range :200 \$realpath 2>/dev/null"
  zstyle ":fzf-tab:complete:bat:*" fzf-preview "bat --style=numbers --color=always --line-range :200 \$realpath 2>/dev/null"
  zstyle ":fzf-tab:complete:vim:*" fzf-preview "bat --style=numbers --color=always --line-range :200 \$realpath 2>/dev/null"
  zstyle ":fzf-tab:complete:export:*" fzf-preview "echo \$word"
  zstyle ":fzf-tab:complete:(-command-|-parameter-|-brace-parameter-|export|unset|expand):*" fzf-preview "echo \${(P)word}"
'
zinit light zdharma-continuum/null

# fzf-tab (must load after compinit)
zinit ice wait'0' lucid
zinit light Aloxaf/fzf-tab

# zoxide (must init after compinit for Space-Tab interactive picker)
zinit ice wait'0' lucid atload'command -v zoxide >/dev/null && eval "$(zoxide init zsh --cmd cd)"'
zinit light zdharma-continuum/null

# ============================================================================
# PLUGINS (loaded with turbo mode - after prompt shows)
# ============================================================================
# Essential plugins - load slightly after prompt
zinit ice wait'0' lucid
zinit light zsh-users/zsh-autosuggestions

zinit ice wait'0' lucid
zinit light zsh-users/zsh-syntax-highlighting

zinit ice wait'0' lucid
zinit light Automaat/zsh-clean-history

zinit ice wait'0' lucid
zinit light olets/zsh-abbr

zinit ice wait'0' lucid
zinit light jonmosco/kube-ps1

# Direnv hook
zinit ice wait'0' lucid
zinit light ptavares/zsh-direnv

# OMZ plugins loaded via zinit (turbo mode)
zinit ice wait'0' lucid
zinit snippet OMZP::safe-paste

zinit ice wait'0' lucid
zinit snippet OMZP::extract

zinit ice wait'0' lucid
zinit snippet OMZP::copybuffer

zinit ice wait'0' lucid
zinit snippet OMZP::copypath

zinit ice wait'0' lucid
zinit snippet OMZP::copyfile

zinit ice wait'0' lucid
zinit snippet OMZP::dirhistory

zinit ice wait'0' lucid
zinit snippet OMZP::jsontools

# OMZ lib for some utilities
zinit ice wait'0' lucid
zinit snippet OMZL::clipboard.zsh

# ============================================================================
# COMPLETIONS (loaded in turbo mode)
# ============================================================================
zinit ice wait'1' lucid as'completion'
zinit snippet OMZP::docker/completions/_docker

zinit ice wait'1' lucid as'completion'
zinit snippet OMZP::docker-compose/_docker-compose

zinit ice wait'1' lucid as'completion'
zinit snippet OMZP::terraform/_terraform

zinit ice wait'1' lucid as'completion'
zinit snippet OMZP::pip/_pip

# Cached kubectl completions
if [[ ! -f ~/.zcompdump-kubectl ]] || [[ ~/.zcompdump-kubectl -ot $(which kubectl) ]]; then
  kubectl completion zsh > ~/.zcompdump-kubectl 2>/dev/null
fi
zinit ice wait'1' lucid
zinit snippet ~/.zcompdump-kubectl

# kubectx/kubens completions
zinit ice wait'1' lucid as'completion'
zinit snippet https://raw.githubusercontent.com/ahmetb/kubectx/master/completion/_kubectx.zsh

zinit ice wait'1' lucid as'completion'
zinit snippet https://raw.githubusercontent.com/ahmetb/kubectx/master/completion/_kubens.zsh

# stern completions (cached)
if [[ ! -f ~/.zcompdump-stern ]] || [[ -x $(which stern) && ~/.zcompdump-stern -ot $(which stern) ]]; then
  stern --completion zsh > ~/.zcompdump-stern 2>/dev/null
fi
zinit ice wait'1' lucid
zinit snippet ~/.zcompdump-stern

# AWS completion (deferred)
zinit ice wait'1' lucid atload'
  complete -C "/usr/local/bin/aws_completer" aws
  complete -C "/usr/local/bin/aws_completer" awslocal
'
zinit light zdharma-continuum/null

# ============================================================================
# KUBE-PS1 SETTINGS (grayscale)
# ============================================================================
export KUBE_PS1_BINARY=kubectl
export KUBE_PS1_NS_ENABLE=true
export KUBE_PS1_PREFIX=""
export KUBE_PS1_SUFFIX=""
export KUBE_PS1_CTX_COLOR=""
export KUBE_PS1_NS_COLOR=""
export KUBE_PS1_SYMBOL_ENABLE=false

# ============================================================================
# SIMPLE GIT PROMPT (replaces oh-my-zsh git_super_status)
# ============================================================================
_git_prompt() {
  local branch=$(git symbolic-ref --short HEAD 2>/dev/null)
  [[ -z "$branch" ]] && return

  local status_flags=""
  local git_status=$(git status --porcelain 2>/dev/null)

  [[ -n $(echo "$git_status" | grep "^??") ]] && status_flags+="?"
  [[ -n $(echo "$git_status" | grep "^.M\|^.D") ]] && status_flags+="*"
  [[ -n $(echo "$git_status" | grep "^M\|^A\|^D\|^R") ]] && status_flags+="+"

  local ahead_behind=$(git rev-list --left-right --count HEAD...@{upstream} 2>/dev/null)
  if [[ -n "$ahead_behind" ]]; then
    local ahead=$(echo "$ahead_behind" | cut -f1)
    local behind=$(echo "$ahead_behind" | cut -f2)
    [[ "$ahead" -gt 0 ]] && status_flags+="${ahead}>"
    [[ "$behind" -gt 0 ]] && status_flags+="${behind}<"
  fi

  if [[ -n "$status_flags" ]]; then
    echo "[$branch|$status_flags]"
  else
    echo "[$branch]"
  fi
}

# ============================================================================
# LANGUAGE SETTINGS
# ============================================================================
# Ruby
export GEM_HOME="$HOME/.gem"

# Go
export GOPATH=$HOME/go
export PATH=$PATH:$GOROOT/bin:$GOPATH/bin

# Pyenv lazy-loading
export PYENV_ROOT="$HOME/.pyenv"
export PATH="$PYENV_ROOT/bin:$PATH"
pyenv() {
  unfunction pyenv 2>/dev/null
  eval "$(command pyenv init -)"
  pyenv "$@"
}

# NVM lazy-loading
export NVM_DIR="$HOME/.nvm"
nvm() {
  unfunction nvm node npm npx 2>/dev/null
  [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
  nvm "$@"
}
node() {
  unfunction nvm node npm npx 2>/dev/null
  [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
  node "$@"
}
npm() {
  unfunction nvm node npm npx 2>/dev/null
  [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
  npm "$@"
}
npx() {
  unfunction nvm node npm npx 2>/dev/null
  [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
  npx "$@"
}

# ============================================================================
# FZF
# ============================================================================
# Options and colours for every fzf, in one file the tmux popups read too.
export FZF_DEFAULT_OPTS_FILE="$HOME/.config/fzf/fzfrc"
unset FZF_DEFAULT_OPTS

export FZF_CTRL_T_OPTS="
  --preview='bat --color=always --style=numbers --line-range=:200 {} 2>/dev/null || ls -la {} 2>/dev/null'
  --preview-window='right:50%:border-left'
"

export FZF_ALT_C_OPTS="
  --preview='ls -la {} 2>/dev/null'
  --preview-window='right:40%:border-left'
"

# ============================================================================
# FZF LAZY-LOADING
# ============================================================================
_load_fzf() {
  unfunction fzf _fzf_complete 2>/dev/null
  # Remove keybinding wrappers
  [[ -f ~/.fzf.zsh ]] && source ~/.fzf.zsh
  # fzf --zsh rebinds ^R to fzf-history-widget; restore atuin
  bindkey '^R' atuin-search 2>/dev/null
}

# Lazy wrapper for fzf
fzf() {
  _load_fzf
  fzf "$@"
}

# Load fzf keybindings on first Ctrl-T
_fzf_file_widget() {
  _load_fzf
  zle fzf-file-widget
}
zle -N _fzf_file_widget
# ^R now handled by atuin (see atuin init below)
# ^T now handled by television (see tv init below)

# Edit command line in $EDITOR
autoload -Uz edit-command-line
zle -N edit-command-line
bindkey '^x^e' edit-command-line

# ============================================================================
# AUTOSUGGESTION SETTINGS
# ============================================================================
bindkey "^ " autosuggest-fetch
bindkey "^f" forward-char
bindkey "^w" forward-word
export ZSH_AUTOSUGGEST_STRATEGY=(history completion)

# Alias expansion keybinding
bindkey "^Xe" _expand_alias

# Ctrl-Backspace → backward-kill-word
bindkey '^H' backward-kill-word

# C-s → sesh picker: tmux sessions, sesh configs and zoxide folders.  In
# tmux the session trees are PREFIX s / w; this works in any shell.
# tmuxel's own sessions (_tmuxel_*) are Emacs's views, not places to go.
_sesh_picker() {
  zle -I
  local session
  session=$(sesh list -t -c -z 2>/dev/null | grep -v '^_tmuxel_' | fzf --height 40% --reverse --border-label ' sesh ' --border --prompt '⚡  ')
  zle -R
  if [[ -n "$session" ]]; then
    BUFFER="sesh connect \"$session\""
    zle accept-line
  else
    zle reset-prompt
  fi
}
zle -N _sesh_picker
bindkey '^s' _sesh_picker

# ============================================================================
# ALIASES
# ============================================================================
[[ -f ~/.aliases/index ]] && source ~/.aliases/index

# Colorized man pages via bat
export MANPAGER="sh -c 'col -bx | bat -l man -p'"

alias ls="eza --icons=auto"
alias cat="bat --style=\"numbers,changes,header\""
alias bat="bat --style=\"numbers,changes,header\""
[ -x /Applications/SnowSQL.app/Contents/MacOS/snowsql ] && alias snowsql=/Applications/SnowSQL.app/Contents/MacOS/snowsql

# Kubernetes aliases
alias kctx="kubectx"
alias kns="kubens"
alias kubectl="kubecolor"
alias kneat="kubectl-neat"

# tmuxinator inside vterm (nested tmux, bypasses outer session)
alias mux='TMUX= tmuxinator start'

# Lid-closed awake mode (laptop in a bag on the phone hotspot, agents
# running).  disablesleep persists across reboots -- run sleepok after.
if [[ "$OSTYPE" == darwin* ]]; then
  alias awake='sudo pmset -a disablesleep 1 && echo "lid-close sleep OFF"'
  alias sleepok='sudo pmset -a disablesleep 0 && echo "lid-close sleep ON"'
  alias sleepstate='pmset -g | grep -i sleepdisabled'
fi

# ============================================================================
# ENVIRONMENT
# ============================================================================
export LSP_USE_PLISTS=true
unset VIRTUAL_ENV

export PATH="${KREW_ROOT:-$HOME/.krew}/bin:$HOME/.local/bin:$PATH"

# pnpm
export PNPM_HOME="$HOME/.local/share/pnpm"
case ":$PATH:" in
  *":$PNPM_HOME:"*) ;;
  *) export PATH="$PNPM_HOME:$PATH" ;;
esac

[[ -f "$HOME/.cargo/env" ]] && . "$HOME/.cargo/env"
source ~/.sh_utility_functions.sh

# Atuin (shell history) - takes over C-r, keeps up-arrow as normal
command -v atuin >/dev/null && eval "$(atuin init zsh --disable-up-arrow)"

# Television (fuzzy finder) - smart autocomplete on C-t (deferred after compinit)
zinit ice wait'1' lucid atload'command -v tv >/dev/null && eval "$(tv init zsh)"'
zinit light zdharma-continuum/null
[[ -f "$HOME/.local/bin/env" ]] && . "$HOME/.local/bin/env"   # uv

# ============================================================================
# PROMPT
# ============================================================================
setopt PROMPT_SUBST  # Enable command substitution in prompts

RPROMPT=''
export SHOW_AWS_PROMPT=false

# Cache git/pyenv info only on directory change
_last_pwd=""
_cached_git_root=""
_cached_python_version=""

function preexec() {
  timer=$(print -P %D{%s%3.})
}

function precmd() {
  # Timer logic
  timeprompt=""
  if [ $timer ]; then
    now=$(print -P %D{%s%3.})
    local d_ms=$(($now - $timer))
    local d_s=$((d_ms / 1000))
    local ms=$((d_ms % 1000))
    local s=$((d_s % 60))
    local m=$(((d_s / 60) % 60))
    local h=$((d_s / 3600))

    if   ((h > 0)); then timeprompt=${h}h${m}m${s}s
    elif ((m > 0)); then timeprompt=${m}m${s}.$(printf $(($ms / 100)))s
    elif ((s > 9)); then timeprompt=${s}.$(printf %02d $(($ms / 10)))s
    elif ((s > 0)); then timeprompt=${s}.$(printf %03d $ms)s
    else timeprompt=${ms}ms
    fi
    timeprompt="%B${timeprompt} %b"
    unset timer
  fi

  # Cache git root and python version (only update on directory change)
  if [[ "$PWD" != "$_last_pwd" ]]; then
    _last_pwd="$PWD"
    _cached_git_root=$(git rev-parse --show-toplevel 2>/dev/null | xargs basename 2>/dev/null)
    if [[ -f .python-version ]]; then
      _cached_python_version=$(< .python-version)
    else
      _cached_python_version=""
    fi
  fi
}

_kube_prompt() {
  local kp=$(kube_ps1 2>/dev/null)
  [[ -n "$kp" ]] && echo "$kp"$'\n'
}

_pyenv_prompt() {
  if [[ -n "$VIRTUAL_ENV" ]]; then
    echo "[venv:$(basename $VIRTUAL_ENV)] "
  elif [[ -n "$_cached_python_version" ]]; then
    echo "[py:$_cached_python_version] "
  fi
}

# --- Prompt switching: "classic" (custom) vs "starship" ---
# Set PROMPT_STYLE in your environment or .zshenv to override default.
# Toggle at runtime with: prompt-toggle
PROMPT_STYLE="${PROMPT_STYLE:-starship}"

_apply_classic_prompt() {
  PROMPT=$'\n''%n@%m'$'\n''${_cached_git_root:-$(basename $PWD)}:$(_git_prompt)'$'\n''$(_pyenv_prompt)$timeprompt$(date +%d.%m.%y-%H:%M:%S)'$'\n''$(pwd)'$'\n'
}

_apply_starship_prompt() {
  # a machine whose brew bundle has not finished falls back to the classic prompt
  if command -v starship >/dev/null; then eval "$(starship init zsh)"; else PROMPT_STYLE=classic; _apply_classic_prompt; fi
}

prompt-toggle() {
  if [[ "$PROMPT_STYLE" == "starship" ]]; then
    PROMPT_STYLE="classic"
    _apply_classic_prompt
    echo "Switched to classic prompt"
  else
    PROMPT_STYLE="starship"
    _apply_starship_prompt
    echo "Switched to starship prompt"
  fi
}

if [[ "$PROMPT_STYLE" == "starship" ]]; then
  _apply_starship_prompt
else
  _apply_classic_prompt
fi

# ============================================================================
# VTERM (Emacs)
# ============================================================================
if [[ "$INSIDE_EMACS" == 'vterm' ]] \
&& [[ -n ${EMACS_VTERM_PATH} ]] \
&& [[ -f ${EMACS_VTERM_PATH}/etc/emacs-vterm-zsh.sh ]]; then
  source ${EMACS_VTERM_PATH}/etc/emacs-vterm-zsh.sh
fi

# ============================================================================
# GHOSTEL (Emacs)
# ============================================================================
# Ghostel hardcodes COLORTERM=truecolor, so anything that checks it emits
# exact RGB and bypasses the 16-slot ANSI palette Emacs controls.  Dropping
# it makes those programs fall back to indexed colours, which the Emacs
# theme remaps onto the current canvas.
#
# The unset has to happen here rather than in Emacs: ghostel prepends its
# own process-environment entries and the first match for a name wins, so
# an ambient COLORTERM never reaches the shell.
#
# Toggled from Emacs with `zetta-ghostel-toggle-truecolor-clamp', which
# sets the variable below.  Environment is fixed at exec, so it applies to
# terminals started afterwards.
if [[ "$INSIDE_EMACS" == 'ghostel' && -n "$ZETTA_GHOSTEL_NO_TRUECOLOR" ]]; then
  unset COLORTERM
fi

# A shell in a pane an agent opened (tmux-pane run/agent) says so in the
# prompt, faintly: starship.toml shows ZETTA_PANE_AGENT.  Read once per
# shell; tmux-pane tags the pane before the shell that stays is started.
unset ZETTA_PANE_AGENT
if [[ -n "$TMUX_PANE" ]]; then
  () {
    local tags=$(tmux display -p -t "$TMUX_PANE" '#{@spawned_name}|#{@spawned_by}' 2>/dev/null)
    local name=${tags%%|*} by=${tags#*|}
    [[ -n "$by" && -z "$name" ]] && name=agent
    [[ -n "$name" ]] && export ZETTA_PANE_AGENT=$name
  }
fi

# The prompt in one line (starship-sparse.toml) while the pane's
# @prompt_sparse is on, as tmux resolves it: the pane's, else its
# window's, else global.  Read when the shell starts and on SIGUSR1,
# which is how tmuxel (, T h in Emacs) says it changed, to the shell
# whose pid is the pane's @prompt_pid; the prompt on screen is redrawn
# at once.  `prompt-sparse' toggles it from here.
# Outside tmux the shell's own ZETTA_PROMPT_SPARSE says it instead.
_zetta_prompt_density() {
  local sparse=${ZETTA_PROMPT_SPARSE:-}
  [[ -n "$TMUX_PANE" ]] && sparse=$(tmux display -p -t "$TMUX_PANE" '#{@prompt_sparse}' 2>/dev/null)
  if [[ "$sparse" == on ]]; then
    export STARSHIP_CONFIG=~/.config/starship-sparse.toml
  else
    unset STARSHIP_CONFIG
  fi
}
_zetta_prompt_density
TRAPUSR1() {
  _zetta_prompt_density
  zle && zle reset-prompt
  return 0
}
# Only a shell named here is sent the signal (one without the trap would
# die of it); a shell started inside this one takes over until it ends.
[[ -n "$TMUX_PANE" ]] && tmux set -p -t "$TMUX_PANE" @prompt_pid $$ 2>/dev/null
prompt-sparse() {
  if [[ -n "$TMUX_PANE" ]]; then
    tmux set -p -t "$TMUX_PANE" @prompt_sparse \
      $([[ "$STARSHIP_CONFIG" == *sparse* ]] && echo off || echo on)
  elif [[ "$STARSHIP_CONFIG" == *sparse* ]]; then
    export ZETTA_PROMPT_SPARSE=off
  else
    export ZETTA_PROMPT_SPARSE=on
  fi
  _zetta_prompt_density
}
# hud [both|tmux|prompt]: less around this pane (~/.tmux/scripts/hud);
# outside tmux there is only the prompt.
hud() {
  if [[ -n "$TMUX_PANE" ]]; then ~/.tmux/scripts/hud "${1:-both}"
  else prompt-sparse; fi
}
# ^Xv (like tmux's PREFIX V): the same, at the prompt, without running a command.
_zetta_hud_widget() {
  hud >/dev/null 2>&1
  _zetta_prompt_density
  zle reset-prompt
}
zle -N _zetta_hud_widget
bindkey '^Xv' _zetta_hud_widget

# Command state on the tmux pane (@cmd_state etc.) for tmuxel's sidebar.
# Last, so it wraps the final precmd.
[[ -f ~/.config/zsh/tmux-command-status.zsh ]] && source ~/.config/zsh/tmux-command-status.zsh
