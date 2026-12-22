# Tmux Setup

For coding agents in tmux, see [TMUX-AGENTS.md](TMUX-AGENTS.md).
    
## Terminal & Display

- **True color** with Ghostty support (`xterm-ghostty:Tc`)
- **Extended keys** (CSI-u) for Ctrl-Tab / Shift-Ctrl-Tab in Ghostty
- Two-row status bar: where you are and the agents that want you, then the
  windows as tabs on one strip. Drawn entirely in **ANSI slots**, so it follows
  the Emacs theme (see [Theme](#theme)). Slanted ribbons, against the Emacs tab
  bar's rounded pills. Click the agents, the session, git or kubectl
- Pane borders show index, title, and current command
- Panes take the terminal's own background (`bg=default`), so the page shows
  through rather than being painted over

## General Behavior

- Windows and panes indexed from 1
- Windows renumber on close, don't auto-rename
- Panes remain on exit (not destroyed)
- Killing a session switches to another instead of detaching
- Mouse enabled, vi copy mode (`v` to select, `y` to yank to clipboard)
- 50k line scrollback
- 10ms escape time

## Keybindings

All bindings use the prefix (`C-,`, or `C-b` where `C-,` cannot be typed)
unless marked **no prefix**.

### The key sheet: `prefix + ?`

The live answer to "what can I press": every binding the server has, grouped
by where it comes from (**yours**, each **plugin** by name, **tmux**'s own),
then by section.  On top, **what's new this week**: keys that appeared,
changed or went since you last looked, so a config change or a new plugin
shows itself.  Under tmux's own, **taken by other keys** lists the defaults
yours or a plugin's replaced.

In the sheet: `/` searches, `a` adds the mouse and copy mode, `p` picks a
key by what it does and presses it (`prefix + BSpace` goes straight there),
`q` closes.  `~/.tmux/scripts/keys` does it all; `keys check` lists your own
bindings that have no note.

**Rule:** every key you bind gets a note, `bind -N "Section: what it does"`.
The section (Agents, Sessions, Windows, Panes, Popups, Copy, ...) places it
on the sheet and the rest describes it; `tests/test_tmux_keys.py` fails on a
bind in `.tmux.conf` without one.  A plugin's key with no note is described
from the table at the top of the script.

### Navigation

| Key                   | Action                                       |
|-----------------------|----------------------------------------------|
| `h` / `j` / `k` / `l` | Select pane (vim-style)                      |
| `M-Arrow`             | Select pane (**no prefix**)                  |
| `S-Left` / `S-Right`  | Previous / next window (**no prefix**)       |
| `C-Tab` / `C-S-Tab`   | Next / previous window (**no prefix**)       |
| `b` / `B`             | The last window / the last session           |

### Panes & Windows

| Key                   | Action                                               |
|-----------------------|------------------------------------------------------|
| `\|` / `-`            | Split side by side / top and bottom (keeps cwd)      |
| `c`                   | New window (keeps cwd)                               |
| `H` / `J` / `K` / `L` | Resize pane by 5 (repeatable)                        |
| `>` / `<`             | Swap with the next / previous pane                   |
| `G`                   | Move or resize a floating pane (3.8's move table)    |
| `R`                   | Start an exited pane's program again                 |
| `C-x`                 | Close every exited pane in this window               |
| `D`                   | Lines between panes off / on                         |
| `g`                   | Scratch shell in a popup, in this folder             |

### Sessions

| Key       | Action                                                      |
|-----------|-------------------------------------------------------------|
| `s`       | Choose a session (a floating tree, no tmuxel sessions)      |
| `BTab`    | The same, in place of 3.8's fuzzy list                      |
| `w`       | Choose a window, agent states shown                         |
| `S`       | New session, or attach by name                              |
| `X`       | Kill this session (asks first)                              |
| `P`       | Start a tmuxinator project                                  |
| `C-s` in zsh | sesh picker: sessions, sesh configs, zoxide folders (any shell, in tmux or not) |

### Agents

| Key     | Action                                                        |
|---------|---------------------------------------------------------------|
| `a`     | Go to the agent that needs you most (stays in your session)   |
| `v`     | Every agent, with live previews (a floating tree)             |
| `A`     | The agent rows on the bar, on / off                           |
| `C-y`   | Let agents type into this pane, or stop                       |

### Copy

| Key                    | Action                                                    |
|------------------------|-----------------------------------------------------------|
| `v` / `y` (copy mode)  | Select / copy to the clipboard (`copy-command` is pbcopy) |
| `[` / `]` (copy mode)  | Previous / next shell prompt (OSC 133)                    |
| `{` / `}` (copy mode)  | Previous / next command's output (OSC 133)                |
| `R` (copy mode)        | Follow the pane's new output, or stop (on by itself in agent panes) |
| `Y`                    | Copy the pane's folder                                    |
| `u`                    | Pick a URL on screen or in the scrollback (extrakto)      |

### Utility

| Key                       | Action                                         |
|---------------------------|------------------------------------------------|
| `?`                       | The key sheet                                  |
| `BSpace`, `C-S-p` (**no prefix**) | Pick a key by what it does, and press it |
| `r`                       | Reload config                                  |
| `C-s`                     | Save now, for tmux-recover                     |

## Plugins

Managed by [TPM](https://github.com/tmux-plugins/tpm). Install with `prefix + I`, update with `prefix + U`, remove the unlisted with `prefix + M-u`.

| Plugin                         | Key                    | Description                                           |
|--------------------------------|------------------------|-------------------------------------------------------|
| **tmux-recover** (ours)        | `prefix + C-s`         | Saves every minute; `tmux-recover` restores, agents too |
| **tmux-fingers** (Homebrew)    | `prefix + f` / `C-f`   | Hints to copy (Shift pastes, Ctrl opens); jump mode   |
| **extrakto**                   | `prefix + Tab`, `u`    | fzf through the scrollback, insert or copy; `u` for URLs |
| **tmux-fuzzback**              | `prefix + /`           | fzf fuzzy search through scrollback buffer            |
| **sesh** (Homebrew)            | `C-s` in zsh           | Smart session manager with fzf picker                 |

Gone (2026-12-17): tmux-yank (tmux 3.8's `copy-command` does it), tmux-fzf-url
(extrakto's URL filter), tmux-fzf (the trees and the key picker),
tmux-nerd-font-window-name (`automatic-rename-format` does it), tmux-notify
(the OSC 133 notifier below).

## Timers and hooks

No shell loops: the background work runs as tmux 3.8 user hooks that re-arm
themselves (`set-hook -R` with `run-shell -d N`), so they end with the server.

- `@status-tick`, every 15 s: `~/.tmux/scripts/status-cache` (git, battery,
  network, music for the bar).  A session change redoes git for that session.
- `@recover-tick`, every 60 s, on the default socket only: `tmux-recover save`.
  After a crash, the first attach shows a message if a save can come back
  (`tmux-recover pending --message`); you run `tmux-recover` yourself.
- Scratch servers that load this config: set `@status-cache-loop on` and
  `@recover-loop on` first, and neither starts.

## Shell commands (OSC 133)

zsh marks its prompts and commands (`~/.config/zsh/tmux-command-status.zsh`);
tmux's `pane-command-started` / `-finished` hooks turn that into the `@cmd_*`
options tmuxel's sidebar reads.  A command that fails leaves `exit N` on its
pane line; one of `@notify-after` seconds (30) or more that ends where you are
not looking sends a notification through Emacs (`~/.tmux/scripts/notify-done`).
Agents are left to their own notifications.

## Theme

The bar has **no palette of its own**. Every colour is an ANSI slot name, and
Emacs refits those slots to whatever theme is active — so the bar changes with
the editor instead of sitting on top of it.

### Why slots

A terminal's colour table holds 256 entries plus a default fg/bg, and only
**slots 0–15 are remappable**. Slots 16–255 are a fixed RGB cube and grey ramp,
and truecolor (`ESC[38;2;R;G;Bm`) names an exact colour and bypasses the table
altogether. This bar used to be written in hex and 256-cube indices
(`231`/`254`/`248`/`240`), which is why it stayed the same eight greys no matter
what the editor did.

`COLORTERM` is dropped under ghostel (see `.zshrc`) so programs emit slot
escapes rather than truecolor and stay remappable.

### The ladder

The four achromatic slots are fitted to *exact* WCAG contrasts against the page,
which makes them a prominence ladder rather than four arbitrary greys:

| rung | contrast vs page | role | was |
|---|---|---|---|
| `default` | 1.0 | the page itself | `#eeeeee` |
| `colour0` | 1.5 | wash | `#e4e4e4` |
| `colour8` | 3.0 | subtle | `#a8a8a8` |
| `colour15` | 5.5 | mid | `#808080` |
| `colour7` | 9.0 | body ink | `#585858` |

A pair's contrast is the **ratio of its two rungs**: `colour7` on `colour0` is
9.0/1.5 = 6.0. Keep text pairs at 3.0 or better. Chromatic slots are
deliberately unused — chrome encodes prominence here, it is not a stoplight.

### Where the fit lives

In [`chiply/.zetta.d`](https://github.com/chiply/.zetta.d):
`zetta-ghostel-apply-ansi-palette` in `modules/tools/ghostel.el`, with the rungs
in `zetta-ghostel-contrast-targets`. **That repo owns these numbers** — changing
a rung there restyles this bar. `docs/ansi-palette.md` there is the full
writeup.

It works outside Emacs too: Emacs writes the palette it fitted as the Ghostty
theme `zetta` (`~/.config/ghostty/themes/zetta`) on every theme change and
tells Ghostty to reload, so the bar is the same sixteen colours in both hosts.

`palette-lint` checks the rule below across the terminal configs and the
programs themselves: it runs each one in a scratch tmux server and lists any
colour that is not a slot.

### Rules for editing

- **Only the windows have a strip and ink.** The machine and place rows are
  separate ribbons, wash and mid, so nothing in them is taken for a tab.
- **No line or block glyphs on the bar** (`│`, `▌`). A font draws them a pixel off
  the row's ground. The powerline slants (U+E0B8–E0BF) are drawn to the cell by
  Ghostty, and in Emacs by `zetta-ghostel--cap-svg`.
- **Only signs Terminus has.** One from a fallback font can make its row a pixel
  taller, and a seam shows between the rows.
- **`colour8` is not a ground**: nothing on it reads better than 3.0. Text on
  `colour15` and `colour7` is the page's colour, through `reverse`.
- **gitmux gets no field of its own.** It carries the most text and wants the
  full 9.0/5.5/3.0 spread rather than the compressed version a tinted field
  leaves, so it is drawn straight on the page.
- **fzf spells terminal-default `-1`**, not `default`. Its `hl`/`hl+` carry
  `bold` because there is no rung above `colour7` to spend on matched
  characters.

### Files

| file | what it draws |
|---|---|
| `.tmux/themes/tomorrow-powerline.tmux` | status bar, pane borders, copy mode, popups, clock |
| `.config/gitmux/gitmux.cfg` | the git segment's three text rungs |
| `.config/fzf/fzfrc` | every fzf: the shell's, fzf-tab's, the tmux popups' |
| `.config/starship.toml` | the shell prompt (the bar's pills and slants) |
| `.config/bat/config` | bat, `cat` and `man` (the `ansi` theme) |

## Files

```
files/.tmux.conf                    # Main config
files/.tmux/themes/tomorrow-powerline.tmux  # The theme (the ladder)
files/.tmux/scripts/keys            # The key sheet (prefix + ?) and picker
files/.tmux/scripts/status-cache    # The bar's slow segments, on a timer
files/.tmux/scripts/agent-rows      # The agent rows of the bar
files/.tmux/scripts/agent-next      # prefix + a
files/.tmux/scripts/notify-done     # Long commands' notifications
files/.local/bin/tmux-recover       # Save and restore, agents too
files/.config/zsh/tmux-command-status.zsh  # OSC 133 marks, @cmd_*
files/.config/gitmux/gitmux.cfg     # Git segment styling
```
