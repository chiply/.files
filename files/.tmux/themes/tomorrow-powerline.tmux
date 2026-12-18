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

# tmux 3.8 colours what a theme leaves unstyled (the trees of PREFIX s
# and w, customize mode, PREFIX q, menus) from ten colour names, in a
# light and a dark set.  Both sets map onto the ladder, so whichever the
# terminal reports looks the same: "red" (active, danger) is ink, the
# other hues mid, the greys wash and subtle.  `theme terminal' sent them
# to the chromatic slots, red, green and blue.  -q: 3.6 has none of these.
set -sq theme detect
set -sq light-theme-black colour0
set -sq dark-theme-black colour0
set -sq light-theme-white colour7
set -sq dark-theme-white colour7
set -sq light-theme-dark-grey colour0
set -sq dark-theme-dark-grey colour0
set -sq light-theme-light-grey colour8
set -sq dark-theme-light-grey colour8
set -sq light-theme-red colour7
set -sq dark-theme-red colour7
set -sq light-theme-magenta colour7
set -sq dark-theme-magenta colour7
set -sq light-theme-yellow colour15
set -sq dark-theme-yellow colour15
set -sq light-theme-green colour15
set -sq dark-theme-green colour15
set -sq light-theme-blue colour15
set -sq dark-theme-blue colour15
set -sq light-theme-cyan colour0
set -sq dark-theme-cyan colour0
# Where a window is smaller than the client (Ghostty and an Emacs buffer
# on one window), the outside is dotted subtle, not in ink (3.8).
set -gq fill-character '#{?is_inside, ,#[fg=colour8]#[acs]~}'

# -- Window styles -----------------------------------------------------------

setw -g window-style "bg=default"
setw -g window-active-style "bg=default"

# -- Pane borders ------------------------------------------------------------

set -g pane-border-style "fg=colour0"
set -g pane-active-border-style "fg=colour7"
set -g pane-border-status top
# The active pane's number is an ink ribbon, the others' are subtle;
# the title is mid and the command subtle, both readable (the command
# was colour0, a 1.5 wash: decoration, not text).  Every colour change
# resets to default first, so no attribute leaks into the next field.
set -g pane-border-format " #{?pane_active,#[fg=colour7]\ue0ba#[reverse#,bold] #{pane_index} #[noreverse#,nobold]\ue0bc,#[fg=colour8] #{pane_index} }#[default,fg=colour15] #{pane_title} #[default,fg=colour8]#{pane_current_command} #{?window_zoomed_flag,#[default#,fg=colour7#,bold#,range=control|8] ZOOM #[norange],}#[default]#{E:@dead}#{E:@cmd-border}#{E:@agent-border}"

# A shell whose last command failed says so, bold ink, until the next one
# ends (OSC 133 marks, tmux 3.8; empty without them).  Not on agents.
set -g @cmd-border "#{?#{||:#{@agent_state},#{pane_command_running}},,#{?#{&&:#{!=:#{pane_command_status},},#{!=:#{pane_command_status},0}},#[fg=colour7#,bold] exit #{pane_command_status} #[default],}}"

# A pane whose program ended stays (remain-on-exit) and says how;
# PREFIX R starts it again.
set -g @dead "#{?pane_dead,#[fg=colour7#,reverse#,bold] EXIT #{?pane_dead_signal,#{pane_dead_signal},#{pane_dead_status}} #[default] ,}"
set -g remain-on-exit-format "#[fg=colour8] exited #{?pane_dead_signal,on signal #{pane_dead_signal},with #{pane_dead_status}} at #{t/f/%H#:%M:pane_dead_time} · PREFIX R starts it again"

# -- Agent state -------------------------------------------------------------
#
# ~/.claude/claude-agent-state.sh sets @agent_state on a coding agent's
# pane (working / blocked / done / idle) -- the herdr/Rex "agent at a
# glance" signal, carried by tmux options because tmux swallows the OSC
# those tools use.  On the ladder, by how much it wants you: blocked is
# an inverse pill, unseen `done' bold body ink, `working' mid, `idle'
# (done and already looked at) subtle.  Commas inside a conditional
# branch are escaped as #, .

# A working agent that has printed nothing for a minute says so: hung, or
# in a long tool (3.8: pane_last_output_time).  It ticks with the bar.
set -g @agent-quiet "#{?#{&&:#{==:#{@agent_state},working},#{e|>=:#{t/d:pane_last_output_time},60}},#[fg=colour7] quiet #{e|/|:#{t/d:pane_last_output_time},60}m #[default],}"
set -g @agent-border "#{?#{==:#{@agent_state},blocked},#[fg=colour7#,reverse#,bold] BLOCKED #[default],#{?#{==:#{@agent_state},done},#[fg=colour7#,bold] done #[default],#{?#{==:#{@agent_state},working},#[fg=colour15] working #[default]#{E:@agent-quiet},#{?#{==:#{@agent_state},idle},#[fg=colour8] idle #[default],}}}}"

# The agents rows (status-format[2..4]) are laid out by
# ~/.tmux/scripts/agent-rows, run from ~/.tmux.conf's hooks: a format
# cannot wrap.  It labels a chip with this: the name an agent gave a
# pane it opened (tmux-pane --name), else the pane title (Claude Code
# sets its task there), else the window name.

set -g @agent-label '#{?#{@spawned_name},#{@spawned_name},#{?#{m:#{host_short}*,#{pane_title}},#{window_name},#{=/28/…:#{E:@win-task}}}}'

# Looking at a finished agent's pane marks it seen (tmuxel does the same
# when its Emacs buffer is selected).
set-hook -g pane-focus-in[70] 'if -F "#{==:#{@agent_state},done}" "set -p @agent_state idle ; set -pF @agent_state_at \"#{T:@now}\" ; run-shell -b ~/.tmux/scripts/agent-rows"'

# -- Status bar ------------------------------------------------------------
#
# Two rows, all plain formats: tmux draws them without running anything,
# so they cost nothing per client (every tmuxel buffer in Emacs is one).
# What a format cannot know -- git, the kubectl context, the VPN,
# Spotify, the battery, the agents' totals -- comes from @sb-* options
# that ~/.tmux/scripts/status-cache and agent-rows fill once for the
# server; an empty option hides its segment.
#
#   row 0  where you are, the agents that want you    now playing, battery, k8s, VPN, date, time
#   row 1  the session, its windows as tabs           SYNC / PREFIX / COPY
#
# Only what is worth a look is there: the battery off the charger, the
# agents when one is blocked or done, now playing on a wide client, the
# date and time outside Emacs (whose own bar has a clock).
#
# Click: the agents jump to the one that wants you most, the session
# lists the sessions, git shows the repository, kubectl opens k9s
# (MouseDown1Status in ~/.tmux.conf).

# Every segment is a ribbon with slanted edges, the diagonal gap between
# two of them being the page.  Sharp and slanted on purpose: the Emacs
# tab bar, right above when tmux runs in an Emacs buffer, is rounded
# pills.  The windows alone have a strip, edge to edge, against the panes
# they switch, and ink: the left end of the rows darkens towards it
# (wash, mid, ink).
#
# The edges are the powerline slants, and nothing else here is a line or
# block glyph: a font draws those a pixel off the row's ground, while
# Ghostty and Emacs (zetta-ghostel--cap-svg) draw the slants themselves,
# exactly one cell big.  Each ribbon has its own edges on the page, so a
# segment can vanish without leaving a broken one behind.
#
#   \ue0ba  a left edge     \ue0bc  a right edge     \ue0bb  a thin divider

set -g status-style "fg=colour7,bg=default"
set -g status-interval 5

# Ribbon ends: l opens, r closes; 0 is wash with ink text, 15 mid with
# the page's own colour for text, which only `reverse' can name.  Subtle
# is no ground: nothing on it reads better than 3.0.
set -g @l0 "#[fg=colour0,bg=default]\ue0ba#[fg=colour7,bg=colour0]"
set -g @r0 "#[nobold,fg=colour0,bg=default]\ue0bc"
set -g @t15 "#[fg=colour15,bg=default,reverse]"
set -g @l15 "#[fg=colour15,bg=default]\ue0ba#{E:@t15}"
set -g @r15 "#[nobold,noreverse,fg=colour15,bg=default]\ue0bc"

# A low battery off the charger steps up to ink.
set -g @seg-np "#{E:@l0} #{@sb-np} #{E:@r0}"
set -g @seg-batt "#{?#{@sb-batt-low},#[fg=colour7#,bg=default]\ue0ba#[fg=colour0#,bg=colour7#,bold] #{@sb-batt} #[nobold#,fg=colour7#,bg=default]\ue0bc,#{E:@l0} #{@sb-batt} #{E:@r0}}"
# Times go through T:, not E:: only T: applies strftime.
set -g @seg-date "#{E:@l0} \uf073 %a %d %b #{E:@r0}"
set -g @seg-time "#{E:@l0}#[bold] %H:%M "

# The agents that want you, in every session: blocked (ink, with how
# long the first of them has waited) and done but not looked at (wash).
# agent-rows keeps the totals; the age is worked out here, so it ticks.
set -g @now "%s"
set -g @blocked-for "#{e|-|:#{T:@now},#{@sb-blocked-at}}"
set -g @blocked-age "#{?#{e|<|:#{E:@blocked-for},60},now,#{?#{e|<|:#{E:@blocked-for},3600},#{e|/|:#{E:@blocked-for},60}m,#{e|/|:#{E:@blocked-for},3600}h}}"
set -g @seg-agents "#[range=user|agents]\
#{?#{@sb-blocked},#[fg=colour7#,bg=default]\ue0ba#[reverse#,bold] \uf06a #{@sb-blocked} blocked · #{E:@blocked-age} #[noreverse#,nobold]\ue0bc,}\
#{?#{@sb-done},#{E:@l0} \uf00c #{@sb-done} done #{E:@r0},}#[norange]"
# Inside Emacs: tmuxel's sessions.
set -g @in-emacs "#{m:_tmuxel_*,#{session_name}}"
set -g @seg-dir "#{E:@t15}#[bold] \uf07c #{=/-40/…:#{s|^$HOME|~|:pane_current_path}} #{E:@r15}"
# Darker than the wash of the strip right below them.
set -g @seg-k8s "#[range=user|k8s]#{E:@l15} \U000F10FE #{@sb-k8s} #{E:@r15}#[norange]"
set -g @seg-vpn "#{E:@l15} \U000F183E #{@sb-vpn} #{E:@r15}"

# Git has no ribbon: it carries the most text, in three rungs of its own
# that need the whole contrast of the page.
set -g status-format[0] "\
#[align=left]#{E:@seg-dir}#[range=user|git]#{?#{@sb-git}, #{@sb-git},}#[norange default] #{E:@seg-agents}\
#[align=right]#{?#{&&:#{@sb-np},#{e|>=:#{client_width},170}},#{E:@seg-np},}\
#{?#{@sb-batt},#{E:@seg-batt},}#{?#{@sb-k8s},#{E:@seg-k8s},}#{?#{@sb-vpn},#{E:@seg-vpn},}\
#{?#{E:@in-emacs},,#{T:@seg-date}#{T:@seg-time}}"

# What a window is called.  One running an agent whose name tmux made up
# (they would all read "claude.exe") goes by the agent's task, which is
# its pane title less the leading mark; a name you gave wins.  The mark
# before it is the agent's state: blocked, done or working.  Idle has
# none, since most are.
set -g @win-task "#{s|^[^a-zA-Z0-9 ]+ ||:pane_title}"
set -g @win-name "#{?#{&&:#{@agent_state},#{&&:#{automatic-rename},#{!=:#{m:#{host_short}*,#{pane_title}},1}}},#{E:@win-task},#{window_name}}"
set -g @win-mark "#{?#{==:#{@agent_state},blocked},\uf06a ,#{?#{==:#{@agent_state},done},\uf00c ,#{?#{==:#{@agent_state},working},\uf111 ,}}}"

# Names share the row: each gets its part of the width, 8 to 24 columns,
# and the current one 10 more.
set -g @win-share "#{e|-|:#{e|/|:#{e|-|:#{client_width},24},#{session_windows}},7}"
set -g @win-cap "#{?#{e|<|:#{E:@win-share},8},8,#{?#{e|>|:#{E:@win-share},24},24,#{E:@win-share}}}"

# On the strip a subtle index would be too faint: it is mid there, and
# ink on the window you were in before (PREFIX b goes back to it).  An
# agent that is blocked or done, and a bell, make the name bold.
# The current tab is ink, a ribbon like the others.  Beside it the
# divider is a blank: its own edges do that.
set -g window-status-separator "#[fg=colour8,bg=colour0]#{?#{||:#{window_active},#{next_window_active}},,\ue0bb}"
set -g window-status-format "\
#{?window_last_flag,#[fg=colour7#,bg=colour0#,bold],#[fg=colour15#,bg=colour0]} #I #[nobold]\
#{?#{||:#{window_bell_flag},#{||:#{==:#{@agent_state},blocked},#{==:#{@agent_state},done}}},#[fg=colour7#,bold],#[fg=colour7]}\
#{E:@win-mark}#{=/#{E:@win-cap}/…:#{E:@win-name}}#{?window_bell_flag, \uf0f3,}#[nobold] "
set -g window-status-current-format "\
#[fg=colour7,bg=colour0]\ue0ba#[fg=colour7,bg=default,reverse,bold] #I \
#{E:@win-mark}#{=/#{e|+|:#{E:@win-cap},10}/…:#{E:@win-name}}#{?window_zoomed_flag, \uf531,} \
#[nobold,noreverse,fg=colour7,bg=colour0]\ue0bc"

# The session heads the strip.  SYNC (typing into every pane), PREFIX and
# COPY show at the far end, only while they are on, where they do not push the tabs along.
set -g @seg-session "#[range=user|sessions]#[fg=colour7,bg=default,reverse,bold] \uf489 #{?session_grouped,#{session_group},#S} #[nobold,noreverse,fg=colour7,bg=colour0]\ue0bc#[norange]"
# Only copy and view mode get a sign: 3.8 makes the trees and PREFIX q
# modes too, and those show themselves.
set -g @seg-mode "#{?pane_synchronized,#[fg=colour7#,bg=colour0]\ue0ba#[fg=colour0#,bg=colour7#,bold] SYNC #[nobold#,fg=colour7#,bg=colour0]\ue0bc,}#{?client_prefix,#[fg=colour7#,bg=colour0]\ue0ba#[fg=colour0#,bg=colour7#,bold] PREFIX ,#{?#{m/r:^(copy|view)-mode$,#{pane_mode}},#[fg=colour15#,bg=colour0]\ue0ba#[fg=colour0#,bg=colour15#,bold] #{?#{==:#{pane_mode},view-mode},VIEW,COPY} ,}}#[nobold]"

set -g status-format[1] "\
#[fill=colour0,bg=colour0,align=left]#{E:@seg-session}\
#[list=on align=left]#[list=left-marker]#[fg=colour7,bg=colour0]‹#[list=right-marker]#[fg=colour7,bg=colour0]›#[list=on]\
#{W:#[range=window|#{window_index}]#{T:window-status-format}#[norange]#{?loop_last_flag,,#{E:window-status-separator}},\
#[range=window|#{window_index} list=focus]#{T:window-status-current-format}#[norange list=on]#{?loop_last_flag,,#{E:window-status-separator}}}\
#[nolist align=right bg=colour0]#{E:@seg-mode}"

# -- Messages and the command prompt ---------------------------------------
#
# tmux's defaults are a yellow bar; tmux-powerline used to overwrite
# them, and with it gone they would come back.  A message is an inverse
# pill, the command prompt the reverse of that, so typing reads apart
# from being told something.

set -g message-style "fg=colour0,bg=colour7,bold"
set -g message-command-style "fg=colour7,bg=colour0,bold"
# tmux 3.7: a message or prompt is a slanted ribbon over the left of the
# top row, not a bar across all of it, so the rest stays readable.
# Its caps are on `terminal', the page: `default' here is the message's.
# (-q, here and below: 3.6 has none of these options.)
set -gq message-format "#[align=left]#{?#{command_prompt},#[fg=colour0],#[fg=colour7]}#[bg=terminal]\ue0ba#[#{?#{command_prompt},#{E:message-command-style},#{E:message-style}}] #{message} #[nobold]#{?#{command_prompt},#[fg=colour0],#[fg=colour7]}#[bg=terminal]\ue0bc"
set -g prompt-cursor-colour colour7

# -- Menus -------------------------------------------------------------------
#
# Mouse menus and command palettes: tmux's selected item is yellow.

set -g menu-style "fg=colour7,bg=default"
set -g menu-selected-style "fg=colour0,bg=colour7,bold"
set -g menu-border-style "fg=colour8"
set -g menu-border-lines rounded

# -- PREFIX q pane numbers ---------------------------------------------------

# The big numbers are mid, the active one ink; colour8 is never a ground.
# 3.8 draws PREFIX q as a mode and takes a format: an agent's pane says
# its state and task.
set -g display-panes-colour colour15
set -g display-panes-active-colour colour7
set -gq display-panes-format '#[align=centre]#{?@agent_state,#{@agent_state} · #{E:@agent-label},#{pane_current_command}}'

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
# tmux 3.7/3.8: the cursor's line in copy mode on the wash, line numbers
# (off until asked for, `L' in copy mode) subtle, scrollbars only in
# copy mode and drawn over the pane, which keeps its width.
set -gq copy-mode-current-line-style "bg=colour0"
set -gq copy-mode-line-number-style "fg=colour8"
set -gq copy-mode-current-line-number-style "fg=colour7,bold"
set -gq pane-scrollbars modal
set -gq pane-scrollbars-style "fg=colour8,bg=default,width=1,pad=0"
set -gq switch-mode-match-style "fg=colour7,bold,underscore"

# -- Popups ------------------------------------------------------------------

set -g popup-style "bg=default"
# Subtle, not a wash: a colour0 border all but vanished.
set -g popup-border-style "fg=colour8"
set -g popup-border-lines rounded

# -- Clock -------------------------------------------------------------------

set -g clock-mode-colour "colour7"
set -g clock-mode-style 24
