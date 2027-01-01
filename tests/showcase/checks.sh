# shellcheck shell=bash
# Checks in the nested session of tests/showcase/make.sh (`make.sh --check [name …]`), for what only a
# real Hyprland shows: layer stacking over a fullscreen window, clicks across monitors. One function
# per check; each prints "check <name>: ok" or "check <name>: FAIL <why>" and returns 1 on a failure.
# Helpers (make.sh): surface, ipc, hy, pixel, and $CLICK (click.c: `$CLICK x y` clicks, `$CLICK x y
# move` only moves). Outputs: DEMO-LEFT (x 0), DEMO-CENTRE (x 1920), DEMO-RIGHT (x 3840), 1920 × 1200.

CHECKS="bar_fullscreen bar_size_crisp bar_restart_fullscreen bar_one_popout settings_below_bar power_fullscreen clipboard_fullscreen overview_fullscreen overview_keys overview_last_gone overview_drag switcher_fullscreen switcher_window_closes launcher_fullscreen desktop_fullscreen surfaces_escape surfaces_show surfaces_open notif_group_motion notif_arrive_motion notif_grouping notif_list_unblocked notif_water_buttons notif_comes_along lock_contrast power_monitor_gone dock_item_leaves dock_follows_focus dock_switch_quiet dock_click_over_search window_move_quiet workspace_dots_slide popout_idle landing_idle surfaces_answer displays_layout_swap scratchpad_keys zoom_keys task_focus claude_sessions pick_up pick_up_ask runtime_errors"

fail() {
	echo "check $1: FAIL $2"
	return 1
}
# The layer namespaces on an output, one line. Not drift-privacy-frames: the invisible dot Drift keeps on
# a monitor for a second after a capture of it (CaptureFrames.qml), here pixel()'s own grim.
names_on() { hyprctl layers -j | jq -r --arg m "$1" '.[$m].levels[][] | .namespace | select(. != "drift-privacy-frames")' | sort | xargs; }
# The namespaces in the first list that the second lacks.
added() { comm -23 <(tr ' ' '\n' <<<"$1" | sort) <(tr ' ' '\n' <<<"$2" | sort) | xargs; }
# A solid colour picture shown fullscreen by mpv on an output: color_window <output> <rrggbb> <app id>.
color_window() {
	ffmpeg -loglevel error -y -f lavfi -i "color=0x$2:s=640x480" -frames:v 1 "$WORK/$3.png"
	hy "hl.dsp.focus({ monitor = \"$1\" })"
	# --keepaspect=no: the colour fills the whole window. Letterboxed, its edges moved with the bar's
	# height, and a column the checks read fell on the edge (x 1600 was the last green one).
	mpv --no-config --no-audio --no-osc --keepaspect=no --keep-open=yes --image-display-duration=inf --title="$3" \
		--wayland-app-id="$3" "$WORK/$3.png" >/dev/null 2>&1 &
	sleep 2
}
# The colour windows earlier checks left open: they tile the monitor with the next check's window
# (whose edge and clicks then fall elsewhere) and are apps in the dock.
close_colour_windows() {
	pkill -f -- "--wayland-app-id=check-" && sleep 1
	return 0
}
fullscreen_of() { hyprctl clients -j | jq -r --arg c "$1" '.[] | select(.class == $c) | .fullscreen'; }

# A popout opened by a click in one monitor's bar leaves the other monitors' layers alone: a
# fullscreen window there stays in front of that monitor's bar. A click on another monitor
# still closes the popout, and does not reach the app there.
bar_fullscreen() {
	local n=bar_fullscreen before_left before_right red
	red=$(left_fullscreen)
	[ -n "$red" ] || { fail $n "no fullscreen window over the left bar: $(pixel 960 20)"; return 1; }
	before_left=$(names_on DEMO-LEFT)
	before_right=$(names_on DEMO-RIGHT)
	# The centre bar's middle: the clock opens its popout.
	"$CLICK" 2880 20
	layer_within DEMO-CENTRE drift-bar-popout 30 || { fail $n "the click in the centre bar opened no popout"; return 1; }
	local new
	new=$(added "$(names_on DEMO-LEFT)" "$before_left")
	[ -z "$new" ] || { fail $n "the left monitor got layers: $new"; return 1; }
	new=$(added "$(names_on DEMO-RIGHT)" "$before_right")
	[ -z "$new" ] || { fail $n "the right monitor got layers: $new"; return 1; }
	[ "$(pixel 960 20)" = "$red" ] || { fail $n "the left bar shows over the fullscreen window: $(pixel 960 20)"; return 1; }
	"$CLICK" 960 600 move
	sleep 0.8
	names_on DEMO-CENTRE | grep -qw drift-bar-popout || { fail $n "moving the pointer to another monitor closed the popout"; return 1; }
	"$CLICK" 960 600
	layer_within DEMO-CENTRE drift-bar-popout 30 gone || { fail $n "a click on the left monitor left the popout open"; return 1; }
	[ "$(fullscreen_of check-full)" = 2 ] || { fail $n "the fullscreen window lost fullscreen: $(fullscreen_of check-full)"; return 1; }
	[ "$(pixel 960 20)" = "$red" ] || { fail $n "the left bar shows over the fullscreen window after the popout closed"; return 1; }
	echo "check $n: ok"
}

# One popout at a time, whatever monitor. One opened in the centre bar closes the left bar's,
# by a click on the pill and by `bar popout` for the focused monitor.
bar_one_popout() {
	local n=bar_one_popout
	hy 'hl.dsp.focus({ monitor = "DEMO-LEFT" })'
	ipc bar bar popout notifications
	layer_within DEMO-LEFT drift-bar-popout 30 || { fail $n "bar popout opened nothing on the left monitor"; return 1; }
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	ipc bar bar popout notifications
	layer_within DEMO-CENTRE drift-bar-popout 30 || { fail $n "bar popout opened nothing on the centre monitor"; return 1; }
	layer_within DEMO-LEFT drift-bar-popout 30 gone || { fail $n "after bar popout on the centre monitor the left one is still open"; return 1; }
	ipc bar bar popout notifications
	layer_within DEMO-CENTRE drift-bar-popout 30 gone || { fail $n "bar popout again did not close the centre one"; return 1; }
	# The same with the left one opened by IPC and the centre one by a click on its clock.
	hy 'hl.dsp.focus({ monitor = "DEMO-LEFT" })'
	ipc bar bar popout notifications
	layer_within DEMO-LEFT drift-bar-popout 30 || { fail $n "bar popout opened nothing on the left monitor (2)"; return 1; }
	"$CLICK" 2880 20
	layer_within DEMO-LEFT drift-bar-popout 30 gone || { fail $n "a click in the centre bar left the left one open"; return 1; }
	names_on DEMO-CENTRE | grep -qw drift-bar-popout && "$CLICK" 2880 20
	layer_within DEMO-CENTRE drift-bar-popout 30 gone
	echo "check $n: ok"
}

# A bar that maps while a window on its monitor is fullscreen stays out of it, as if it had
# been there before: restarted (a crash, `drift update`) and reloaded (`drift reload`).
bar_restart_fullscreen() {
	local n=bar_restart_fullscreen red
	red=$(left_fullscreen)
	[ -n "$red" ] || { fail $n "no fullscreen window over the left bar: $(pixel 960 20)"; return 1; }
	pkill -f -- "$TREE/surfaces/bar/shell.qml"
	sleep 1
	surface bar
	layer_within DEMO-CENTRE drift-bar 100 || { fail $n "the restarted bar is missing on the centre monitor"; return 1; }
	# Its layers are there: what must not happen (drawn over the fullscreen window) has had a second.
	sleep 1
	[ "$(pixel 960 20)" = "$red" ] || { fail $n "the restarted bar shows over the fullscreen window: $(pixel 960 20)"; return 1; }
	qs -p "$TREE/surfaces/bar/shell.qml" ipc call drift reload >/dev/null 2>&1
	sleep 4
	[ "$(pixel 960 20)" = "$red" ] || { fail $n "the reloaded bar shows over the fullscreen window: $(pixel 960 20)"; return 1; }
	echo "check $n: ok"
}

# Drift Settings (class drift-settings, a centred float: hypr/drift/rules.lua) opens below the
# bar on a 1920 × 1080 and a 1280 × 800 monitor, never under it, and inside the screen.
settings_below_bar() {
	local n=settings_below_bar out ok=0 mon win top bottom
	for out in DEMO-FHD DEMO-SMALL DEMO-LAPTOP; do
		hyprctl output create headless "$out" >/dev/null
	done
	sleep 2
	for out in DEMO-FHD DEMO-SMALL DEMO-LAPTOP; do
		hy "hl.dsp.focus({ monitor = \"$out\" })"
		sleep 0.5
		QS_APP_ID=drift-settings surface settings
		win=""
		for _ in $(seq 40); do
			win=$(hyprctl clients -j | jq -c '.[] | select(.class == "drift-settings")')
			[ -n "$win" ] && break
			sleep 0.25
		done
		sleep 1
		win=$(hyprctl clients -j | jq -c '.[] | select(.class == "drift-settings")')
		mon=$(hyprctl monitors -j | jq -c --arg m "$out" '.[] | select(.name == $m)')
		if [ -z "$win" ]; then
			fail $n "no settings window on $out"
			ok=1
		else
			# The bar's reserved zone ends at the monitor's top plus reserved[1].
			top=$(jq -n --argjson m "$mon" '$m.y + $m.reserved[1]')
			bottom=$(jq -n --argjson m "$mon" '$m.y + ($m.height / $m.scale | floor)')
			read -r wy wh <<<"$(jq -r '"\(.at[1]) \(.size[1])"' <<<"$win")"
			echo "check $n: $out bar ends at $top, window $wy..$((wy + wh)), screen ends at $bottom"
			if [ "$wy" -lt "$top" ]; then
				fail $n "on $out the bar covers the window's top ($wy < $top)"
				ok=1
			elif [ $((wy + wh)) -gt "$bottom" ]; then
				fail $n "on $out the window runs off the screen ($((wy + wh)) > $bottom)"
				ok=1
			fi
		fi
		ipc settings settings close
		sleep 1
	done
	for out in DEMO-FHD DEMO-SMALL DEMO-LAPTOP; do
		hyprctl output remove "$out" >/dev/null
	done
	[ $ok = 0 ] && echo "check $n: ok"
	return $ok
}

# A fullscreen red window on the left monitor (once; later checks reuse it), then the focus and the
# pointer back on the centre one. Prints the red as pixel() reads it, or nothing when it is not there.
left_fullscreen() {
	if [ -z "$(fullscreen_of check-full)" ]; then
		color_window DEMO-LEFT 0000ff check-under
		color_window DEMO-LEFT ff0000 check-full
		hy 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set" })'
		sleep 1
	fi
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	"$CLICK" 2880 600 move
	until_ok 20 red_at 960 20 && pixel 960 20
}
red_at() { case $(pixel "$1" "$2") in "253 0 0" | "255 0 0") return 0 ;; esac; return 1; }
# Whether layer namespace $2 is on output $1 within $3 tenths of a second ($4 = gone: until it is not).
# Whether a command holds within $1 tenths of a second (it runs every 0.1 s): until_ok <tenths> <cmd …>.
# A check waits for what it checks: a fixed sleep before it flakes on a busy machine.
until_ok() {
	local n=$1
	shift
	for _ in $(seq "$n"); do
		"$@" && return 0
		sleep 0.1
	done
	"$@"
}
# Whether a surface's instance answers IPC (it has started): ipc_up <surface>.
ipc_up() { qs -p "$TREE/surfaces/$1/shell.qml" ipc show >/dev/null 2>&1; }
monitor_up() { hyprctl monitors -j | grep -q "\"$1\""; }
layer_within() {
	for _ in $(seq "$3"); do
		if names_on "$1" | grep -qw "$2"; then [ "${4:-}" != gone ] && return 0; else [ "${4:-}" = gone ] && return 0; fi
		sleep 0.1
	done
	return 1
}

# A surface that holds the keyboard on one monitor (kit's Overlay: power menu, clipboard, the
# prompts; the overview on the pointer's monitor, the switcher) maps nothing on the other monitors,
# where it would stand over a fullscreen app; a click there still closes it, and the window there
# stays fullscreen. outside_check <check name> <layer namespace> <open command> <close command>.
outside_check() {
	local n=$1 ns=$2 open=$3 close=$4 red before_left before_right new
	red=$(left_fullscreen)
	[ -n "$red" ] || { fail $n "no fullscreen window over the left bar: $(pixel 960 20)"; return 1; }
	before_left=$(names_on DEMO-LEFT)
	before_right=$(names_on DEMO-RIGHT)
	$open
	layer_within DEMO-CENTRE "$ns" 30 || { fail $n "$open opened nothing on the centre monitor"; return 1; }
	sleep 1
	new=$(added "$(names_on DEMO-LEFT)" "$before_left")
	[ -z "$new" ] || { fail $n "the left monitor got layers: $new"; $close; sleep 1; return 1; }
	new=$(added "$(names_on DEMO-RIGHT)" "$before_right")
	[ -z "$new" ] || { fail $n "the right monitor got layers: $new"; $close; sleep 1; return 1; }
	[ "$(pixel 960 20)" = "$red" ] || { fail $n "the left bar shows over the fullscreen window: $(pixel 960 20)"; return 1; }
	"$CLICK" 960 600 move
	sleep 0.8
	names_on DEMO-CENTRE | grep -qw "$ns" || { fail $n "moving the pointer to another monitor closed it"; return 1; }
	"$CLICK" 960 600
	layer_within DEMO-CENTRE "$ns" 30 gone || { fail $n "a click on the left monitor left it open"; $close; sleep 1; return 1; }
	[ "$(fullscreen_of check-full)" = 2 ] || { fail $n "the fullscreen window lost fullscreen: $(fullscreen_of check-full)"; return 1; }
	[ "$(pixel 960 20)" = "$red" ] || { fail $n "the left bar shows over the fullscreen window after it closed"; return 1; }
	echo "check $n: ok"
}
power_fullscreen() {
	surface power
	until_ok 50 ipc_up power
	outside_check power_fullscreen drift-power "ipc power power toggle" "ipc power power close"
}
clipboard_fullscreen() {
	surface clipboard
	until_ok 50 ipc_up clipboard
	outside_check clipboard_fullscreen drift-clipboard "ipc clipboard clipboard toggle" "ipc clipboard clipboard close"
}
# The overview on the pointer's monitor only ("All monitors" maps it on every one, on purpose).
overview_fullscreen() {
	python3 - "$XDG_CONFIG_HOME/drift/settings.json" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
d.setdefault("driftOverview", {})["monitors"] = "focused"
open(p, "w").write(json.dumps(d, indent=2))
PY
	surface overview
	until_ok 50 ipc_up overview
	outside_check overview_fullscreen drift-overview "ipc overview overview toggle" "ipc overview overview close"
}
# Two windows on the centre monitor: with none or one there the switcher shows no panel.
switcher_fullscreen() {
	color_window DEMO-CENTRE 00ff00 check-one
	color_window DEMO-CENTRE ffff00 check-two
	surface switcher
	until_ok 50 ipc_up switcher
	outside_check switcher_fullscreen drift-switcher "ipc switcher switcher next" "ipc switcher switcher close"
}
# A window that closes while the switcher is up loses its card and the pick moves on. Three
# windows on the centre monitor (MRU c, b, a), Alt+Tab picks b, b closes, Enter (commit) must focus a.
# Before the fix the list was read once: b kept its card and the pick, and commit focused nothing.
switcher_window_closes() {
	local n=switcher_window_closes got
	close_colour_windows
	color_window DEMO-CENTRE 2060a0 check-sw-a
	color_window DEMO-CENTRE a06020 check-sw-b
	color_window DEMO-CENTRE 20a060 check-sw-c
	surface switcher
	until_ok 50 ipc_up switcher
	ipc switcher switcher next
	layer_within DEMO-CENTRE drift-switcher 30 || { fail $n "Alt+Tab opened nothing on the centre monitor"; return 1; }
	sleep 1
	pkill -f -- "--wayland-app-id=check-sw-b"
	until_ok 30 bash -c '! hyprctl clients -j | grep -q check-sw-b'
	sleep 0.5
	names_on DEMO-CENTRE | grep -qw drift-switcher || { fail $n "the switcher closed when a window did"; return 1; }
	ipc switcher switcher commit
	for _ in $(seq 30); do
		got=$(hyprctl activewindow -j | jq -r .class)
		[ "$got" = check-sw-a ] && break
		sleep 0.1
	done
	layer_within DEMO-CENTRE drift-switcher 30 gone
	close_colour_windows
	[ "$got" = check-sw-a ] || { fail $n "the picked window closed, then Enter focused $got, not the neighbour check-sw-a"; return 1; }
	echo "check $n: ok"
}
# The launcher's search on the centre monitor maps nothing on the others; a click there
# closes it, and the fullscreen window on the left stays in front.
launcher_fullscreen() {
	surface launcher
	until_ok 50 ipc_up launcher
	outside_check launcher_fullscreen drift-launcher "ipc launcher launcher open" "ipc launcher launcher close"
}
# The desktop menu (a right click on the empty desktop) is built on the same ClickOutside: it
# maps nothing on the other monitors, and a click there closes it. Opened under the pointer on the
# centre monitor, which has no window then.
desktop_fullscreen() {
	close_colour_windows
	surface desktop
	until_ok 50 ipc_up desktop
	outside_check desktop_fullscreen drift-desktop "ipc desktop desktop toggle" "ipc desktop desktop close"
}
# Escape closes every surface whose window is built from the kit's blocks (ClickOutside,
# Scrim), on the centre monitor where it holds the keyboard. escape_closes <check> <namespace> <open …>.
escape_closes() {
	local n=$1 ns=$2
	shift 2
	"$@"
	layer_within DEMO-CENTRE "$ns" 30 || { fail $n "$* opened nothing on the centre monitor"; return 1; }
	sleep 0.5
	wtype -k Escape
	layer_within DEMO-CENTRE "$ns" 30 gone || { fail $n "Escape left $ns open"; return 1; }
}
surfaces_escape() {
	local n=surfaces_escape ok=0
	close_colour_windows
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	"$CLICK" 2880 600 move
	for s in desktop overview launcher; do
		ipc_up $s || surface $s
		until_ok 50 ipc_up $s
	done
	escape_closes $n drift-desktop ipc desktop desktop toggle || ok=1
	escape_closes $n drift-overview ipc overview overview toggle || ok=1
	escape_closes $n drift-launcher ipc launcher launcher open || ok=1
	escape_closes $n drift-bar-popout ipc bar bar popout notifications || ok=1
	# The switcher shows its panel with two windows or more; Escape cancels it.
	color_window DEMO-CENTRE 00ff00 check-one
	color_window DEMO-CENTRE ffff00 check-two
	ipc_up switcher || surface switcher
	until_ok 50 ipc_up switcher
	escape_closes $n drift-switcher ipc switcher switcher next || ok=1
	close_colour_windows
	[ $ok = 0 ] && echo "check $n: ok"
	return $ok
}

# Settings' Show opens the power menu and the clipboard on the monitor it names (the settings
# window's), not the pointer's; a second Show keeps it open (no toggle); Escape closes it.
show_check() {
	local n=$1 s=$2 ns=$3
	ipc_up $s || surface $s
	until_ok 50 ipc_up $s
	ipc $s $s openOnMonitor DEMO-RIGHT
	layer_within DEMO-RIGHT "$ns" 30 || { fail $n "$s openOnMonitor DEMO-RIGHT opened nothing there"; return 1; }
	names_on DEMO-CENTRE | grep -qw "$ns" && { fail $n "$s opened on the pointer's monitor too"; ipc $s $s close; return 1; }
	ipc $s $s openOnMonitor DEMO-RIGHT
	sleep 0.8
	names_on DEMO-RIGHT | grep -qw "$ns" || { fail $n "a second openOnMonitor closed $s"; return 1; }
	wtype -k Escape
	layer_within DEMO-RIGHT "$ns" 30 gone || { fail $n "Escape left $s open"; ipc $s $s close; return 1; }
}
# `ipc call <s> open` opens every surface DEVELOPING lists with it, on the pointer's monitor;
# a second open keeps it (no toggle); close closes it. The desktop menu opens only on the empty
# desktop, as a right click does.
surfaces_open() {
	local n=surfaces_open ok=0 s
	close_colour_windows
	"$CLICK" 2880 600 move
	for s in power clipboard desktop launcher overview; do
		ipc_up $s || surface $s
		until_ok 50 ipc_up $s
		ipc $s $s open
		layer_within DEMO-CENTRE "drift-$s" 30 || { fail $n "$s: open opened nothing on the pointer's monitor"; ok=1; continue; }
		ipc $s $s open
		sleep 0.8
		names_on DEMO-CENTRE | grep -qw "drift-$s" || { fail $n "$s: a second open closed it"; ok=1; continue; }
		ipc $s $s close
		layer_within DEMO-CENTRE "drift-$s" 30 gone || { fail $n "$s: close left it open"; ok=1; }
	done
	[ $ok = 0 ] && echo "check $n: ok"
	return $ok
}
surfaces_show() {
	local n=surfaces_show ok=0
	close_colour_windows
	"$CLICK" 2880 600 move
	show_check $n power drift-power || ok=1
	show_check $n clipboard drift-clipboard || ok=1
	[ $ok = 0 ] && echo "check $n: ok"
	return $ok
}

# The scratchpad. A key can't be pressed here (wtype's virtual keyboard never reaches
# Hyprland's binds in the nested session, not even a bare F12), so: the Keys page's two scratchpad
# keys loaded through drift.keys (the real code path) must be bound, and the dispatchers they and
# binds.lua's Super+Z / Super+Shift+Z run move a window there, show it over the desk and hide it.
# Which dispatcher each key gets is tests/unit/test_hypr.py's and test_keys.py's.
scratchpad_keys() {
	local n=scratchpad_keys bound
	close_colour_windows
	printf 'return {\n\t{ key = "SUPER + Z", action = "scratchpad", arg = "", description = "show the scratchpad" },\n\t{ key = "SUPER + SHIFT + Z", action = "moveToScratchpad", arg = "", description = "move window to the scratchpad" },\n}\n' \
		>"$XDG_CONFIG_HOME/drift/keys-settings.lua"
	hyprctl eval 'require("drift.keys")' >/dev/null
	bound=$(hyprctl binds -j | jq -r '[.[] | select(.description | test("scratchpad")) | .key] | sort | join(" ")')
	[ "$bound" = "Z Z" ] || { fail $n "drift.keys bound '$bound', not Super+Z and Super+Shift+Z"; return 1; }
	color_window DEMO-CENTRE 00ff00 check-scratch
	ws() { hyprctl clients -j | jq -r '.[] | select(.class == "check-scratch") | .workspace.name'; }
	sp() { hyprctl monitors -j | jq -r '.[] | select(.name == "DEMO-CENTRE") | .specialWorkspace.name'; }
	in_scratchpad() { [ "$(ws)" = special:scratchpad ]; }
	mapped() { [ -n "$(ws)" ]; }
	# A clean start whatever the check before left: its own window there, focused, and moved
	# by class (the key moves the focused window; after displays_layout_swap that was not always this one).
	until_ok 50 mapped || { fail $n "no check-scratch window"; close_colour_windows; return 1; }
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	hy 'hl.dsp.focus({ window = "class:check-scratch" })'
	hy 'hl.dsp.window.move({ window = "class:check-scratch", workspace = "special:scratchpad", follow = false })'
	until_ok 30 in_scratchpad
	[ "$(ws)" = special:scratchpad ] || { fail $n "move to the scratchpad left the window on $(ws)"; close_colour_windows; return 1; }
	[ -z "$(sp)" ] || { fail $n "moving it showed the scratchpad"; close_colour_windows; return 1; }
	hy 'hl.dsp.workspace.toggle_special("scratchpad")'
	sleep 0.5
	[ "$(sp)" = special:scratchpad ] || { fail $n "toggle_special did not show it: '$(sp)'"; close_colour_windows; return 1; }
	hy 'hl.dsp.workspace.toggle_special("scratchpad")'
	sleep 0.5
	[ -z "$(sp)" ] || { fail $n "toggle_special again left it shown"; close_colour_windows; return 1; }
	close_colour_windows
	echo "check $n: ok"
}

# The zoom steps Hyprland's cursor:zoom_factor (the keys call drift.zoom), Super + 0's step is
# back to 1, and a reload keeps the factor ($XDG_RUNTIME_DIR/drift/zoom).
zoom_now() { hyprctl getoption cursor:zoom_factor -j | jq -r '.float * 10000 | round / 10000'; }
zoom_keys() {
	local n=zoom_keys
	# drift.zoom is what the keys call (binds.lua; the showcase has no global drift).
	hyprctl eval 'require("drift.core").zoom(1)' >/dev/null
	[ "$(zoom_now)" = 1.25 ] || { fail $n "zoom in gave $(zoom_now)"; hyprctl eval 'require("drift.core").zoom(0)' >/dev/null; return 1; }
	hyprctl eval 'require("drift.core").zoom(1)' >/dev/null
	hyprctl eval 'require("drift.core").zoom(-1)' >/dev/null
	[ "$(zoom_now)" = 1.25 ] || { fail $n "in, in, out gave $(zoom_now)"; hyprctl eval 'require("drift.core").zoom(0)' >/dev/null; return 1; }
	# A reload: a fresh Lua state, the factor back to Hyprland's 1 until binds.lua runs again.
	hyprctl reload >/dev/null
	sleep 1
	[ "$(zoom_now)" = 1.25 ] || { fail $n "a reload lost the zoom: $(zoom_now)"; hyprctl eval 'require("drift.core").zoom(0)' >/dev/null; return 1; }
	hyprctl eval 'require("drift.core").zoom(0)' >/dev/null
	[ "$(zoom_now)" = 1 ] || { fail $n "zoom off gave $(zoom_now)"; return 1; }
	echo "check $n: ok"
}

# Whether the numbers on stdin, one per line, first only grow (or stay) and then only shrink (or
# stay), with at least $1 values between the lowest and highest in each direction: one smooth
# opening and one smooth closing, no step back on the way and no single jump.
smooth_up_down() {
	awk -v need="$1" '{ v[NR] = $1 } END {
		lo = v[1]; hi = lo; top = 1
		for (i = 1; i <= NR; i++) if (v[i] > hi) { hi = v[i]; top = i }
		if (hi - lo < 20) { print "no height change (" lo ".." hi ")"; exit 1 }
		up = 0; down = 0
		for (i = 2; i <= top; i++) { if (v[i] < v[i-1] - 1) { print "back down while opening at frame " i ": " v[i-1] " -> " v[i]; exit 1 } if (v[i] > lo + 1 && v[i] < hi - 1) up++ }
		for (i = top + 1; i <= NR; i++) { if (v[i] > v[i-1] + 1) { print "back up while closing at frame " i ": " v[i-1] " -> " v[i]; exit 1 } if (v[i] > lo + 1 && v[i] < hi - 1) down++ }
		if (up < need || down < need) { print "a jump, not a slide: " up " frames between while opening, " down " while closing"; exit 1 }
	}'
}

# One drift · Notifications setting in the demo settings.json: notif_set <key> <JSON value>.
notif_set() {
	local f=$XDG_CONFIG_HOME/drift/settings.json
	jq --arg k "$1" --argjson v "$2" '.driftNotifications[$k] = $v' "$f" >"$f.new" && mv "$f.new" "$f"
	sleep 1
}
# drift-notifications from this checkout with an empty history (a check before may have left some).
notif_fresh() {
	pkill -f "$TREE/surfaces/notifications/shell.qml"
	close_colour_windows
	sleep 1
	rm -f "$XDG_STATE_HOME/drift/notifications/history.json"
	# A check that failed half way leaves its settings: grouped, the next one's cards are one.
	local f=$XDG_CONFIG_HOME/drift/settings.json
	jq '.driftNotifications.groupApps = null | .driftNotifications.size = null' "$f" >"$f.new" && mv "$f.new" "$f"
	surface notifications
	sleep 3
}
# The popout's lower edge on the centre monitor now (edges.py on one still).
popout_edge() {
	timeout 10 grim -g "3520,0 2x1200" -t ppm - | ffmpeg -loglevel error -f image2pipe -i - -f rawvideo -pix_fmt rgb24 - | /usr/bin/python3 "$HERE/edges.py" 2 1200 70
}

# Opening an app's group in the list under the bell and closing it again is one smooth height
# change. Recorded at 30 frames a second; per frame, the popout's lower edge in one column (where
# the green window shows below it) must slide down and then up, never back and never in one step.
notif_group_motion() {
	local n=notif_group_motion edges why
	notif_fresh
	color_window DEMO-CENTRE 00ff00 check-group
	notif_set groupApps true
	for i in 1 2 3; do notify-send -t 60000 -a Mail "Mail $i" "Body $i"; sleep 0.3; done
	sleep 1
	# The bell (right end of the centre bar) opens the list; the group's count is under its card.
	"$CLICK" 3690 33
	sleep 1.5
	timeout -s INT -k 3 6 wf-recorder -y -o DEMO-CENTRE -r 30 -c libx264 -p preset=ultrafast -p crf=8 -f "$WORK/group.mkv" >"$WORK/rec-group.log" 2>&1 &
	local rec=$!
	sleep 1
	# The count's button, bottom left on the group's card (it was right under the text).
	"$CLICK" 3480 237
	sleep 1.5
	"$CLICK" 3480 237
	wait $rec
	# Closed again, as every check leaves the list: the next one's click on the bell opens it.
	"$CLICK" 3690 33
	sleep 1
	edges=$(ffmpeg -loglevel error -i "$WORK/group.mkv" -vf crop=2:1200:1600:0 -f rawvideo -pix_fmt rgb24 - | /usr/bin/python3 "$HERE/edges.py" 2 1200 70)
	[ -n "${DRIFT_SHOWCASE_FRAMES:-}" ] && { echo "$edges" >"$DRIFT_SHOWCASE_FRAMES"; cp "$WORK/group.mkv" "${DRIFT_SHOWCASE_FRAMES%.*}.mkv"; }
	[ -n "$edges" ] || { fail $n "no recording: $(tail -3 "$WORK/rec-group.log" | xargs)"; return 1; }
	echo "check $n: edge per frame $(uniq <<<"$edges" | xargs)"
	why=$(smooth_up_down 3 <<<"$edges") || { fail $n "$why"; return 1; }
	echo "check $n: ok"
}

# Per move between two resting heights (one held 20 frames or more), how many other heights the
# frames between them show: "from>to:steps" each, one line. A frame repeated while the screen waits
# for its next paint counts once.
edge_moves() {
	awk '{ v[NR] = $1 } END {
		i = 1
		while (i <= NR) { j = i; while (j < NR && v[j+1] == v[i]) j++; if (j - i + 1 >= 20) { rest[++r] = v[i]; from[r] = i; to[r] = j } i = j + 1 }
		for (k = 1; k < r; k++) {
			if (rest[k] == rest[k+1]) continue
			delete seen; steps = 0
			for (i = to[k] + 1; i < from[k+1]; i++) if (v[i] != rest[k] && v[i] != rest[k+1] && !(v[i] in seen)) { seen[v[i]] = 1; steps++ }
			printf "%d>%d:%d ", rest[k], rest[k+1], steps
		}
	}'
}

# A notification that arrives while the list under the bell is open grows in, and the card
# follows over several frames (the first one while the list is empty too); with "Reduce motion" each
# arrival is one step. Recorded at 60 frames a second, the card's lower edge per frame.
notif_arrive_motion() {
	local n=notif_arrive_motion edges runs reduce bad=0 S=${DRIFT_SHOWCASE_FRAMES:+${DRIFT_SHOWCASE_FRAMES%.*}}
	local f=$XDG_CONFIG_HOME/drift/settings.json
	notif_fresh
	color_window DEMO-CENTRE 00ff00 check-arrive
	for reduce in null true; do
		jq --argjson v "$reduce" '.driftStyle.reduceMotion = $v' "$f" >"$f.new" && mv "$f.new" "$f"
		pkill -f "$TREE/surfaces/notifications/shell.qml"
		rm -f "$XDG_STATE_HOME/drift/notifications/history.json"
		surface notifications
		sleep 3
		# Opened by IPC: the bell is hidden while the list is empty.
		hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
		ipc bar bar popout notifications
		layer_within DEMO-CENTRE drift-bar-popout 30 || { fail $n "bar popout opened no list"; bad=1; break; }
		sleep 1.5
		timeout -s INT -k 3 8 wf-recorder -y -o DEMO-CENTRE -r 60 -c libx264 -p preset=ultrafast -p crf=8 -f "$WORK/arrive.mkv" >"$WORK/rec-arrive.log" 2>&1 &
		local rec=$!
		sleep 1
		notify-send -t 60000 -a Mail "Mail 1" "Body 1"
		sleep 2
		notify-send -t 60000 -a Chat "Chat 1" "Message 1"
		wait $rec
		ipc bar bar popout notifications
		sleep 1
		edges=$(ffmpeg -loglevel error -i "$WORK/arrive.mkv" -vf crop=2:1200:1600:0 -f rawvideo -pix_fmt rgb24 - | /usr/bin/python3 "$HERE/edges.py" 2 1200 70)
		[ -n "$S" ] && { echo "$edges" >"$S-arrive-$reduce.txt"; cp "$WORK/arrive.mkv" "$S-arrive-$reduce.mkv"; }
		[ -n "$edges" ] || { fail $n "no recording: $(tail -3 "$WORK/rec-arrive.log" | xargs)"; bad=1; break; }
		runs=$(edge_moves <<<"$edges")
		echo "check $n: reduceMotion $reduce: edge per frame $(uniq <<<"$edges" | xargs); moves (from>to:heights between) $runs"
		if [ "$reduce" = null ]; then
			# Two arrivals, each a slide: three heights or more between the resting ones (as notif_group_motion;
			# the nested session paints every second or third frame of a move this short).
			awk -v r="$runs" 'BEGIN { k = split(r, a, " "); if (k != 2) exit 1; for (i = 1; i <= k; i++) { split(a[i], x, ":"); if (x[2] < 3) exit 1 } }' ||
				{ fail $n "a jump, not a slide: $runs"; bad=1; break; }
		else
			# Each arrival in one step (one height between at most: a frame caught mid-paint).
			awk -v r="$runs" 'BEGIN { k = split(r, a, " "); if (k != 2) exit 1; for (i = 1; i <= k; i++) { split(a[i], x, ":"); if (x[2] > 1) exit 1 } }' ||
				{ fail $n "with Reduce motion the card still slides: $runs"; bad=1; break; }
		fi
	done
	jq '.driftStyle.reduceMotion = null' "$f" >"$f.new" && mv "$f.new" "$f"
	sleep 1
	[ $bad = 0 ] || return 1
	echo "check $n: ok"
}

# Locked over a white window, the date and the battery line read at 4.5:1 or more against
# the blurred screen behind them (WCAG AA for text of their size). DRIFT_SHOWCASE_FRAMES keeps the
# picture beside its numbers.
lock_contrast() {
	local n=lock_contrast pid w h c date bat bad=0 S=${DRIFT_SHOWCASE_FRAMES:+${DRIFT_SHOWCASE_FRAMES%.*}}
	close_colour_windows
	color_window DEMO-CENTRE ffffff check-white
	hyprlock -c "$TREE/config/hyprlock.conf" >/dev/null 2>&1 &
	pid=$!
	sleep 3
	timeout 10 grim -o DEMO-CENTRE "$WORK/lock.png"
	kill -USR1 "$pid" 2>/dev/null
	sleep 1
	kill "$pid" 2>/dev/null
	close_colour_windows
	[ -n "$S" ] && cp "$WORK/lock.png" "$S-lock.png"
	[ -s "$WORK/lock.png" ] || { fail $n "no picture of the lock screen"; return 1; }
	IFS=, read -r w h < <(ffprobe -loglevel error -select_streams v -show_entries stream=width,height -of csv=p=0 "$WORK/lock.png")
	c=$((h / 2))
	# The date's line under the clock (position 0, -88), the battery's at the bottom (0, 32).
	date=$(ffmpeg -loglevel error -i "$WORK/lock.png" -f rawvideo -pix_fmt rgb24 - | /usr/bin/python3 "$HERE/contrast.py" "$w" "$h" $((w / 2 - 250)) $((c + 70)) $((w / 2 + 250)) $((c + 108)))
	bat=$(ffmpeg -loglevel error -i "$WORK/lock.png" -f rawvideo -pix_fmt rgb24 - | /usr/bin/python3 "$HERE/contrast.py" "$w" "$h" $((w / 2 - 150)) $((h - 62)) $((w / 2 + 150)) $((h - 28)))
	echo "check $n: date ${date%% *}:1 (text, background grey: ${date#* }), battery line ${bat%% *}:1 (${bat#* })"
	awk -v d="${date%% *}" 'BEGIN { exit !(d >= 4.5) }' || { fail $n "the date at ${date%% *}:1 over a white window"; bad=1; }
	# No battery (a desktop): the line is empty, its box all background.
	[ "$(awk -v b="${bat%% *}" 'BEGIN { print (b < 1.2) }')" = 1 ] ||
		awk -v b="${bat%% *}" 'BEGIN { exit !(b >= 4.5) }' || { fail $n "the battery line at ${bat%% *}:1 over a white window"; bad=1; }
	[ $bad = 0 ] || return 1
	echo "check $n: ok"
}

# "Group by app" is off by default: three notifications of one app and two of another are
# five cards, newest first. Switched on, the app with three is one card with the edge of a stack
# under it (the list ends higher), the app with two keeps its two cards.
notif_grouping() {
	local n=notif_grouping flat grouped S=${DRIFT_SHOWCASE_FRAMES:+${DRIFT_SHOWCASE_FRAMES%.*}}
	notif_fresh
	color_window DEMO-CENTRE 00ff00 check-grouping
	notif_set groupApps null
	for i in 1 2 3; do notify-send -t 60000 -a Mail "Mail $i" "Body $i"; sleep 0.3; done
	for i in 1 2; do notify-send -t 60000 -a Chat "Chat $i" "Message $i"; sleep 0.3; done
	sleep 1
	"$CLICK" 3690 33
	sleep 1.5
	flat=$(popout_edge)
	[ -n "$S" ] && timeout 10 grim -o DEMO-CENTRE "$S-flat.png"
	notif_set groupApps true
	sleep 1
	grouped=$(popout_edge)
	[ -n "$S" ] && timeout 10 grim -o DEMO-CENTRE "$S-grouped.png"
	"$CLICK" 3690 33
	sleep 1
	echo "check $n: list ends at $flat flat, $grouped grouped"
	[ "$flat" -gt 0 ] && [ "$grouped" -gt 0 ] || { fail $n "no list to measure ($flat, $grouped)"; return 1; }
	# Two cards less (about 2 × 110 px), the stack edge a few px more.
	[ $((flat - grouped)) -gt 150 ] || { fail $n "the list is not shorter grouped: $flat -> $grouped"; return 1; }
	notif_set groupApps null
	echo "check $n: ok"
}

# Whether a click on window <class> at x y and then the key f (mpv: fullscreen) reach it; undone after.
keys_reach() {
	local fs
	"$CLICK" "$2" "$3"
	sleep 0.6
	wtype f
	sleep 0.8
	fs=$(fullscreen_of "$1")
	[ "$fs" != 0 ] && { wtype f; sleep 0.8; }
	[ "$fs" != 0 ]
}

# The list under the bell open, an app's group opened with its count and
# closed again; then a click in a window closes the list and that window gets the next clicks and
# keys, on this monitor and on another one. Inline reply from the list on the way: the field
# takes the keys, Enter sends them to the app (NotificationReplied on the bus), and the keyboard
# comes back to the windows after.
notif_list_unblocked() {
	local n=notif_list_unblocked replied=$WORK/replied
	notif_fresh
	color_window DEMO-LEFT 0000ff check-left
	color_window DEMO-CENTRE 00ff00 check-typed
	notif_set groupApps true
	dbus-monitor "type='method_call',member='NotificationReplied'" "type='signal',member='NotificationReplied'" >"$replied" 2>/dev/null &
	local mon=$!
	for i in 1 2 3; do notify-send -t 60000 -a Mail "Mail $i" "Body $i"; sleep 0.3; done
	busctl --user -- call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications \
		Notify susssasa{sv}i Chat 0 "" Anna "Are you coming?" 4 inline-reply Reply mute Mute 0 60000 >/dev/null
	sleep 1
	# The list: Chat's card on top (Reply, Mute), Mail's group under it with its count.
	# In two steps, as a hand gets there: the check before left the pointer on the bell, the focus moved
	# it away without a movement, and a jump back to the same spot reached no surface at all.
	"$CLICK" 3000 700 move
	"$CLICK" 3690 33
	sleep 1.5
	local shut open again
	shut=$(popout_edge)
	"$CLICK" 3480 384
	sleep 1.2
	open=$(popout_edge)
	"$CLICK" 3480 384
	sleep 1.2
	again=$(popout_edge)
	echo "check $n: list ends at $shut, $open with the group open, $again closed again"
	[ "$open" -gt $((shut + 100)) ] && [ "$again" -lt $((open - 100)) ] || { kill $mon; fail $n "the count did not open and close the group"; return 1; }
	names_on DEMO-CENTRE | grep -qw drift-bar-popout || { kill $mon; fail $n "the list is not open after opening and closing the group"; return 1; }
	keys_reach check-typed 2500 700 || { kill $mon; fail $n "after the group closed, a click and f in the window did not reach it"; return 1; }
	! names_on DEMO-CENTRE | grep -qw drift-bar-popout || { kill $mon; fail $n "the click in the window left the list open"; return 1; }
	keys_reach check-typed 2400 600 || { kill $mon; fail $n "the window's second click and f did not reach it"; return 1; }
	keys_reach check-left 900 700 || { kill $mon; fail $n "a window on the left monitor did not get the click and f"; return 1; }
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	"$CLICK" 2500 700
	sleep 0.5
	"$CLICK" 3690 33
	sleep 1.5
	"$CLICK" 3525 234
	sleep 0.8
	wtype "On my way"
	sleep 0.3
	wtype -k Return
	sleep 1.5
	kill $mon
	grep -q "On my way" "$replied" || { fail $n "the reply from the list did not reach the app: $(grep -c Replied "$replied") NotificationReplied"; return 1; }
	"$CLICK" 3690 33
	sleep 1
	names_on DEMO-CENTRE | grep -qw drift-bar-popout && { "$CLICK" 2500 700; sleep 1; }
	keys_reach check-typed 2500 700 || { fail $n "after the reply, the window did not get the click and f"; return 1; }
	notif_set groupApps null
	echo "check $n: ok"
}

# size Large, "Time left as" Water. A reminder with three long actions: the buttons go one
# under the other (each card with them is taller by two button lines than one with three short
# ones), inside the card. Pictures with DRIFT_SHOWCASE_FRAMES: the popup with its time held halfway
# (the water's edge across text and buttons) and the list.
notif_water_buttons() {
	local n=notif_water_buttons e1 e2 e3 S=${DRIFT_SHOWCASE_FRAMES:+${DRIFT_SHOWCASE_FRAMES%.*}}
	local bus=(busctl --user -- call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications)
	notif_fresh
	color_window DEMO-CENTRE 00ff00 check-water
	notif_set size '"large"'
	note() { "${bus[@]}" Notify susssasa{sv}i Calendar 0 "" "Team meeting in 10 minutes" "Room 2.14, bring the slides for the quarterly review" 6 "$@" 0 12000 >/dev/null; }
	list_edge() { "$CLICK" 3690 33; sleep 1.5; popout_edge; [ -n "$S" ] && timeout 10 grim -o DEMO-CENTRE "$S-list.png"; "$CLICK" 3690 33; sleep 1; }
	note a Yes b No c Later
	sleep 0.5
	e1=$(list_edge)
	note a Yes b No c Later
	sleep 0.5
	e2=$(list_edge)
	note snooze Schlummern dismiss Schließen open "Termin öffnen"
	# Halfway through its 12 s the pointer holds it: the edge stands across the card.
	sleep 6
	"$CLICK" 3700 160 move
	sleep 1
	[ -n "$S" ] && timeout 10 grim -g "3360,40 480x420" "$S-popup.png"
	"$CLICK" 2500 700 move
	e3=$(list_edge)
	echo "check $n: list ends at $e1, $e2, $e3 (short, short, long actions)"
	notif_set size null
	[ $((e3 - e2)) -gt $((e2 - e1 + 60)) ] || { fail $n "the long actions did not wrap: card $((e2 - e1)) -> $((e3 - e2))"; return 1; }
	echo "check $n: ok"
}

# The stack at "Bottom centre" goes with the pointer to the monitor it changes to, there and back,
# also straight from the stack under it, and stays where it is while the pointer is on it.
# DRIFT_SHOT=<folder> keeps pictures.
glide_to() { # <x> <y> <x2> <y2>: in 20 steps, as a mouse
	local i
	for i in $(seq 0 20); do echo "$(($1 + ($3 - $1) * i / 20)) $(($2 + ($4 - $2) * i / 20))"; done | "$CLICK" glide
}
stack_only_on() {
	layer_within "$1" drift-notifications 30 || return 1
	local m
	for m in DEMO-LEFT DEMO-CENTRE DEMO-RIGHT; do
		[ "$m" = "$1" ] || layer_within "$m" drift-notifications 30 gone || return 1
	done
}
notif_comes_along() {
	local n=notif_comes_along bad=0
	notif_fresh
	notif_set monitors '"focused"'
	notif_set position '"bottom"'
	sleep 0.5
	glide_to 2700 300 2880 400
	notify-send -t 60000 -a Mail "Mail 1" "Body 1"
	sleep 0.3
	notify-send -t 60000 -a Chat "Chat 1" "A message that is longer than the one before it"
	stack_only_on DEMO-CENTRE || { fail $n "the stack does not show on the pointer's monitor"; bad=1; }
	glide_to 2880 400 960 400
	stack_only_on DEMO-LEFT || { fail $n "the stack does not come along to the left: left $(names_on DEMO-LEFT), centre $(names_on DEMO-CENTRE)"; bad=1; }
	glide_to 960 400 2880 940
	stack_only_on DEMO-CENTRE || { fail $n "the stack does not come back"; bad=1; }
	sleep 0.6
	glide_to 2880 940 2890 935
	sleep 0.6
	[ -z "${DRIFT_SHOT:-}" ] || timeout 20 grim -o DEMO-CENTRE "$DRIFT_SHOT/$n-open.png"
	glide_to 2890 935 4800 400
	stack_only_on DEMO-RIGHT || { fail $n "the stack does not come along from under the pointer"; bad=1; }
	sleep 0.6
	[ -z "${DRIFT_SHOT:-}" ] || timeout 20 grim -o DEMO-RIGHT "$DRIFT_SHOT/$n-right.png"
	notif_set position null
	notif_set monitors '"all"'
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	[ $bad = 0 ] && echo "ok    $n"
	return $bad
}

# The pid of surface $1's Quickshell in this session (not another session's, nor an `ipc call`).
qs_pid() {
	local p
	for p in $(pgrep -f "qs -p .*/surfaces/$1/shell.qml$"); do
		grep -aqs "XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR" "/proc/$p/environ" && { echo "$p"; return; }
	done
}
hypr_pid() {
	local p
	for p in $(pgrep -x Hyprland); do
		grep -aqs "XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR" "/proc/$p/environ" && { echo "$p"; return; }
	done
}
# CPU ticks (1/100 s, user + system) that pids $2… use in $1 seconds, one number each.
ticks() {
	local s=$1 p a=() i=0
	shift
	for p in "$@"; do a+=("$(awk '{print $14 + $15}' "/proc/$p/stat")"); done
	sleep "$s"
	for p in "$@"; do
		echo -n "$(($(awk '{print $14 + $15}' "/proc/$p/stat") - a[i])) "
		i=$((i + 1))
	done
	echo
}
IDLE_S=5

# Landing on an empty workspace, nothing moving, the pointer still: the launcher does not
# repaint the monitor (its KeepAlive ran as long as Landing showed).
landing_idle() {
	local n=landing_idle pid t
	surface launcher
	sleep 4
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	hy 'hl.dsp.focus({ workspace = "9" })'
	"$CLICK" 2880 1150 move
	# Past the start (reading the apps) and Landing's coming.
	layer_within DEMO-CENTRE drift-launcher 100 || { fail $n "no Landing on the empty workspace"; return 1; }
	sleep 3
	pid=$(qs_pid launcher)
	[ -n "$pid" ] || { fail $n "no launcher process"; return 1; }
	read -r t h <<<"$(ticks $IDLE_S "$pid" "$(hypr_pid)")"
	# Landing stands on every empty workspace and takes the clicks there: gone for the checks after.
	pkill -f "$TREE/surfaces/launcher/shell.qml"
	hy 'hl.dsp.focus({ workspace = "2" })'
	[ "$t" -le 10 ] || { fail $n "the launcher used $t CPU ticks in ${IDLE_S} s with nothing moving (Hyprland $h)"; return 1; }
	echo "check $n: ok (launcher $t, Hyprland $h CPU ticks in ${IDLE_S} s)"
}

# A bar popout left open, nothing moving, the pointer still: the bar uses no more than with
# it closed.
popout_idle() {
	local n=popout_idle pid base t h
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	"$CLICK" 2880 600 move
	sleep 1
	pid=$(qs_pid bar)
	[ -n "$pid" ] || { fail $n "no bar process"; return 1; }
	read -r base <<<"$(ticks $IDLE_S "$pid")"
	"$CLICK" 2880 20
	sleep 2
	names_on DEMO-CENTRE | grep -qw drift-bar-popout || { fail $n "the click in the centre bar opened no popout"; return 1; }
	read -r t h <<<"$(ticks $IDLE_S "$pid" "$(hypr_pid)")"
	"$CLICK" 2880 600
	sleep 1
	[ "$t" -le $((base + 5)) ] || { fail $n "the bar used $t CPU ticks in ${IDLE_S} s with its popout open, $base closed (Hyprland $h)"; return 1; }
	echo "check $n: ok (bar $t open, $base closed, Hyprland $h CPU ticks in ${IDLE_S} s)"
}

# Device Batteries put on the bar: it shows the controller and the keyboard that runs low (the fake
# UPower's), warns about the keyboard once, and costs a resting bar nothing.
device_batteries() {
	local n=device_batteries f=$XDG_CONFIG_HOME/drift/settings.json pid base t log
	notif_fresh
	pid=$(qs_pid bar)
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	"$CLICK" 2880 600 move
	sleep 1
	read -r base <<<"$(ticks $IDLE_S "$pid")"
	jq '.driftBar.rightItems |= ["deviceBatteries", "separator"] + .' "$f" >"$f.new" && mv "$f.new" "$f"
	sleep 3
	log=$XDG_STATE_HOME/drift/notifications/history.json
	until_ok 80 grep -qs "Travel Keyboard: battery low" "$log" || { fail $n "no warning about the keyboard at 12%"; return 1; }
	[ "$(grep -o "battery low" "$log" | wc -l)" = 1 ] || { fail $n "more than one warning (three bars, one keyboard)"; return 1; }
	[ -z "${DRIFT_SHOWCASE_FRAMES:-}" ] || grim -g "1920,0 1920x260" "$DRIFT_SHOWCASE_FRAMES/bar.png"
	sleep 8
	read -r t <<<"$(ticks $IDLE_S "$pid")"
	ipc bar bar popout deviceBatteries
	sleep 1.5
	[ -z "${DRIFT_SHOWCASE_FRAMES:-}" ] || grim -g "2880,0 960x400" "$DRIFT_SHOWCASE_FRAMES/popout.png"
	names_on DEMO-CENTRE | grep -qw drift-bar-popout || { fail $n "no popout: the widget is not on the bar"; return 1; }
	ipc bar bar popout deviceBatteries
	sleep 1
	ipc bar bar popout quickSettings
	sleep 1.5
	[ -z "${DRIFT_SHOWCASE_FRAMES:-}" ] || grim -g "2880,0 960x800" "$DRIFT_SHOWCASE_FRAMES/quick-settings.png"
	ipc bar bar popout quickSettings
	jq '.driftBar.rightItems |= .[2:]' "$f" >"$f.new" && mv "$f.new" "$f"
	sleep 1
	[ "$t" -le $((base + 5)) ] || { fail $n "the bar used $t CPU ticks in ${IDLE_S} s with the widget, $base without"; return 1; }
	echo "check $n: ok (bar $t CPU ticks in ${IDLE_S} s with it, $base without)"
}

# The power menu open on the right monitor, that monitor goes away (undocking) and comes
# back under the same name: the menu closed with it, does not come back, and holds no keyboard.
power_monitor_gone() {
	local n=power_monitor_gone
	surface power
	close_colour_windows
	sleep 3
	color_window DEMO-CENTRE 00ff00 check-gone
	hy 'hl.dsp.focus({ monitor = "DEMO-RIGHT" })'
	"$CLICK" 4800 600 move
	sleep 0.5
	ipc power power toggle
	layer_within DEMO-RIGHT drift-power 30 || { fail $n "the menu did not open on the right monitor: $(names_on DEMO-RIGHT)"; return 1; }
	hyprctl output remove DEMO-RIGHT >/dev/null
	sleep 2
	hyprctl output create headless DEMO-RIGHT >/dev/null
	until_ok 30 monitor_up DEMO-RIGHT || { fail $n "no DEMO-RIGHT again"; return 1; }
	! names_on DEMO-RIGHT | grep -qw drift-power || { fail $n "the menu came back with its monitor: $(names_on DEMO-RIGHT)"; ipc power power close; return 1; }
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	keys_reach check-gone 2500 700 || { fail $n "a window does not get clicks and keys after the monitor came back"; return 1; }
	echo "check $n: ok"
}

# The dock is drawn over the open search, so a click on an app there starts it: the search
# closes first, then the app starts with the focus. The search holds the keyboard (Exclusive), and
# Hyprland hands such a layer every press; before the fix the click only closed the search.
# One pinned app (an mpv colour window), the dock always up, its icon at the centre output's middle.
dock_click_over_search() {
	local n=dock_click_over_search f=$XDG_CONFIG_HOME/drift/settings.json pins=${XDG_STATE_HOME:-$HOME/.local/state}/drift/dock/pins.json app=check-pinned got=
	close_colour_windows
	ffmpeg -loglevel error -y -f lavfi -i "color=0x8040c0:s=640x480" -frames:v 1 "$WORK/$app.png"
	printf '[Desktop Entry]\nType=Application\nName=Check App\nExec=mpv --no-config --no-audio --no-osc --keep-open=yes --image-display-duration=inf --wayland-app-id=%s %s\n' \
		"$app" "$WORK/$app.png" >"$WORK/share/applications/$app.desktop"
	mkdir -p "$(dirname "$pins")"
	echo "[\"$app\"]" >"$pins"
	jq '.driftDock.hideMode = "never"' "$f" >"$f.new" && mv "$f.new" "$f"
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	surface dock
	surface launcher
	until_ok 50 ipc_up dock
	until_ok 50 ipc_up launcher
	sleep 3
	ipc launcher launcher open
	layer_within DEMO-CENTRE drift-launcher 30 || { fail $n "the search did not open"; return 1; }
	sleep 1
	"$CLICK" 2880 1110
	for _ in $(seq 50); do
		got=$(hyprctl activewindow -j | jq -r .class)
		[ "$got" = "$app" ] && break
		sleep 0.1
	done
	pkill -f -- "--wayland-app-id=$app"
	# The next checks get the dock as it was: no pin, no test app.
	echo '[]' >"$pins"
	rm -f "$WORK/share/applications/$app.desktop"
	jq '.driftDock.hideMode = "smart"' "$f" >"$f.new" && mv "$f.new" "$f"
	if names_on DEMO-CENTRE | grep -qw drift-launcher; then
		fail $n "a click on the dock over the search left the search open"
		ipc launcher launcher close
		return 1
	fi
	[ "$got" = "$app" ] || { fail $n "a click on a dock app over the search closed the search, but the app did not start ($got)"; return 1; }
	echo "check $n: ok"
}
# An app leaves the dock with its dot. Its window closes; in every frame of the exit where
# the icon still shows, the dot under it shows too. The dock stays up (hideMode never). Frames
# with DRIFT_SHOWCASE_FRAMES: the recording and the numbers per frame.
dock_item_leaves() {
	local n=dock_item_leaves S=${DRIFT_SHOWCASE_FRAMES:+${DRIFT_SHOWCASE_FRAMES%.*}}
	local f=$XDG_CONFIG_HOME/drift/settings.json
	jq '.driftDock.hideMode = "never" | .driftDock.indicatorStyle = "dots"' "$f" >"$f.new" && mv "$f.new" "$f"
	surface dock
	close_colour_windows
	sleep 3
	# Not blue: the strip measured below shows the window behind the icon, and the gear is counted by its blue.
	color_window DEMO-CENTRE 602020 check-dock
	sleep 1.5
	timeout 10 grim -g "1920,1000 1920x200" "$WORK/dock-before.png"
	[ -n "$S" ] && cp "$WORK/dock-before.png" "$S-before.png"
	# Where the app is: at the only dot. The dock's width follows its pins and icon size.
	local at
	at=$(ffmpeg -loglevel error -i "$WORK/dock-before.png" -vf crop=1920:12:0:176 -f rawvideo -pix_fmt rgb24 - | /usr/bin/python3 "$HERE/dockdot.py" find 1920 12)
	[ -n "$at" ] || { fail $n "no app with a dot in the dock before"; return 1; }
	timeout -s INT -k 3 4 wf-recorder -y -o DEMO-CENTRE -r 60 -c libx264 -p preset=ultrafast -p crf=8 -f "$WORK/dock.mkv" >"$WORK/rec-dock.log" 2>&1 &
	local rec=$!
	sleep 1
	pkill -f -- "--wayland-app-id=check-dock"
	wait $rec
	[ -n "$S" ] && cp "$WORK/dock.mkv" "$S.mkv"
	local frames
	frames=$(ffmpeg -loglevel error -i "$WORK/dock.mkv" -vf crop="250:200:$((at - 75)):1000" -f rawvideo -pix_fmt rgb24 - | /usr/bin/python3 "$HERE/dockdot.py" 250 200 176)
	[ -n "$S" ] && echo "$frames" >"$DRIFT_SHOWCASE_FRAMES"
	[ -n "$frames" ] || { fail $n "no recording: $(tail -3 "$WORK/rec-dock.log" | xargs)"; return 1; }
	echo "check $n: icon/dot per frame $(uniq <<<"$frames" | xargs)"
	# The gear (the generic icon, last in the dock) is there at first and gone at the end.
	head -1 <<<"$frames" | awk -F/ '$1 > 3000 && $2 > 0 { ok = 1 } END { exit !ok }' || { fail $n "no app with a dot in the dock before: $(head -1 <<<"$frames")"; return 1; }
	tail -1 <<<"$frames" | awk -F/ '$1 < 50 { ok = 1 } END { exit !ok }' || { fail $n "the app did not leave: $(tail -1 <<<"$frames")"; return 1; }
	local lost
	# The last frames of the exit leave a few hundred blue pixels of the gear (out of ~8600): those
	# may be dotless; a tenth of the icon may not.
	lost=$(awk -F/ '$1 > 800 && $2 == 0' <<<"$frames" | head -1)
	[ -z "$lost" ] || { fail $n "the dot went before the icon (icon/dot $lost)"; return 1; }
	echo "check $n: ok"
}

# Dock → Show on: Focused monitor. The dock follows the focus from monitor to monitor with no
# poll (kit/qs HyprMonitors { events: true } on focusedmon).
dock_follows_focus() {
	local n=dock_follows_focus f=$XDG_CONFIG_HOME/drift/settings.json m got
	local pins=${XDG_STATE_HOME:-$HOME/.local/state}/drift/dock/pins.json app=check-follow
	# First a pinned app started from the dock and closed again: when the docks then went
	# away, its icon's Helds threw from a callLater ("Value is null", runtime_errors).
	close_colour_windows
	ffmpeg -loglevel error -y -f lavfi -i "color=0x4080c0:s=640x480" -frames:v 1 "$WORK/$app.png"
	printf '[Desktop Entry]\nType=Application\nName=Check Follow\nExec=mpv --no-config --no-audio --no-osc --keep-open=yes --image-display-duration=inf --wayland-app-id=%s %s\n' \
		"$app" "$WORK/$app.png" >"$WORK/share/applications/$app.desktop"
	mkdir -p "$(dirname "$pins")"
	echo "[\"$app\"]" >"$pins"
	jq '.driftDock.hideMode = "never" | .driftDock.monitors = "all"' "$f" >"$f.new" && mv "$f.new" "$f"
	hyprctl dispatch "hl.dsp.focus({ monitor = \"DEMO-CENTRE\" })" >/dev/null
	surface dock
	until_ok 50 ipc_up dock
	sleep 3
	# Its icon, the dock's only one, in the middle of the centre output.
	"$CLICK" 2880 1110
	for _ in $(seq 50); do
		[ "$(hyprctl activewindow -j | jq -r .class)" = "$app" ] && break
		sleep 0.1
	done
	[ "$(hyprctl activewindow -j | jq -r .class)" = "$app" ] || echo "check $n: (the pinned app did not start: not covered)"
	pkill -f -- "--wayland-app-id=$app"
	jq '.driftDock.hideMode = "never" | .driftDock.monitors = "focused"' "$f" >"$f.new" && mv "$f.new" "$f"
	hyprctl dispatch "hl.dsp.focus({ monitor = \"DEMO-CENTRE\" })" >/dev/null
	surface dock
	until_ok 50 ipc_up dock
	for m in DEMO-RIGHT DEMO-LEFT DEMO-CENTRE; do
		hyprctl dispatch "hl.dsp.focus({ monitor = \"$m\" })" >/dev/null
		for _ in $(seq 30); do
			got=$(for o in DEMO-LEFT DEMO-CENTRE DEMO-RIGHT; do names_on $o | grep -qw drift-dock && echo $o; done | xargs)
			[ "$got" = "$m" ] && break
			sleep 0.1
		done
		echo "check $n: focus on $m ($(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')), dock on: ${got:-none}"
		[ "$got" = "$m" ] || { echo '[]' >"$pins"; fail $n "focus on $m, dock on ${got:-none}"; return 1; }
	done
	# The next checks get the dock as it was: no pin, no test app.
	echo '[]' >"$pins"
	rm -f "$WORK/share/applications/$app.desktop"
	echo "check $n: ok"
}

# A window moved with `follow = false` (the launcher's Landing move, a game's window, the
# tray) leaves the view where it was. Hyprland 0.56 ignores `silent = true`: that move took the
# view along to the window's new workspace.
window_move_quiet() {
	local n=window_move_quiet app=check-move before after ws
	close_colour_windows
	color_window DEMO-LEFT 40c080 $app
	before=$(hyprctl activeworkspace -j | jq -r .id)
	hy "hl.dsp.window.move({ window = \"class:$app\", workspace = \"77\", follow = false })"
	for _ in $(seq 30); do
		ws=$(hyprctl clients -j | jq -r --arg c "$app" '.[] | select(.class == $c) | .workspace.id')
		[ "$ws" = 77 ] && break
		sleep 0.1
	done
	after=$(hyprctl activeworkspace -j | jq -r .id)
	pkill -f -- "--wayland-app-id=$app"
	[ "$ws" = 77 ] || { fail $n "the window did not move to 77: ${ws:-gone}"; return 1; }
	[ "$after" = "$before" ] || { fail $n "the move took the view from $before to $after"; return 1; }
	echo "check $n: ok"
}

# A click on a dock icon that brings an app's window up marks nothing: Hyprland may flag the
# window urgent for a moment before the focus arrives, and the dock took that for a request (the
# mark and the bounce flashed). The app gets an icon of a colour nothing else in the dock has, so
# the click can find it. A terminal's bell in a window without the focus still marks its icon.
dock_switch_quiet() {
	local n=dock_switch_quiet f=$XDG_CONFIG_HOME/drift/settings.json x got marks urgent
	jq '.driftDock.hideMode = "never" | .driftDock.monitors = "all"' "$f" >"$f.new" && mv "$f.new" "$f"
	close_colour_windows
	ffmpeg -loglevel error -y -f lavfi -i "color=0xff0000:s=64x64" -frames:v 1 "$WORK/check-red.png"
	mkdir -p "$XDG_DATA_HOME/applications"
	printf '[Desktop Entry]\nType=Application\nName=Check Red\nExec=true\nIcon=%s\nStartupWMClass=check-quiet\n' "$WORK/check-red.png" >"$XDG_DATA_HOME/applications/check-quiet.desktop"
	hy "hl.dsp.focus({ monitor = \"DEMO-CENTRE\" })"
	hy "hl.dsp.focus({ workspace = 4 })"
	color_window DEMO-CENTRE 30c060 check-quiet
	hy "hl.dsp.focus({ workspace = 5 })"
	color_window DEMO-CENTRE c06030 check-other
	surface dock
	sleep 3
	# The red icon's middle in the dock's strip of the centre output (global x y).
	x=$(timeout 10 grim -g "1920,1000 1920x200" -t ppm - | /usr/bin/python3 -c '
import sys
d = sys.stdin.buffer.read()
parts = d.split(b"\n", 3)
w, h = map(int, parts[1].split())
px = parts[3]
red = [(x, y) for y in range(h) for x in range(w) if (lambda i: px[i] > 200 and px[i + 1] < 60 and px[i + 2] < 60)(3 * (y * w + x))]
xs, ys = [p[0] for p in red], [p[1] for p in red]
print(f"{1920 + (min(xs) + max(xs)) // 2} {1000 + (min(ys) + max(ys)) // 2}" if len(red) > 100 else "")')
	[ -n "$x" ] || { fail $n "no red icon in the dock"; return 1; }
	socat -u "UNIX-CONNECT:$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock" - >"$WORK/events-quiet.log" 2>/dev/null &
	local ev=$!
	sleep 0.5
	$CLICK $x
	sleep 2
	kill $ev 2>/dev/null
	got=$(hyprctl activewindow -j | jq -r .class)
	urgent=$(grep -c '^urgent>>' "$WORK/events-quiet.log")
	marks=$(grep -c 'dock: attention: check-quiet' "$WORK/qs-dock.log")
	echo "check $n: click at x $x: focus on $got, urgent events $urgent, marks $marks"
	[ "$got" = check-quiet ] || { fail $n "the click brought up $got, not check-quiet"; return 1; }
	[ "$marks" = 0 ] || { fail $n "the dock marked check-quiet for attention on a click that switched to it ($urgent urgent events)"; return 1; }
	# A real request still marks: a terminal's bell in a window without the focus.
	ghostty --class=com.check.bell --bell-features=attention -e sh -c 'sleep 4; printf "\a"; sleep 60' >/dev/null 2>&1 &
	local term=$!
	sleep 2
	hy "hl.dsp.focus({ workspace = 5 })"
	sleep 4
	marks=$(grep -c 'dock: attention: com.check.bell' "$WORK/qs-dock.log")
	kill $term 2>/dev/null
	echo "check $n: a bell in a terminal without the focus: marks $marks"
	[ "$marks" -ge 1 ] || { fail $n "a terminal's bell in a window without the focus marked nothing"; return 1; }
	echo "check $n: ok"
}

# The overview's keys are kit/qs/listkeys.js: with windows on workspaces 2 and 10 of the
# centre monitor, Home picks the first card and End the last; Enter goes there.
overview_keys() {
	local n=overview_keys got
	color_window DEMO-CENTRE 3060c0 check-a
	hy "hl.dsp.focus({ workspace = 10 })"
	color_window DEMO-CENTRE c06030 check-b
	surface overview
	until_ok 50 ipc_up overview
	for k in Home:2 End:10; do
		ipc overview overview toggle
		layer_within DEMO-CENTRE drift-overview 30
		# Mapped is not yet the keyboard's: nothing shows when it is, so a moment.
		sleep 1.2
		wtype -k "${k%:*}" -k Return
		for _ in $(seq 30); do
			got=$(hyprctl activeworkspace -j | jq -r .id)
			[ "$got" = "${k#*:}" ] && break
			sleep 0.1
		done
		echo "check $n: ${k%:*}, Enter: workspace $got"
		[ "$got" = "${k#*:}" ] || { fail $n "${k%:*} then Enter went to workspace $got, not ${k#*:}"; return 1; }
	done
	echo "check $n: ok"
}

# A window dragged from one card onto another moves to that workspace and the overview stays
# open. Two workspaces on the centre monitor, one window each:
# the cards (Card size 30 %, 1920 × 1200, one column of two) are centred at y 408 and 792.
overview_drag() {
	local n=overview_drag got
	close_colour_windows
	hy "hl.dsp.focus({ workspace = 2 })"
	color_window DEMO-CENTRE 3060c0 check-drag-a
	hy "hl.dsp.focus({ workspace = 10 })"
	color_window DEMO-CENTRE c06030 check-drag-b
	hy "hl.dsp.focus({ workspace = 2 })"
	ipc_up overview || surface overview
	until_ok 50 ipc_up overview
	ipc overview overview toggle
	layer_within DEMO-CENTRE drift-overview 30 || { fail $n "Super+Tab opened nothing on the centre monitor"; return 1; }
	sleep 1.2
	# DRIFT_SHOWCASE_FRAMES keeps a 60 fps recording of the drag beside it (<file>.mkv).
	local S=${DRIFT_SHOWCASE_FRAMES:+${DRIFT_SHOWCASE_FRAMES%.*}} rec=""
	[ -n "$S" ] && { timeout -s INT -k 3 4 wf-recorder -y -o DEMO-CENTRE -r 60 -c libx264 -p preset=ultrafast -p crf=8 -f "$S.mkv" >"$WORK/rec-drag.log" 2>&1 & rec=$!; sleep 0.6; }
	"$CLICK" 2880 408 drag 2880 792
	[ -n "$rec" ] && wait "$rec"
	for _ in $(seq 30); do
		got=$(hyprctl clients -j | jq -r '.[] | select(.class == "check-drag-a") | .workspace.id')
		[ "$got" = 10 ] && break
		sleep 0.1
	done
	[ "$got" = 10 ] || { fail $n "the window dragged from card 1 to card 2 is on workspace $got, not 10"; ipc overview overview close; return 1; }
	names_on DEMO-CENTRE | grep -qw drift-overview || { fail $n "the drag closed the overview"; return 1; }
	got=$(hyprctl activeworkspace -j | jq -r .id)
	[ "$got" = 2 ] || { fail $n "the drag switched to workspace $got (follow = false: it stays on 2)"; ipc overview overview close; return 1; }
	# Workspace 2 stays (it is the active one): the cards keep their place; 10 holds both now.
	sleep 0.8
	ipc overview overview close
	layer_within DEMO-CENTRE drift-overview 30 gone
	close_colour_windows
	echo "check $n: ok"
}

# The last workspace goes away while the overview is open (its last window closes): a card
# is still picked and Enter acts. Before the fix the pick pointed past the end, no card had the ring
# and Enter threw a TypeError, leaving the overview open.
overview_last_gone() {
	local n=overview_last_gone got
	close_colour_windows
	hy "hl.dsp.focus({ workspace = 2 })"
	color_window DEMO-CENTRE 3060c0 check-ov-a
	hy "hl.dsp.focus({ workspace = 10 })"
	color_window DEMO-CENTRE c06030 check-ov-b
	hy "hl.dsp.focus({ workspace = 2 })"
	surface overview
	until_ok 50 ipc_up overview
	ipc overview overview toggle
	layer_within DEMO-CENTRE drift-overview 30 || { fail $n "Super+Tab opened nothing on the centre monitor"; return 1; }
	# Mapped is not yet the keyboard's: nothing shows when it is, so a moment.
	sleep 1.2
	wtype -k End
	pkill -f -- "--wayland-app-id=check-ov-b"
	until_ok 30 bash -c '! hyprctl workspaces -j | jq -e ".[] | select(.id == 10)" >/dev/null'
	hyprctl workspaces -j | jq -e '.[] | select(.id == 10)' >/dev/null && { fail $n "workspace 10 stayed after its last window closed"; ipc overview overview close; return 1; }
	sleep 0.5
	wtype -k Return
	layer_within DEMO-CENTRE drift-overview 30 gone || { fail $n "the last workspace went, then Enter left the overview open"; ipc overview overview close; close_colour_windows; return 1; }
	got=$(hyprctl activeworkspace -j | jq -r .id)
	close_colour_windows
	[ "$got" = 2 ] || { fail $n "Enter went to workspace $got, not 2 (the last card left)"; return 1; }
	! grep -q "TypeError" "$WORK/qs-overview.log" || { fail $n "the overview's log has a TypeError: $(grep -m1 TypeError "$WORK/qs-overview.log")"; return 1; }
	echo "check $n: ok"
}

# Every surface stands on kit/qs SurfaceShell and ToggleShortcuts: each answers
# `drift reload` (target "drift", a reload in its log), and the four with a toggle key open on
# the monitor named in their global and close again.
surfaces_answer() {
	local n=surfaces_answer s out pid before new app
	# The bar (run_checks started it) first.
	out=$(qs -p "$TREE/surfaces/bar/shell.qml" ipc call drift reload 2>&1)
	sleep 2
	echo "check $n: bar: reload ${out:-answered}"
	[ -z "$out" ] && grep -q "Reloading configuration" "$WORK/qs-bar.log" || { fail $n "the bar did not reload: ${out:-no reload in its log}"; return 1; }
	for s in $(cd "$TREE/surfaces" && ls -d */ | tr -d / | grep -vx bar); do
		surface "$s"
		pid=$!
		# Started is not yet answering: its IPC handlers and shortcuts come a moment after.
		sleep 2.5
		out=$(qs -p "$TREE/surfaces/$s/shell.qml" ipc call drift reload 2>&1)
		sleep 1
		grep -q "Reloading configuration" "$WORK/qs-$s.log"
		local reloaded=$?
		case $s in clipboard | overview | power | launcher) app=drift$s ;; *) app= ;; esac
		if [ -n "$app" ]; then
			before=$(names_on DEMO-CENTRE)
			hy "hl.dsp.global(\"$app:toggle-DEMO-CENTRE\")"
			for _ in $(seq 30); do
				new=$(added "$(names_on DEMO-CENTRE)" "$before")
				[ -n "$new" ] && break
				sleep 0.1
			done
			hy "hl.dsp.global(\"$app:toggle-DEMO-CENTRE\")"
			sleep 1.2
		fi
		kill $pid 2>/dev/null
		wait $pid 2>/dev/null
		echo "check $n: $s: reload ${out:-answered}${app:+, toggle opened: ${new:-nothing}}"
		[ -z "$out" ] && [ $reloaded = 0 ] || { fail $n "$s did not reload: ${out:-no reload in its log}"; return 1; }
		[ -z "$app" ] || [ -n "$new" ] || { fail $n "$s: toggle-DEMO-CENTRE opened nothing"; return 1; }
	done
	echo "check $n: ok"
}

# Workspace dots: a workspace that Hyprland makes grows in and the active pill slides; on the
# way back the emptied one shrinks away. Recorded at 60 fps: the dots' span takes steps between
# the two sizes instead of jumping.
workspace_dots_slide() {
	local n=workspace_dots_slide S=${DRIFT_SHOWCASE_FRAMES:+${DRIFT_SHOWCASE_FRAMES%.*}}
	local f=$XDG_CONFIG_HOME/drift/settings.json spans grow shrink
	jq '.driftBar.leftItems = ["workspaces"]' "$f" >"$f.new" && mv "$f.new" "$f"
	# Two workspaces of their own with a window each on the centre monitor (21 and 22): the dots
	# stand. Not the workspace the centre shows now: overview_keys leaves it on 10, and two windows
	# on one workspace left a single dot, which the widget hides (the daily run's "no dots").
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	hy "hl.dsp.focus({ workspace = 21 })"
	color_window DEMO-CENTRE 202020 check-ws
	hy "hl.dsp.focus({ workspace = 22 })"
	color_window DEMO-CENTRE 202020 check-ws2
	# The dots are there before the recording starts.
	local _
	for _ in $(seq 25); do
		[ "$(timeout 5 grim -g "1932,22 200x24" -t ppm - 2>/dev/null | tail -c $((200 * 24 * 3)) | /usr/bin/python3 "$HERE/dotspan.py" 200 24)" -gt 0 ] 2>/dev/null && break
		sleep 0.2
	done
	timeout -s INT -k 3 4 wf-recorder -y -o DEMO-CENTRE -r 60 -c libx264 -p preset=ultrafast -p crf=8 -f "$WORK/ws.mkv" >"$WORK/rec-ws.log" 2>&1 &
	local rec=$!
	sleep 0.8
	# A new, empty workspace 23, then back to 22: Hyprland removes 23 again.
	hy "hl.dsp.focus({ workspace = 23 })"
	sleep 1.2
	hy "hl.dsp.focus({ workspace = 22 })"
	wait $rec
	[ -n "$S" ] && cp "$WORK/ws.mkv" "$S.mkv"
	spans=$(ffmpeg -loglevel error -i "$WORK/ws.mkv" -vf crop=200:24:12:22 -f rawvideo -pix_fmt rgb24 - | /usr/bin/python3 "$HERE/dotspan.py" 200 24)
	[ -n "$S" ] && echo "$spans" >"$DRIFT_SHOWCASE_FRAMES"
	[ -n "$spans" ] || { fail $n "no recording: $(tail -3 "$WORK/rec-ws.log" | xargs)"; return 1; }
	echo "check $n: span per frame $(uniq <<<"$spans" | xargs)"
	local lo hi
	lo=$(head -1 <<<"$spans")
	[ "$lo" -gt 0 ] || { fail $n "no dots before the new workspace"; return 1; }
	hi=$(sort -n <<<"$spans" | tail -1)
	[ "$hi" -gt "$lo" ] || { fail $n "the dots never grew: $lo to $hi"; return 1; }
	# Up to the widest frame, from the narrowest one before it (the pill shrinks a little first,
	# 38 to 33): sizes strictly between the two, and no one step that does most of the way (main
	# jumped 38 to 54 px in one frame, then rebuilt to 24). Under load the recorder drops a frame
	# now and then (40 to 50 in one): that stays well under two thirds of the way.
	local low grow step
	read -r low grow step < <(awk -v hi="$hi" '
		$1 <= 0 { next }
		{ v[++k] = $1 }
		$1 >= hi - 2 { exit }
		END {
			t = 1
			for (i = 2; i <= k; i++) if (v[i] < v[t]) t = i
			for (i = t + 1; i <= k; i++) {
				if (v[i] > v[t] + 2 && v[i] < hi - 2 && v[i] != v[i - 1]) grow++
				if (v[i] - v[i - 1] > step) step = v[i] - v[i - 1]
			}
			print v[t], grow + 0, step + 0
		}' <<<"$spans")
	echo "check $n: $grow sizes between $low and $hi px on the way out, largest step $step px"
	[ "$grow" -ge 2 ] || { fail $n "the dots jumped from $low to $hi px ($grow sizes between)"; return 1; }
	[ $((3 * step)) -le $((2 * (hi - low))) ] || { fail $n "one step of $step px of the $((hi - low)) from $low to $hi px"; return 1; }
	echo "check $n: ok"
}

# Drawn icons are drawn again when Settings → Bar → Size changes. The centre bar's right end
# (drive, bell, quick settings: drawn icons with no number that moves) switched Small → Large while
# running must look like the bar started at Large; an icon that kept its Small picture is blurred.
bar_size_crisp() {
	local n=bar_size_crisp S=${DRIFT_SHOWCASE_FRAMES:+${DRIFT_SHOWCASE_FRAMES%.*}}
	local f=$XDG_CONFIG_HOME/drift/settings.json keep=$WORK/size-settings.json d
	cp "$f" "$keep"
	set_bar() { jq --arg s "$1" '.driftBar.size = $s | .driftBar.leftItems = [] | .driftBar.centerItems = [] | .driftBar.rightItems = ["diskSpace", "notificationBell", "quickSettings"]' "$keep" >"$f.new" && mv "$f.new" "$f"; }
	shoot() { timeout 10 grim -g "3240,0 600x56" "$WORK/size-$1.png"; [ -n "$S" ] && cp "$WORK/size-$1.png" "$S-$1.png"; }
	set_bar small
	sleep 2.5
	shoot small
	set_bar large
	sleep 2.5
	shoot live
	pkill -f -- "$TREE/surfaces/bar/shell.qml"
	sleep 1
	surface bar
	sleep 5
	shoot fresh
	cp "$keep" "$f"
	d=$(/usr/bin/python3 "$HERE/pixdiff.py" "$WORK/size-live.png" "$WORK/size-fresh.png")
	echo "check $n: pixels apart, changed live vs started at Large: $d"
	[ "$(/usr/bin/python3 "$HERE/pixdiff.py" "$WORK/size-small.png" "$WORK/size-fresh.png" | cut -d' ' -f1)" -gt 500 ] || { fail $n "Small and Large look the same: the size did not change"; return 1; }
	[ "${d%% *}" -le 60 ] || { fail $n "the bar changed to Large live differs from one started at Large in ${d%% *} pixels: an icon kept its old picture"; return 1; }
	echo "check $n: ok"
}

# No surface logged a runtime error or a binding loop while the checks ran (RUNTIME_ERRORS of
# bin/drift_lib/paths.py, which drift doctor reads the journals with). Every surface's log, the
# earlier runs of a restarted one too (make.sh: surface). What the demo home lacks on purpose is
# listed in RUNTIME_KNOWN with its reason. Last in CHECKS, and run_checks adds it to a list of names.
# Known lines, one extended regex each, with the reason after "  # ".
RUNTIME_KNOWN="
quickshell\.network: Network will not work  # the demo's system bus has no NetworkManager (make.sh)
"
runtime_errors() {
	local n=runtime_errors pattern known hits
	pattern=$(/usr/bin/python3 -c "import sys; sys.path.insert(0, sys.argv[1]); from drift_lib.paths import RUNTIME_ERRORS; print(RUNTIME_ERRORS)" "$TREE/bin") ||
		{ fail $n "could not read RUNTIME_ERRORS"; return 1; }
	# And the binding loops of the ratchet (KNOWN_LOOPS in bin/drift_lib/testing.py), each until its issue is fixed.
	known=$({ sed -n 's/  # .*//p' <<<"$RUNTIME_KNOWN"; /usr/bin/python3 -c "import sys; sys.path.insert(0, sys.argv[1]); from drift_lib.testing import KNOWN_LOOP; print(KNOWN_LOOP)" "$TREE/bin"; } | sed '/^$/d' | paste -sd'|')
	hits=$(cd "$WORK" && grep -HP -- "$pattern" qs-*.log qs-*.earlier 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | { if [ -n "$known" ]; then grep -Pv -- "$known"; else cat; fi; })
	[ -z "$hits" ] || { fail $n "$(wc -l <<<"$hits") lines: $(head -5 <<<"$hits" | tr -s ' ' | paste -sd'|')"; return 1; }
	echo "check $n: ok"
}

run_checks() {
	surface bar
	sleep 4
	local c failed=0 list=${*:-$CHECKS}
	[[ " $list " == *" runtime_errors "* ]] || list="$list runtime_errors"
	for c in $list; do
		"$c" || failed=1
	done
	return $failed
}

# Running Tasks: a task's row focuses the window its program runs in, on another monitor and on a
# workspace that is not shown, told apart from a second window of the same app; a finished task is gone
# after that, a waiting one stays; a task whose window is killed goes away by itself.
task_window() { # <workspace> <class> <command …>: a terminal of its own process
	local ws=$1 class=$2
	shift 2
	hy "hl.dsp.focus({ workspace = \"$ws\" })"
	ghostty --class="$class" -e "$@" >/dev/null 2>&1 &
	until_ok 100 window_is "$class"
}
window_is() { [ "$(hyprctl activewindow -j | jq -r .class)" = "$1" ]; }
task_state() { "$HOME/.local/bin/drift-task" list | jq -r --arg t "$1" '.[] | select(.title == $t) | .state'; }
task_is() { [ "$(task_state "$1")" = "$2" ]; }
# The popout's <n>th row, by keyboard.
task_pick() {
	ipc bar bar popout runningTasks
	layer_within "$1" drift-bar-popout 30 || return 1
	sleep 0.6
	for _ in $(seq "$2"); do wtype -k Tab; sleep 0.1; done
	wtype -k Return
	layer_within "$1" drift-bar-popout 30 gone
}
task_focus() {
	local n=task_focus f=$XDG_CONFIG_HOME/drift/settings.json tool=$HOME/.local/bin/drift-task ok=0
	cp "$f" "$WORK/settings.before"
	jq '.driftBar.rightItems = ["runningTasks"] + .driftBar.rightItems' "$f" >"$f.new" && mv "$f.new" "$f"
	hy 'hl.dsp.focus({ monitor = "DEMO-LEFT" })'
	task_window 21 com.check.agent sh -c "$tool start agent --title 'Shop redesign'; $tool waiting agent; sleep 300; :"
	task_window 22 com.check.build "$tool" run "Nightly build" -- sh -c 'until [ -e "$XDG_RUNTIME_DIR/built" ]; do sleep 0.1; done'
	hy 'hl.dsp.focus({ monitor = "DEMO-RIGHT" })'
	task_window 23 com.check.other sleep 300
	until_ok 50 task_is "Shop redesign" waiting && until_ok 50 task_is "Nightly build" running || { fail $n "the tasks did not start: $("$tool" list)"; ok=1; }
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	"$CLICK" 2880 600 move
	sleep 1
	# The one waiting is the first row; its window is on the left monitor, behind the build's workspace.
	task_pick DEMO-CENTRE 1 && until_ok 30 window_is com.check.agent || { fail $n "the waiting task's window has no focus: $(hyprctl activewindow -j | jq -r .class)"; ok=1; }
	[ "$(hyprctl monitors -j | jq -r '.[] | select(.name == "DEMO-LEFT") | .activeWorkspace.name')" = 21 ] || { fail $n "its workspace does not show"; ok=1; }
	task_is "Shop redesign" waiting || { fail $n "the waiting task is gone after the click"; ok=1; }
	touch "$XDG_RUNTIME_DIR/built"
	until_ok 50 task_is "Nightly build" done || { fail $n "the build is not finished: $(task_state "Nightly build")"; ok=1; }
	pkill -f -- '--class=com.check.build'
	pkill -f -- '--class=com.check.agent'
	until_ok 50 task_is "Shop redesign" "" || { fail $n "the task of a killed window stayed"; ok=1; }
	# A finished one whose window is open: gone after the click.
	hy 'hl.dsp.focus({ monitor = "DEMO-RIGHT" })'
	task_window 24 com.check.done sh -c "$tool clear --finished; $tool run 'Photo export' -- true; sleep 300; :"
	until_ok 50 task_is "Photo export" done || { fail $n "the export is not finished"; ok=1; }
	hy 'hl.dsp.focus({ workspace = "23" })'
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	"$CLICK" 2880 600 move
	sleep 1
	task_pick DEMO-CENTRE 1 && until_ok 30 window_is com.check.done || { fail $n "the finished task's window has no focus: $(hyprctl activewindow -j | jq -r .class)"; ok=1; }
	until_ok 30 task_is "Photo export" "" || { fail $n "the finished task stayed after the click"; ok=1; }
	pkill -f -- '--class=com.check'
	cp "$WORK/settings.before" "$f.new" && mv "$f.new" "$f"
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	[ $ok = 0 ] && echo "check $n: ok"
	return $ok
}

# The same with Claude Code's sessions, all made up: two programs that keep a session file each, one of
# them in a window of a second profile. The one that ended with a question waits, its row focuses its
# window; a finished one is gone after that.
claude_session() { # <workspace> <class> <id> <title> <last words> <profile folder>
	printf '{"type": "assistant", "message": {"content": [{"type": "text", "text": "%s"}]}}\n' "$5" >"$HOME/.claude/projects/demo/$3.jsonl"
	# Its own process number and start, as a session writes them; `sh` is the app of that profile.
	# shellcheck disable=SC2016 # the inner shell expands it
	task_window "$1" "$2" sh -c 'printf "{\"sessionId\": \"%s\", \"name\": \"%s\", \"status\": \"idle\", \"statusUpdatedAt\": %s000, \"pid\": %s, \"procStart\": \"%s\", \"kind\": \"interactive\"}" "$1" "$2" "$(date +%s)" "$$" "$(cut -d" " -f22 /proc/$$/stat)" >"$HOME/.claude/sessions/$1.json"; sleep 300; :' sh "$3" "$4" "--user-data-dir=/demo/$6"
}
claude_is() { [ "$(jq -r --arg t "$1" '.tasks[] | select(.title == $t) | .state' "$XDG_RUNTIME_DIR/drift/task/claude.json")" = "$2" ]; }
claude_sessions() {
	local n=claude_sessions f=$XDG_CONFIG_HOME/drift/settings.json ok=0
	cp "$f" "$WORK/settings.before"
	mkdir -p "$HOME/.claude/sessions" "$HOME/.claude/projects/demo"
	jq '.driftBar.rightItems = ["runningTasks"] + .driftBar.rightItems | .driftRunningTasks.claudeSessions = true' "$f" >"$f.new" && mv "$f.new" "$f"
	hy 'hl.dsp.focus({ monitor = "DEMO-LEFT" })'
	claude_session 31 com.check.one one "Shop redesign" "Which colour do you want?" Claude
	hy 'hl.dsp.focus({ monitor = "DEMO-RIGHT" })'
	claude_session 32 com.check.two two "Field notes" "All done." Claude-Work
	hy 'hl.dsp.focus({ workspace = "33" })'
	until_ok 50 claude_is "Shop redesign" waiting && until_ok 50 claude_is "Field notes" done || { fail $n "the sessions are not read: $(cat "$XDG_RUNTIME_DIR/drift/task/claude.json")"; ok=1; }
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	"$CLICK" 2880 600 move
	sleep 1
	if [ -n "${DRIFT_SHOWCASE_FRAMES:-}" ]; then
		ipc bar bar popout runningTasks
		sleep 1.5
		grim -g "3000,0 840x420" "${DRIFT_SHOWCASE_FRAMES%.txt}.png"
		ipc bar bar popout runningTasks
		layer_within DEMO-CENTRE drift-bar-popout 30 gone
	fi
	task_pick DEMO-CENTRE 2 && until_ok 30 window_is com.check.two || { fail $n "the finished session's window has no focus: $(hyprctl activewindow -j | jq -r .class)"; ok=1; }
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	sleep 0.5
	task_pick DEMO-CENTRE 1 && until_ok 30 window_is com.check.one || { fail $n "the waiting session's window has no focus: $(hyprctl activewindow -j | jq -r .class)"; ok=1; }
	# The finished one was clicked away: with the waiting one's window closed nothing is left to show.
	pkill -f -- '--class=com.check.one'
	until_ok 50 claude_is "Shop redesign" "" || { fail $n "the session of a closed window stayed"; ok=1; }
	pkill -f -- '--class=com.check'
	cp "$WORK/settings.before" "$f.new" && mv "$f.new" "$f"
	hy 'hl.dsp.focus({ monitor = "DEMO-CENTRE" })'
	until_ok 50 reader_gone || { fail $n "the reader runs on with its setting off"; ok=1; }
	[ $ok = 0 ] && echo "check $n: ok"
	return $ok
}
reader_gone() { ! pgrep -f "$HOME/.local/bin/drift-claude-tasks watch" >/dev/null; }

# the Displays page's dragged arrangement, through drift-displays as the page sends it: the
# left and centre outputs swapped are swapped in hyprctl monitors after "keep", and back after the
# time runs out without an answer. The outputs are put back at the end.
displays_xs() { hyprctl monitors -j | jq -r '[.[] | select(.name | startswith("DEMO-")) | "\(.name)=\(.x)"] | sort | join(" ")'; }
# The layout value: every output that is on at its x (by drift-displays' name for it), left and centre swapped when $1 is "swap".
displays_layout() {
	hyprctl monitors -j | jq -c --arg how "$1" 'map(select(.disabled | not) | {
		key: ((.description | sub("\\s*\\([A-Za-z]+-[\\w-]+\\)$"; "")) as $d | if $d == "" then .name else $d end),
		value: [(if $how == "swap" and .name == "DEMO-LEFT" then 1920 elif $how == "swap" and .name == "DEMO-CENTRE" then 0
			elif .name == "DEMO-LEFT" then 0 elif .name == "DEMO-CENTRE" then 1920 else .x end), .y]}) | from_entries'
}
displays_swapped() { [ "$(displays_xs)" = "DEMO-CENTRE=0 DEMO-LEFT=1920 DEMO-RIGHT=3840" ]; }
# $start: displays_layout_swap's.
displays_at_start() { [ "$(displays_xs)" = "$start" ]; }
displays_layout_swap() {
	local n=displays_layout_swap tool="$TREE/bin/drift-displays" start pid shown focused out w
	close_colour_windows
	start=$(displays_xs)
	# The focused monitor and each output's workspace, put back at the end with the outputs.
	shown=$(hyprctl monitors -j | jq -r '.[] | select(.name | startswith("DEMO-")) | "\(.name) \(.activeWorkspace.name)"')
	focused=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')
	[ "$start" = "DEMO-CENTRE=1920 DEMO-LEFT=0 DEMO-RIGHT=3840" ] || { fail $n "the outputs are not where the showcase put them: $start"; return 1; }
	DRIFT_DISPLAYS_TIMEOUT=3 "$tool" try DEMO-LEFT layout "$(displays_layout swap)" >"$WORK/displays-try.log" 2>&1 &
	pid=$!
	until_ok 50 displays_swapped || { kill $pid 2>/dev/null; fail $n "not swapped while trying: $(displays_xs) ($(cat "$WORK/displays-try.log"))"; return 1; }
	wait $pid
	until_ok 50 displays_at_start || { fail $n "no answer, yet not back: $(displays_xs)"; return 1; }
	"$tool" try DEMO-LEFT layout "$(displays_layout swap)" >"$WORK/displays-try.log" 2>&1 &
	pid=$!
	until_ok 50 displays_swapped || { kill $pid 2>/dev/null; fail $n "not swapped the second time: $(displays_xs)"; return 1; }
	"$tool" keep
	wait $pid
	displays_swapped || { fail $n "kept, yet not swapped: $(displays_xs)"; return 1; }
	"$tool" try DEMO-LEFT layout "$(displays_layout back)" >/dev/null 2>&1 &
	pid=$!
	until_ok 50 displays_at_start
	"$tool" keep
	wait $pid
	[ "$(displays_xs)" = "$start" ] || { fail $n "the outputs did not go back to their places: $(displays_xs)"; return 1; }
	while read -r out w; do
		hy "hl.dsp.workspace.move({ workspace = \"$w\", monitor = \"$out\" })"
		hy "hl.dsp.focus({ monitor = \"$out\" })"
		hy "hl.dsp.focus({ workspace = \"$w\" })"
	done <<<"$shown"
	hy "hl.dsp.focus({ monitor = \"$focused\" })"
	[ "$(hyprctl monitors -j | jq -r '.[] | select(.name | startswith("DEMO-")) | "\(.name) \(.activeWorkspace.name)"')" = "$shown" ] ||
		{ fail $n "the workspaces did not go back: $(hyprctl monitors -j | jq -c '[.[] | {(.name): .activeWorkspace.name}]')"; return 1; }
	echo "check $n: ok"
}

# How long drift · Settings takes from its start to its window (mapped in Hyprland), five
# starts in a row (the first compiles the QML: the work home's cache is new). Prints the times and
# the slowest phases Quickshell logs; it fails only when no window comes.
settings_start() {
	local n=settings_start i t0 t1 pid times="" ok=0
	for i in 1 2 3 4 5; do
		t0=$(date +%s%3N)
		QS_APP_ID=drift-settings qs -p "$TREE/surfaces/settings/shell.qml" --log-times -v >"$WORK/qs-settings-start-$i.log" 2>&1 &
		pid=$!
		t1=""
		for _ in $(seq 600); do
			if hyprctl clients -j | jq -e '.[] | select(.class == "drift-settings")' >/dev/null; then
				t1=$(date +%s%3N)
				break
			fi
			sleep 0.01
		done
		if [ -z "$t1" ]; then
			fail $n "start $i: no window within the time"
			ok=1
		else
			times="$times $((t1 - t0))"
		fi
		sleep 2
		ipc settings settings close
		for _ in $(seq 100); do kill -0 $pid 2>/dev/null || break; sleep 0.05; done
		kill $pid 2>/dev/null
		sleep 0.5
	done
	echo "check $n: ms from the start to the window:$times"
	[ $ok = 0 ] && echo "check $n: ok"
	return $ok
}
