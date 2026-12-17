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

| Key                   | Action                           |
|-----------------------|----------------------------------|
| `h` / `j` / `k` / `l` | Select pane (vim-style)          |
| `M-Arrow`             | Select pane (no prefix)          |
| `S-Left` / `S-Right`  | Previous/next window (no prefix) |
| `C-Tab` / `C-S-Tab`   | Next/previous window (no prefix) |

### Panes & Windows

| Key                   | Action                        |
|-----------------------|-------------------------------|
| `\|`                  | Split horizontal (keeps cwd)  |
| `-`                   | Split vertical (keeps cwd)    |
| `c`                   | New window (keeps cwd)        |
| `H` / `J` / `K` / `L` | Resize pane by 5 (repeatable) |
| `>` / `<`             | Swap pane down/up             |

### Sessions

| Key   | Action                           |
|-------|----------------------------------|
| `S`   | Create/attach session by name    |
| `X`   | Kill session (with confirmation) |
| `C-s` | Choose session tree              |
| `T`   | Sesh picker (popup)              |
| `C-s` | Sesh picker (no prefix)          |

### Utility

| Key | Action            |
|-----|-------------------|
| `r` | Reload config     |
| `b` | Toggle status bar |
| `R` | Start a dead pane's program again |
| `D` | Pane lines off / on (softer panes) |

## Plugins

Managed by [TPM](https://github.com/tmux-plugins/tpm). Install with `prefix + I`, update with `prefix + U`.

| Plugin                         | Key                    | Description                                           |
|--------------------------------|------------------------|-------------------------------------------------------|
| **tmux-yank**                  | `y` (copy mode)        | System clipboard integration                          |
| **tmux-recover** (ours)       | `prefix + C-s`         | Saves every minute; `tmux-recover` restores, agents too |
| **tmux-fingers** (Homebrew)    | `prefix + f` / `C-f`   | Hints to copy (Shift pastes, Ctrl opens); jump mode   |
| **extrakto**                   | `prefix + Tab`         | fzf search through scrollback, insert or copy (`C-y`) |
| **tmux-fzf-url**               | `prefix + u`           | Find and open URLs from scrollback                    |
| **tmux-fzf**                   | `prefix + F`           | fzf menus for sessions, windows, panes, and commands  |
| **tmux-nerd-font-window-name** | —                      | Nerd font icons in window names                       |
| **tmux-fuzzback**              | `prefix + /`           | fzf fuzzy search through scrollback buffer            |
| **tmux-notify**                | —                      | Desktop notification when a long command finishes     |
| **sesh**                       | `C-s` / `prefix + T`   | Smart session manager with fzf picker                 |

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

It works outside Emacs too: the standalone Ghostty app is configured on
*Zenbones Light*, the same theme ghostel refits, so the bar reads as the same
palette in both hosts — fitted in one, raw in the other.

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
| `.tmux.conf` | the fzf popup theme |

## Files

```
files/.tmux.conf                    # Main config
files/.tmux/themes/                 # Theme files
files/.tmux/scripts/keys            # The key sheet (prefix + ?)
files/.config/tmux-powerline/       # Powerline segment config
files/.config/gitmux/gitmux.cfg     # Git segment styling
```
