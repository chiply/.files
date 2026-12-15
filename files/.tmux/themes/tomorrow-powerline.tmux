# ============================================================================
# Zetta ladder - Pane, Window & UI styles
# ============================================================================
# Every tmux colour: the status bar, pane borders, window bg, messages,
# menus, popups, copy mode.
#
# Every colour here is an ANSI SLOT, never a hex value.  Slots 0-15 are the
# only part of the terminal's colour table that is remappable, and Emacs
# refits them to the current brushup page on every theme change
# (`zetta-ghostel-apply-ansi-palette', see modules/tools/ghostel.el).  Hex --
# and the 16-255 cube, which is just as fixed -- pins tmux to one theme and
# is why this bar used to sit on the page like a decal.  This is the same
# move as ~/.claude/themes/zetta.json, which is ansi:-only for the reason.
#
# The four achromatic slots are fitted to EXACT WCAG contrasts against the
# page, so they are a prominence ladder rather than four greys:
#
#   default   1.0   the page itself
#   colour0   1.5   a wash, barely off the page
#   colour8   3.0   subtle -- comment weight
#   colour15  5.5   mid
#   colour7   9.0   body ink, the strongest step
#
# Read a pair's contrast as the ratio of its two rungs: colour7 on colour0
# is 9.0/1.5 = 6.0.  Anything below ~3 is decoration, not text.
#
# Chromatic slots are deliberately unused: chrome encodes prominence on the
# ink ladder here, it is not a stoplight.
# ============================================================================

# -- Window styles -----------------------------------------------------------

setw -g window-style "bg=default"
setw -g window-active-style "bg=default"

# -- Pane borders ------------------------------------------------------------

set -g pane-border-style "fg=colour0"
set -g pane-active-border-style "fg=colour7"
set -g pane-border-status top
# The active pane's number is an inverse pill, the others' are subtle;
# the title is mid and the command subtle, both readable (the command
# was colour0, a 1.5 wash: decoration, not text).  Every colour change
# resets to default first, so no attribute leaks into the next field.
set -g pane-border-format " #{?pane_active,#[fg=colour7#,reverse#,bold] #{pane_index} ,#[fg=colour8] #{pane_index} }#[default,fg=colour15] #{pane_title} #[default,fg=colour8]#{pane_current_command} #{?window_zoomed_flag,#[default#,fg=colour7#,bold] ZOOM ,}#[default]#{E:@agent-border}"

# -- Agent state -------------------------------------------------------------
#
# ~/.claude/claude-agent-state.sh sets @agent_state on a coding agent's
# pane (working / blocked / done / idle) -- the herdr/Rex "agent at a
# glance" signal, carried by tmux options because tmux swallows the OSC
# those tools use.  On the ladder, by how much it wants you: blocked is
# an inverse pill, unseen `done' bold body ink, `working' mid, `idle'
# (done and already looked at) subtle.  Commas inside a conditional
# branch are escaped as #, .

set -g @agent-border "#{?#{==:#{@agent_state},blocked},#[fg=colour7#,reverse#,bold] BLOCKED #[default],#{?#{==:#{@agent_state},done},#[fg=colour7#,bold] done #[default],#{?#{==:#{@agent_state},working},#[fg=colour15] working #[default],#{?#{==:#{@agent_state},idle},#[fg=colour8] idle #[default],}}}}"

# The agents rows (status-format[1..4]) are laid out by
# ~/.tmux/scripts/agent-rows, run from ~/.tmux.conf's hooks: a format
# cannot wrap.  It labels a chip with this: the name an agent gave a
# pane it opened (tmux-pane --name), else the pane title (Claude Code
# sets its task there), else the window name.

set -g @agent-label '#{?#{@spawned_name},#{@spawned_name},#{?#{m:#{host_short}*,#{pane_title}},#{window_name},#{=/28/…:pane_title}}}'

# Looking at a finished agent's pane marks it seen (tmuxel does the same
# when its Emacs buffer is selected).
set-hook -g pane-focus-in[70] 'if -F "#{==:#{@agent_state},done}" "set -p @agent_state idle ; run-shell -b ~/.tmux/scripts/agent-rows"'

# -- Status bar ------------------------------------------------------------
#
# What tmux-powerline drew, as plain formats: tmux draws it with no
# processes, so it costs nothing per client (every tmuxel buffer in
# Emacs is one).  What a format cannot know -- git, the kubectl context,
# the VPN, Spotify, the battery -- ~/.tmux/scripts/status-cache puts in
# @sb-* options, once for the server (~/.tmux.conf runs it); an empty
# option hides its segment.
#
# Blocks on the ladder, stepping away from the anchor at each end (ink
# at the outer edge, page at the inner), as the powerline theme had them:
#
#   left    session  ink pill     mode  mid      git  on the page
#           k8s      subtle       vpn   wash
#   right   pwd      wash         np    subtle   battery  mid   host  ink pill
#
# Each block opens with a space in its own colour, which is how the old
# separators came out (their glyphs had been lost to spaces).

set -g status-style "fg=colour7,bg=default"
set -g status-justify centre
set -g status-interval 5
set -g status-left-length 100
set -g status-right-length 120

set -g status-left "\
#[fg=colour0,bg=colour7,bold] #{?session_grouped,#{session_group},#S}:#I.#P #[nobold]\
#[fg=colour0,bg=colour15]  #{?client_prefix,PREFIX,#{?pane_in_mode,COPY,NORMAL}} \
#[default]#{?#{@sb-git}, #{@sb-git} ,}\
#{?#{@sb-k8s},#[fg=colour7#,bg=colour8]  \U000F10FE #{@sb-k8s} ,}\
#{?#{@sb-vpn},#[fg=colour7#,bg=colour0]  \U000F183E #{@sb-vpn} ,}\
#[default] "

set -g status-right "\
#[fg=colour7,bg=colour0]  #{=/-30/…:#{s|^$HOME|~|:pane_current_path}} \
#{?#{@sb-np},#[fg=colour7#,bg=colour8]  #{@sb-np} ,}\
#{?#{@sb-batt},#[fg=colour0#,bg=colour15]  #{@sb-batt} ,}\
#[fg=colour0,bg=colour7,bold]  #h "

# Windows: the current one an ink pill, the rest body ink on the page.
set -g window-status-separator ""
set -g window-status-style "fg=colour7,bg=default"
set -g window-status-current-style "fg=colour0,bg=colour7"
set -g window-status-format "  #I#{?window_flags,#F,}:#W "
set -g window-status-current-format "  #I:#W  "

# -- Messages and the command prompt ---------------------------------------
#
# tmux's defaults are a yellow bar; tmux-powerline used to overwrite
# them, and with it gone they would come back.  A message is an inverse
# pill, the command prompt the reverse of that, so typing reads apart
# from being told something.

set -g message-style "fg=colour0,bg=colour7,bold"
set -g message-command-style "fg=colour7,bg=colour0,bold"
set -g prompt-cursor-colour colour7

# -- Menus -------------------------------------------------------------------
#
# Mouse menus and command palettes: tmux's selected item is yellow.

set -g menu-style "fg=colour7,bg=default"
set -g menu-selected-style "fg=colour0,bg=colour7,bold"
set -g menu-border-style "fg=colour8"
set -g menu-border-lines rounded

# -- PREFIX q pane numbers ---------------------------------------------------

set -g display-panes-colour colour8
set -g display-panes-active-colour colour7

# -- Mode (copy mode highlight) ---------------------------------------------
#
# Three rungs, so the match you are ON stays apart from the selection and
# from the matches you are not on.  The old palette spent #555555 on the
# selection and #333333 on the current match, two steps that the fitted
# ladder has no room to keep apart at the top; taking the selection down to
# mid buys the distinction back.

set -g mode-style "bg=colour15,fg=colour0,bold"
set -g copy-mode-current-match-style "bg=colour7,fg=colour0,bold"
set -g copy-mode-match-style "bg=colour0,fg=colour7"
# The mark (copy mode's `X'), red by default.
set -g copy-mode-mark-style "bg=colour0,fg=colour7,bold"

# -- Popups ------------------------------------------------------------------

set -g popup-style "bg=default"
# Subtle, not a wash: a colour0 border all but vanished.
set -g popup-border-style "fg=colour8"
set -g popup-border-lines rounded

# -- Clock -------------------------------------------------------------------

set -g clock-mode-colour "colour7"
set -g clock-mode-style 24
