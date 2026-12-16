#!/usr/bin/env bash
# Keep Claude from typing into tmux panes except through `tmux-pane'.
#
# An agent that can type into any pane can also answer another agent's
# permission prompt, which is yours to answer.  The tmux-pane script of
# the tmux-panes skill checks whose pane it is and what it shows; this
# PreToolUse hook on Bash refuses the ways round it:
#
#   tmux send-keys / paste-buffer / pipe-pane -I, except on a server of
#     the command's own (-L, -S) and copy-mode commands (send-keys -X)
#   setting @agent_control, @agent_bypass or @spawned_by, which hold
#     your consent and whose pane is whose
#
# A guard rail, not a sandbox: it reads the command line, so a script
# that runs tmux itself gets past it.  It applies with permissions
# bypassed too.  It never fails the hook.

payload=$(cat)
# Nearly every command ends here.
case $payload in *tmux*) ;; *) exit 0 ;; esac
command -v python3 >/dev/null 2>&1 || exit 0

HOOK_PAYLOAD=$payload python3 -I - <<'PY' || exit 0
import json, os, re, sys

command = (json.loads(os.environ["HOOK_PAYLOAD"]).get("tool_input") or {}).get("command") or ""

# Text given to a program other than a shell is not run.
def heredoc(m):
    return m.group(0) if re.search(r"\b(ba|z|da|k)?sh\b[^|;&]*$", m.group("head")) else m.group("head") + "\n"
command = re.sub(r"(?ms)^(?P<head>[^\n]*?<<-?\s*(['\"]?)(?P<tag>\w+)\2[^\n]*)\n.*?^\s*(?P=tag)\s*$", heredoc, command)
command = command.replace("\\\n", " ")

why = None
# tmux where a command can start, with its arguments up to the next one;
# `\;' separates commands within one tmux call.
start = r"(?:^|[;&|({`\n!]|\$\(|\b(?:do|then|else|exec|command|env|time|xargs|sudo)\s)\s*(?:\w+=\S*\s+)*"
for m in re.finditer(start + r"(?:\S*/)?tmux\s+((?:\\;|\\.|'[^']*'|\"(?:\\.|[^\"])*\"|[^;&|\n])*)", command):
    args = m.group(1)
    if re.match(r"(?:-[2CDluvN]+\s+|-[fT]\s*\S+\s+)*-[LS]", args):
        continue
    for part in re.split(r"\s\\;\s*|\s';'\s*|\s\";\"\s*", args):
        words = part.split()
        while words and words[0].startswith("-"):
            words.pop(0)
        if not words:
            continue
        verb, rest = words[0], words[1:]
        if verb in ("send-keys", "send", "send-key") and not any(re.fullmatch(r"-[A-Za-z]*X", w) for w in rest):
            why = "typing into a pane"
        elif verb in ("paste-buffer", "pasteb"):
            why = "pasting into a pane"
        elif verb in ("pipe-pane", "pipep") and any(re.fullmatch(r"-[A-Za-z]*I[A-Za-z]*", w) for w in rest):
            why = "typing into a pane"
        elif re.match(r"set(-option|-window-option|w)?$", verb) and re.search(r"@(agent_control|agent_bypass|spawned_by|spawned_kind)\b", part):
            why = "changing whose pane it is, or what the user has allowed,"
if why:
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason":
            f"{why} with tmux directly is not allowed: it could answer another agent's permission prompt. "
            "Use ~/.claude/skills/tmux-panes/tmux-pane (send, keys, effort), which checks the pane first. "
            "For tests, use a tmux server of your own (tmux -L NAME). "
            "If it refuses, ask the user; do not look for another way."}}))
PY
exit 0
