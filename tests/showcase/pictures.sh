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

# The film's screen: 1600 × 900 at scale 2, so the bar and the titles can be read where the film is
# small. The dock starts again, or its icons stay as large as they were loaded.
screen() {
	hyprctl eval "hl.monitor({ output = \"$MON\", mode = \"$1@60\", position = \"0x0\", scale = $2 })" >/dev/null
	sleep 1
	qs kill -p "$TREE/surfaces/dock/shell.qml" >/dev/null 2>&1
	sleep 0.5
	surface dock
	sleep 3
}
focus() { hy "hl.dsp.focus({ direction = \"$1\" })"; }

# The launcher opens a terminal, a folder and a second terminal tile beside it, two windows change
# places, a notification runs out, the overview, and the windows close one after the other.
hero() {
	screen 3200x1800 2
	export DRIFT_SHOWCASE_LAYOUT=1600x900
	clip hero 25.4 "1600:900:0:0"
	glide 700 700 560 850 0.3
	glide 560 850 1040 850 1.0
	glide 1040 850 1000 690 0.3
	ipc launcher launcher open
	sleep 0.6
	wtype -d 120 "ghos"
	sleep 0.4
	wtype -k Return
	window com.mitchellh.ghostty 1
	sleep 1.9
	nemo "$HOME/field-notes/photos" >"$WORK/nemo-film.log" 2>&1 &
	window nemo 2
	sleep 2
	ghostty >"$WORK/ghostty-film.log" 2>&1 &
	window com.mitchellh.ghostty 2
	sleep 2
	focus left
	sleep 1.1
	hy 'hl.dsp.window.move({ direction = "right" })'
	sleep 1.8
	notification Calendar org.gnome.Calendar "Walk along the river" "Tomorrow at 10:00" 5000
	sleep 6
	ipc overview overview toggle
	sleep 1.2
	ipc overview overview close
	sleep 0.8
	for _ in 1 2 3; do
		hy 'hl.dsp.window.close()'
		sleep 0.8
	done
	wait "$CLIP"
	screen 2560x1440 1
	export DRIFT_SHOWCASE_LAYOUT=2560x1440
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
