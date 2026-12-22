#!/usr/bin/env bash
#
# Check that this machine's agent setup is what bootstrap.sh makes it:
# Claude Code's hooks are wired and their scripts are there, its plugins
# and MCP servers load, the language servers and linters they run are on
# PATH, and on the work profile nothing would write to a kb.  Prints a
# line per check, ✓ or ✗, and exits 1 when any check failed.  Changes
# nothing.
#
#   ./doctor_claude.sh            all checks
#   ./doctor_claude.sh --quick    without the MCP connection check, which
#                                 starts each server (a few seconds)
#
# bootstrap.sh runs it last; `zetta doctor' runs it as well.

set -u

SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"
CLAUDE="${CLAUDE_BIN:-claude}"
PROFILE="${DOTFILES_PROFILE:-personal}"
KB="${KB_DIR:-$HOME/kb}"
QUICK=
[[ "${1:-}" == --quick ]] && QUICK=t

failed=0
ok()   { printf '\033[32m✓\033[0m %s\n' "$*"; }
bad()  { printf '\033[31m✗\033[0m %s\n' "$*"; failed=1; }

echo "Agent setup ($PROFILE profile)"

if ! command -v "$CLAUDE" >/dev/null 2>&1; then
  bad "claude is not on PATH: nothing else can be checked"
  exit 1
fi
ok "claude $("$CLAUDE" --version 2>/dev/null | head -1)"
command -v jq >/dev/null 2>&1 || { bad "jq is not on PATH (needed for these checks)"; exit 1; }

# Hooks: each script install_claude_hooks.sh wires, on its events, there
# and runnable.
if [[ ! -f "$SETTINGS" ]]; then
  bad "no $SETTINGS: run install_claude_hooks.sh"
else
  for want in \
      "claude-agent-state.sh:SessionStart UserPromptSubmit Stop SessionEnd" \
      "claude-notify.sh:UserPromptSubmit Stop Notification" \
      "agent-diff-hook.sh:SessionStart UserPromptSubmit PreToolUse PostToolUse" \
      "claude-tmux-guard.sh:PreToolUse" \
      "claude-agent-link.sh:PostToolUse" \
      "claude-check-edit.py:PostToolUse"; do
    script=${want%%:*}
    path="$HOME/.claude/$script"
    missing=
    for event in ${want#*:}; do
      jq -e --arg e "$event" --arg p "$path" \
         '[.hooks[$e][]?.hooks[]?.command] | index($p)' "$SETTINGS" >/dev/null 2>&1 \
        || missing="$missing $event"
    done
    if [[ -n "$missing" ]]; then
      bad "hook $script not wired on:$missing (run install_claude_hooks.sh)"
    elif [[ ! -x "$path" ]]; then
      bad "hook $script is wired but $path is missing or not executable (run main.py)"
    else
      ok "hook $script"
    fi
  done
fi

# Plugins: those install_claude_plugins.sh installs, enabled and loaded,
# and no other plugin failing to load.
plugins=$("$CLAUDE" plugin list --json 2>/dev/null)
if [[ -z "$plugins" ]]; then
  bad "claude plugin list gave nothing"
else
  wanted=(pyright-lsp@claude-plugins-official typescript-lsp@claude-plugins-official
          bash-lsp@local emacs-eval@local review-loop@local ralph@local)
  [[ "$PROFILE" != work ]] && wanted+=(backlog@dev-agent-backlog)
  for id in "${wanted[@]}"; do
    state=$(jq -r --arg id "$id" '.[] | select(.id == $id)
              | if (.errors // []) != [] then "error: " + ((.errors // [])[0])
                elif .enabled then "ok" else "disabled" end' <<<"$plugins")
    case "$state" in
      ok) ok "plugin $id" ;;
      "") bad "plugin $id is not installed (run install_claude_plugins.sh)" ;;
      *) bad "plugin $id: ${state:0:160}" ;;
    esac
  done
  jq -r '.[] | select((.errors // []) != []) | .id' <<<"$plugins" | while read -r id; do
    case " ${wanted[*]} " in
      *" $id "*) ;;
      *) printf '\033[31m✗\033[0m %s\n' "plugin $id does not load" ;;
    esac
  done
  if jq -e '[.[] | select((.errors // []) != [])] | length > 0' <<<"$plugins" >/dev/null; then
    failed=1
  fi
fi

# What the plugins and the edit check run.
for tool in pyright-langserver typescript-language-server bash-language-server \
            ruff shellcheck chiasmus; do
  if command -v "$tool" >/dev/null 2>&1; then
    ok "$tool"
  else
    bad "$tool is not on PATH (Brewfile, or npm for chiasmus)"
  fi
done

# chiasmus: registered, and only its read-only tools allowed.
if "$CLAUDE" mcp get chiasmus >/dev/null 2>&1; then
  if [[ -n "$QUICK" ]]; then
    ok "MCP chiasmus registered"
  elif "$CLAUDE" mcp get chiasmus 2>/dev/null | grep -q Connected; then
    ok "MCP chiasmus connects"
  else
    bad "MCP chiasmus is registered but does not connect"
  fi
else
  bad "MCP chiasmus is not registered (run install_claude_plugins.sh)"
fi
if [[ -f "$SETTINGS" ]] &&
   jq -e '(.permissions.allow // [] | index("mcp__chiasmus__chiasmus_map") and index("mcp__chiasmus__chiasmus_graph"))
          and (.permissions.deny // [] | index("mcp__chiasmus__chiasmus_solve") and index("mcp__chiasmus__chiasmus_search"))' \
      "$SETTINGS" >/dev/null 2>&1; then
  ok "chiasmus permissions"
else
  bad "chiasmus permissions are not set (run install_claude_plugins.sh)"
fi

# Work: kept agent chats and notes from them go to the kb when there is
# one, so there must be none.
if [[ "$PROFILE" == work ]]; then
  if [[ -e "$KB" ]]; then
    bad "$KB exists on the work profile: kept agent chats and highlight notes would go there"
  else
    ok "no kb on the work profile: agent chats and notes stay in ~/org"
  fi
fi

exit "$failed"
