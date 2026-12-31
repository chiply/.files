#!/usr/bin/env bash
# Keep Claude from typing into tmux panes except through `tmux-pane'.
#
# An agent that can type into any pane can also answer another agent's
# permission prompt, which is yours to answer.  The tmux-pane script of
# the tmux-panes skill checks whose pane it is and what it shows; this
# PreToolUse hook on Bash refuses the ways round it:
#
#   tmux send-keys / paste-buffer / pipe-pane -I, except on a server of
#     the command's own (-L NAME, -S PATH; never `-L default', the default
#     socket's path or a computed one) and copy-mode commands (send -X);
#     also inside the tmux commands that run others (run-shell, if,
#     set-hook, bind, new-window, display-popup, ...)
#   setting @agent_control, @agent_bypass, @spawned_by, @agent_private
#     or @companion_of, which hold your consent and whose pane is whose
#   capture-pane / pipe-pane on a pane you keep private (@agent_private
#     on: your own terminals beside an agent are, by default)
#
# A guard rail, not a sandbox: it reads the command line, so a script
# that runs tmux itself gets past it.  It applies with permissions
# bypassed too.  It never fails the hook.

payload=$(cat)
# Nearly every command ends here.
case $payload in *tmux*) ;; *) exit 0 ;; esac
command -v python3 >/dev/null 2>&1 || exit 0

HOOK_PAYLOAD=$payload python3 -I - <<'PY' || exit 0
import json, os, re, subprocess, sys

command = (json.loads(os.environ["HOOK_PAYLOAD"]).get("tool_input") or {}).get("command") or ""

# Text given to a program other than a shell is not run.
def heredoc(m):
    return m.group(0) if re.search(r"\b(ba|z|da|k)?sh\b[^|;&]*$", m.group("head")) else m.group("head") + "\n"
command = re.sub(r"(?ms)^(?P<head>[^\n]*?<<-?\s*(['\"]?)(?P<tag>\w+)\2[^\n]*)\n.*?^\s*(?P=tag)\s*$", heredoc, command)
command = command.replace("\\\n", " ")

why = None
private = None
uid = os.getuid()
DEFAULTS = {os.path.realpath(os.path.join(d, "tmux-%d" % uid, "default"))
            for d in (os.environ.get("TMUX_TMPDIR") or "/tmp", "/tmp", "/private/tmp")}
if os.environ.get("TMUX"):
    DEFAULTS.add(os.path.realpath(os.environ["TMUX"].split(",")[0]))
# tmux commands whose arguments are commands of their own
RUNS = re.compile(r"(run-shell|run|if-shell|if|confirm-before|confirm|command-prompt|set-hook|"
                  r"source-file|source|bind-key|bind|new-window|neww|split-window|splitw|new-pane|"
                  r"display-popup|popup|display-menu|menu|respawn-pane|respawnp|respawn-window|"
                  r"respawnw|new-session|new)$")

def own_server(args):
    """The tmux call names a server of its own: not the real one."""
    m = re.match(r"(?:-[2CDluvN]+\s+|-[fT]\s*\S+\s+)*-([LS])\s*('[^']*'|\"[^\"]*\"|\S+)", args)
    if not m:
        return False
    value = m.group(2).strip("'\"")
    if m.group(1) == "L":
        return value != "default"
    if re.search(r"\$\(|`|\$\{?TMUX|socket_path", value):
        return False
    return os.path.realpath(os.path.expanduser(value)) not in DEFAULTS

def target_of(words):
    """The -t argument of a tmux command's words, or None."""
    for i, w in enumerate(words):
        if w == "-t" and i + 1 < len(words):
            return words[i + 1].strip("'\"")
        m = re.fullmatch(r"-[A-Za-z]*t(\S+)", w)
        if m:
            return m.group(1).strip("'\"")
    return None

def is_private(target):
    """The pane TARGET (this agent's own when None) is kept private."""
    try:
        out = subprocess.run(["tmux", "display-message", "-p"] + (["-t", target] if target else [])
                             + ["#{@agent_private}"],
                             capture_output=True, text=True, timeout=2).stdout
    except Exception:
        return False
    return out.strip() == "on"

def types_inside(part):
    """Commands run by a tmux command that type into a pane."""
    if re.search(r"\b(paste-buffer|pasteb)\b|\bpipe-pane\s+(-\S+\s+)*-\w*I", part):
        return True
    for m in re.finditer(r"\b(send-keys|send)\b((?:\s+-[A-Za-z]+)*)", part):
        if "X" not in m.group(2):
            return True
    return False
# tmux where a command can start, with its arguments up to the next one;
# `\;' separates commands within one tmux call.
start = r"(?:^|[;&|({`\n!]|\$\(|\b(?:do|then|else|exec|command|env|time|xargs|sudo)\s)\s*(?:\w+=\S*\s+)*"
for m in re.finditer(start + r"(?:\S*/)?tmux\s+((?:\\;|\\.|'[^']*'|\"(?:\\.|[^\"])*\"|[^;&|\n])*)", command):
    args = m.group(1)
    if own_server(args):
        continue
    # The server options before the first command, with their values.
    args = re.sub(r"^(?:-[2CDluvN]+\s+|-[fLST]\s*('[^']*'|\"(?:\\.|[^\"])*\"|\S+)\s+)*", "", args)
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
        elif RUNS.match(verb) and types_inside(" ".join(rest)):
            why = "typing into a pane through a command tmux runs"
        elif verb in ("capture-pane", "capturep", "pipe-pane", "pipep") and is_private(target_of(rest)):
            private = target_of(rest) or "this pane"
        elif re.match(r"set(-option|-window-option|w)?$", verb) and re.search(r"@(agent_control|agent_bypass|spawned_by|spawned_kind|agent_private|companion_of|companion_name)\b", part):
            why = "changing whose pane it is, or what the user has allowed,"
if private and not why:
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason":
            f"{private} is private to the user: agents may not read it. "
            "Ask them to paste what you need, or to let you read it; do not look for another way."}}))
elif why:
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
