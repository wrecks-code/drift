# shellcheck shell=bash
# The README's pictures, sourced inside the nested session of tests/showcase/make.sh (`make.sh
# --pictures [name …]`): one function per picture, in this order. Each ends with the screen as it
# found it, so a clip's loop does not jump. Helpers (make.sh): surface, ipc, hy, still, clip (+ `wait
# $CLIP`), $CLICK. One output, 2560 × 1440 at scale 1; the crops are in its pixels (w:h:x:y).

PICTURES="hero launcher notifications osd settings"

# Wait for <n> windows of a class (at most 10 s): window <class> <n>.
window() {
	local _
	for _ in $(seq 100); do
		[ "$(hyprctl clients -j | jq --arg c "$1" '[.[] | select(.class == $c)] | length')" = "$2" ] && return 0
		sleep 0.1
	done
	echo "showcase: WARN not $2 windows $1"
}
workspace() {
	hy "hl.dsp.focus({ workspace = \"$1\" })"
	sleep "${2:-1}"
}
# The pointer from one place to another, eased, as a hand moves it: glide x1 y1 x2 y2 seconds.
glide() {
	awk -v a="$1" -v b="$2" -v c="$3" -v d="$4" -v t="$5" 'BEGIN {
		n = int(t * 60)
		for (i = 0; i <= n; i++) { p = i / n; p = p * p * (3 - 2 * p); printf "%d %d\n", a + (c - a) * p, b + (d - b) * p }
	}' | "$CLICK" glide
}
volume() { timeout 3 pw-cli s "$(pw_node demo-speakers)" Props "{ channelVolumes: [ $1, $1 ] }" >/dev/null; }
notification() { notify-send -a "$1" -i "$2" "$3" "$4" -t "$5"; }

# The dock under the pointer, the launcher opens a terminal, Quick Settings, the overview, a notification.
hero() {
	clip hero 14.8 full
	glide 1000 1190 880 1350 0.35
	glide 880 1350 1700 1350 1.5
	glide 1700 1350 1500 1130 0.35
	sleep 0.3
	ipc launcher launcher open
	sleep 0.6
	wtype -d 130 "ghos"
	sleep 0.5
	wtype -k Return
	window com.mitchellh.ghostty 1
	sleep 1.4
	ipc bar bar popout quickSettings
	sleep 1.3
	ipc bar bar popout quickSettings
	sleep 0.5
	ipc overview overview toggle
	sleep 1.3
	ipc overview overview close
	sleep 0.5
	notification Calendar org.gnome.Calendar "Walk along the river" "Tomorrow at 10:00" 2200
	sleep 1.2
	hy 'hl.dsp.window.close({ window = "class:^com.mitchellh.ghostty$" })'
	wait "$CLIP"
	window com.mitchellh.ghostty 0
}

launcher() {
	# Opened once before: the last search's rows show for two frames of the next opening.
	ipc launcher launcher open
	sleep 0.6
	ipc launcher launcher close
	sleep 1
	clip launcher 7.4 "1320:742:620:225"
	ipc launcher launcher open
	sleep 0.8
	wtype -d 130 "wall"
	sleep 1.1
	wtype -k BackSpace -k BackSpace -k BackSpace -k BackSpace -d 60 "7 km in miles"
	sleep 2.3
	ipc launcher launcher close
	wait "$CLIP"
}

notifications() {
	clip notifications 7.4 "1220:456:1340:0"
	notification Calendar org.gnome.Calendar "Walk along the river" "Tomorrow at 10:00" 5200
	sleep 0.8
	notification Maps org.gnome.Maps "Map downloaded" "The valley is ready to use offline" 4400
	wait "$CLIP"
}

# 72, 77, 82 %: PipeWire's value is the cube of the shown one.
osd() {
	volume 0.301
	sleep 3.5
	clip osd 5.6 "1220:456:670:984"
	for v in 0.373 0.457 0.551; do
		volume $v
		sleep 0.35
	done
	wait "$CLIP"
}

settings() {
	workspace 3
	local at
	at=$(hyprctl clients -j | jq -r '.[] | select(.class == "drift-settings") | "\(.size[0] + 112):\(.size[1] + 112):\(.at[0] - 56):\(.at[1] - 56)"')
	still settings "$at"
	workspace 1
}

run_pictures() {
	local s
	volume 0.301
	for s in bar dock launcher overview notifications osd; do surface $s; done
	"$TREE/bin/drift-wallpaper" >"$WORK/wallpaper.log" 2>&1 &
	sleep 2
	# What the overview shows beside the terminal's workspace: a folder and the settings app.
	workspace 2
	nemo "$HOME/field-notes/photos" >"$WORK/nemo.log" 2>&1 &
	window nemo 1
	workspace 3
	QS_APP_ID=drift-settings surface settings
	sleep 3
	ipc settings settings open driftStyle
	window drift-settings 1
	sleep 2
	workspace 1
	# The programs' start is over before the first picture.
	sleep 4
	for s in ${*:-$PICTURES}; do
		"$s"
		sleep 1
	done
}

# A session to try things in: `make.sh --keep --pictures live`, then `echo '<command>' >/tmp/ds.*/live`
# runs it here (output in live.log), `echo end` ends it.
live() {
	mkfifo "$WORK/live"
	echo "showcase: live: $WORK/live"
	local line
	while :; do
		read -r line <"$WORK/live" || continue
		[ "$line" = end ] && break
		eval "$line" >>"$WORK/live.log" 2>&1
		echo "-- done: $line" >>"$WORK/live.log"
	done
}
