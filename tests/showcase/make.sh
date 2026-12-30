#!/usr/bin/env bash
# A nested Hyprland with demo content only and Drift's surfaces from this checkout: the README's
# pictures (pictures.sh) and the checks of checks.sh. Nothing appears on the desktop and none has to
# run: Hyprland's own window opens in a headless sway of this run.
#
#   tests/showcase/make.sh --pictures …  the README's pictures (all, or these names), to docs/media/showcase/
#   tests/showcase/make.sh --check …    the checks of checks.sh (all, or these names); exits 1 if one fails
#   tests/showcase/make.sh --keep …     keep the work folder (/tmp/ds.*) to look at
#   DRIFT_SHOWCASE_OUT=<folder> …       the pictures go there instead
#   DRIFT_SHOWCASE_WALLPAPER=<file> …   with this wallpaper, to try one
#   DRIFT_SHOWCASE_GPU=<render node> …  draw on this GPU (default: the first one)
#   DRIFT_SHOWCASE_FRAMES=<file.txt> …  a check that records (notif_group_motion) keeps its numbers there
#                                       and its recording beside it (<file>.mkv)
#   DRIFT_SHOT=<folder> …               the check pick_up keeps its pictures there
#
# Nothing of the machine shows: its own HOME and XDG folders, the settings and apps of
# this folder, made-up weather (weather.mjs), a private session bus, a private system bus with the
# tests' fake BlueZ and UPower (the pictures: also a NetworkManager, fake_nm.py; the checks have none,
# Wi-Fi shows "No adapter"), a
# PipeWire of its own with one made-up speaker and microphone (and a WirePlumber that only links), a
# made-up day (demo.py: calendar, work time, update news, clipboard history), a made-up backlight, and
# stand-ins for systemctl, loginctl, nmcli & co. (Hyprland itself runs `systemctl --user
# import-environment` at start: the stand-in keeps it from the desktop's systemd). What is looked at
# are headless outputs of the nested Hyprland (hyprland.lua): three for the checks (left, centre,
# right), one for the pictures. Bar popouts open with `qs ipc call bar popout
# <widget id>`. Needs Hyprland 0.56+, qs and the programs checked below. One nested
# Hyprland at a time (~/.cache/drift-nested.lock); it is ended by its process group, never by
# `timeout`.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TREE=$(cd "$HERE/../.." && pwd)

if [ "${1:-}" = --inner ]; then
	# ---- inside the private session bus, with the demo environment ----
	WORK=$2
	shift 2
	trap 'kill $(jobs -p) 2>/dev/null; wait 2>/dev/null' EXIT

	# The system bus is a private one too: the fakes are all there is on it.
	dbus-daemon --nofork --config-file="$WORK/bus.conf" --print-address=3 3>"$WORK/system-bus" &
	for _ in $(seq 50); do [ -s "$WORK/system-bus" ] && break; sleep 0.1; done
	DBUS_SYSTEM_BUS_ADDRESS=$(head -1 "$WORK/system-bus")
	export DBUS_SYSTEM_BUS_ADDRESS
	DRIFT_FAKE_PROFILES=power-saver,balanced,performance DRIFT_FAKE_BATTERY=1 DRIFT_FAKE_DEVICES=$([ "$DRIFT_SHOWCASE_MODE" = check ] && echo 1) /usr/bin/python3 "$TREE/tests/qml/powerprofiles/fake_power.py" serve &
	/usr/bin/python3 "$TREE/tests/qml/bluetooth/fake_bluez.py" serve &
	[ "$DRIFT_SHOWCASE_MODE" = check ] || /usr/bin/python3 "$HERE/fake_nm.py" >"$WORK/nm.log" 2>&1 &
	pipewire -c "$HERE/pipewire.conf" >"$WORK/pipewire.log" 2>&1 &
	for _ in $(seq 50); do [ -S "$XDG_RUNTIME_DIR/pipewire-0" ] && break; sleep 0.1; done
	# Its session manager, only linking streams (wireplumber.conf): what the privacy indicator counts.
	wireplumber -p showcase >"$WORK/wireplumber.log" 2>&1 &
	for _ in $(seq 50); do timeout 3 pw-cli ls Metadata 2>/dev/null | grep -q 'metadata.name = "default"' && break; sleep 0.1; done
	pw_node() { timeout 3 pw-cli ls Node | awk -v n="\"$1\"" '$1 == "id" { id = $2 } $1 == "node.name" && $3 == n { sub(",", "", id); print id }'; }
	timeout 3 pw-metadata -n default 0 default.configured.audio.sink '{"name":"demo-speakers"}' Spa:String:JSON >/dev/null
	timeout 3 pw-metadata -n default 0 default.configured.audio.source '{"name":"demo-microphone"}' Spa:String:JSON >/dev/null
	timeout 3 pw-cli s "$(pw_node demo-speakers)" Props '{ channelVolumes: [ 0.25, 0.25 ] }' >/dev/null
	timeout 3 pw-cli s "$(pw_node demo-microphone)" Props '{ channelVolumes: [ 0.6, 0.6 ] }' >/dev/null

	# From the work folder: a core file of anything it starts lands there, not in the checkout.
	cd "$WORK" || exit 1
	# The desktop Hyprland opens its window on: a headless sway of this run, so nothing shows on the
	# real one and none has to run. Without its socket Hyprland would look for a real screen: no start.
	mkdir -m 700 "$WORK/s"
	# A copy: the installed one has a capability, with which the loader takes no preload.
	cp "$(command -v sway)" "$WORK/sway"
	printf 'xwayland disable\n' >"$WORK/sway.conf"
	LD_PRELOAD=$WORK/sway6.so XDG_RUNTIME_DIR=$WORK/s WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=gles2 LIBSEAT_BACKEND=noop \
		${DRIFT_SHOWCASE_GPU:+env WLR_RENDER_DRM_DEVICE="$DRIFT_SHOWCASE_GPU"} \
		"$WORK/sway" --unsupported-gpu -c "$WORK/sway.conf" >"$WORK/sway.log" 2>&1 &
	for _ in $(seq 100); do [ -S "$WORK/s/wayland-1" ] && break; sleep 0.1; done
	[ -S "$WORK/s/wayland-1" ] || { echo "showcase: the headless sway did not start (log: $WORK/sway.log)"; exit 1; }
	WAYLAND_DISPLAY=$WORK/s/wayland-1 prlimit --core=1:1 Hyprland -c "$XDG_CONFIG_HOME/hypr/hyprland.lua" >"$WORK/hyprland.log" 2>&1 &
	for _ in $(seq 100); do ls "$XDG_RUNTIME_DIR"/hypr/*/.socket.sock >/dev/null 2>&1 && break; sleep 0.1; done
	HYPRLAND_INSTANCE_SIGNATURE=$(ls "$XDG_RUNTIME_DIR/hypr" | head -1)
	export HYPRLAND_INSTANCE_SIGNATURE
	for _ in $(seq 100); do
		WAYLAND_DISPLAY=$(ls "$XDG_RUNTIME_DIR" | grep -m1 '^wayland-[0-9]*$')
		[ -n "$WAYLAND_DISPLAY" ] && hyprctl monitors -j 2>/dev/null | grep -q '"name"' && break
		sleep 0.1
	done
	export WAYLAND_DISPLAY
	[ -n "$WAYLAND_DISPLAY" ] || { echo "showcase: the nested Hyprland did not start (log: $WORK/hyprland.log)"; exit 1; }
	outputs="DEMO-LEFT DEMO-CENTRE DEMO-RIGHT"
	[ "$DRIFT_SHOWCASE_MODE" = check ] || outputs=DEMO-CENTRE
	for name in $outputs; do hyprctl output create headless "$name" >/dev/null; done
	sleep 1
	MON=DEMO-CENTRE
	hyprctl configerrors >"$WORK/configerrors"
	hyprctl monitors -j | grep -q "\"$MON\"" || { echo "showcase: no headless output $MON"; exit 1; }
	hyprctl dispatch "hl.dsp.focus({ monitor = \"$MON\" })" >/dev/null

	# The headless sway has no pointer and no keyboard. A virtual one of each that stays keeps the seat
	# as it is while click.c and wtype come and go; without them a surface misses what they do.
	wtype -s 3600000 &
	sleep 3600 | "$WORK/click" glide &
	sleep 0.5

	# What checks.sh and pictures.sh use.
	# A restarted surface's earlier log is kept for the check runtime_errors.
	surface() {
		[ -s "$WORK/qs-$1.log" ] && cat "$WORK/qs-$1.log" >>"$WORK/qs-$1.earlier"
		qs -p "$TREE/surfaces/$1/shell.qml" >"$WORK/qs-$1.log" 2>&1 &
	}
	ipc() {
		local s=$1
		shift
		qs -p "$TREE/surfaces/$s/shell.qml" ipc call "$@" >/dev/null
	}
	hy() { hyprctl dispatch "$1" >/dev/null; }
	# Pixel at global x y as "r g b" (a 1×1 PPM from grim: the last three bytes).
	pixel() { timeout 10 grim -g "$1,$2 1x1" -t ppm - | tail -c 3 | od -An -tu1 | xargs; }
	CLICK=$WORK/click
	if [ "$DRIFT_SHOWCASE_MODE" = check ]; then
		. "$HERE/checks.sh"
		. "$HERE/pickup.sh"
		run_checks "$@"
		exit $?
	fi
	mkdir "$WORK/raw"
	# A crop of the output, w:h:x:y or full, as grim and wf-recorder take it.
	region() {
		local w h x y
		IFS=: read -r w h x y <<<"${1/full/2560:1440:0:0}"
		echo "$x,$y ${w}x$h"
	}
	# still <name> <crop>
	still() {
		timeout 10 grim -g "$(region "$2")" "$WORK/raw/$1.png" && echo "still $1" >>"$WORK/manifest" && echo "showcase: $1"
	}
	# clip <name> <seconds> <crop>, recording in the background; `wait $CLIP` ends it. What it shows
	# last must be what it shows first, or the loop jumps: no clip runs across a full minute, where
	# the bar's clock changes.
	clip() {
		local left=$((60 - 10#$(date +%S)))
		[ "$left" -gt $((${2%.*} + 3)) ] || sleep $((left + 1))
		timeout -s INT -k 3 "$2" wf-recorder -y -g "$(region "$3")" -r 60 -c libx264rgb -x bgr0 -p preset=ultrafast -p crf=0 -f "$WORK/raw/$1.mkv" >"$WORK/rec-$1.log" 2>&1 &
		CLIP=$!
		echo "clip $1" >>"$WORK/manifest"
		echo "showcase: $1"
		sleep 0.9
	}
	export DRIFT_SHOWCASE_LAYOUT=2560x1440
	. "$HERE/pictures.sh"
	run_pictures "$@"
	exit 0
fi

# ---- outside: the demo home, the lock, the nested session ----
# An error in an expansion makes bash leave the block above: the inner run must not start another.
[ -z "${DRIFT_SHOWCASE_INNER:-}" ] || exit 1
KEEP=0
MODE=""
while :; do
	case ${1:-} in
	--keep) KEEP=1 ;;
	--check) MODE=check ;;
	--pictures) MODE=pictures ;;
	*) break ;;
	esac
	shift
done
[ -n "$MODE" ] || { echo "usage: make.sh [--keep] --check | --pictures [name …]"; exit 2; }
OUT=${DRIFT_SHOWCASE_OUT:-$TREE/docs/media/showcase}
TOOLS="Hyprland hyprctl sway prlimit qs grim ffmpeg wtype node dbus-run-session dbus-daemon pipewire pw-cli pw-metadata wireplumber
	flock awww-daemon jq ghostty notify-send gdbus wf-recorder cliphist cc wayland-scanner pkg-config"
if [ $MODE = check ]; then TOOLS="$TOOLS hyprlock mpv pw-record socat"; else TOOLS="$TOOLS nemo eza bat magick ffprobe webpmux"; fi
missing=""
for tool in $TOOLS; do
	command -v "$tool" >/dev/null || missing="$missing $tool"
done
/usr/bin/python3 -c "import gi" 2>/dev/null || missing="$missing python-gobject"
/usr/bin/python3 -c "import icalendar, recurring_ical_events" 2>/dev/null || missing="$missing python-icalendar python-recurring-ical-events"
if [ $MODE = pictures ]; then
	/usr/bin/python3 -c "import PIL" 2>/dev/null || missing="$missing python-pillow"
	for dir in /usr/share/icons/Papirus-Dark /usr/share/icons/Bibata-Modern-Classic; do [ -d $dir ] || missing="$missing $dir"; done
fi
[ -z "$missing" ] || { echo "showcase: missing:$missing (drift deps)"; exit 1; }
# Earlier runs' folders: a run killed before its trap, or a failed one's logs, stays in /tmp,
# which is RAM on a tmpfs. One a day old that no process uses goes.
in_use() {
	for p in /proc/[0-9]*/environ; do
		grep -aqs "XDG_RUNTIME_DIR=$1/r" "$p" 2>/dev/null && return 0
	done
	return 1
}
for old in $(find /tmp -maxdepth 1 -name 'ds.??????' -type d -user "$(id -u)" -mmin +1440 2>/dev/null); do
	in_use "$old" || rm -rf "$old"
done

# A short path: a socket path has 108 bytes, and Hyprland's (run dir, hypr/, a 60-character
# instance name, .socket2.sock) does not fit under a longer one: Quickshell then finds no Hyprland.
WORK=$(mktemp -d /tmp/ds.XXXXXX)
H=$WORK/home
RUN=$WORK/r
mkdir -p "$RUN" "$H/.config/drift" "$H/.config/hypr" "$H/.config/ghostty" "$H/.local/state/drift/dock" "$H/.cache/drift" \
	"$H/.local/share/icons/hicolor/scalable/apps" "$H/Pictures" "$WORK/share" "$WORK/stubs"
chmod 700 "$RUN"
# A virtual pointer (click.c), built here from the protocol beside it: the checks' clicks.
{
	P=$HERE/wlr-virtual-pointer-unstable-v1.xml
	wayland-scanner client-header "$P" "$WORK/wlr-virtual-pointer-unstable-v1.h" &&
		wayland-scanner private-code "$P" "$WORK/vp.c" &&
		cc -O2 -I"$WORK" -o "$WORK/click" "$HERE/click.c" "$WORK/vp.c" $(pkg-config --cflags --libs wayland-client) &&
		cc -O2 -shared -fPIC -o "$WORK/sway6.so" "$HERE/sway6.c" ||
		{ echo "showcase: could not build click.c or sway6.c"; exit 1; }
}

# The demo home: settings, colours, Hyprland's look from them, apps, fonts, weather, wallpaper.
SETTINGS=$HERE/settings.json
[ $MODE = check ] || SETTINGS=$HERE/pictures.json
cp "$SETTINGS" "$H/.config/drift/settings.json"
DRIFT_HOME=$H "$TREE/bin/drift" theme >/dev/null
DRIFT_HOME=$H "$TREE/bin/drift" apply >/dev/null
ln -s "$TREE/hypr/drift" "$H/.config/hypr/drift"
# The surfaces where `drift install` links them: binds.lua binds only for one that is there, the click
# that closes a panel open on another monitor too.
mkdir -p "$H/.config/quickshell"
for d in "$TREE"/surfaces/*/shell.qml; do d=${d%/shell.qml}; ln -s "$d" "$H/.config/quickshell/${d##*/}"; done
cp "$HERE/hyprland.lua" "$H/.config/hypr/hyprland.lua"
printf 'theme = drift\nfont-size = 12\nwindow-padding-x = 14\nwindow-padding-y = 10\nconfirm-close-surface = false\ngtk-single-instance = false\nwindow-decoration = none\ncursor-style-blink = false\nshell-integration = none\n' >"$H/.config/ghostty/config"
cp "$TREE/docs/media/logo/drift.svg" "$H/.local/share/icons/hicolor/scalable/apps/drift.svg"
# The apps' own icons (hicolor, Adwaita's look), as on a fresh GNOME: a theme that falls back to Adwaita.
mkdir -p "$H/.local/share/icons/Showcase/256x256/apps"
printf '[Icon Theme]\nName=Showcase\nInherits=Adwaita,hicolor\nDirectories=256x256/apps\n\n[256x256/apps]\nSize=256\nType=Fixed\n' >"$H/.local/share/icons/Showcase/index.theme"
[ -d "$HOME/.local/share/fonts" ] && ln -s "$HOME/.local/share/fonts" "$H/.local/share/fonts"
# Only the demo apps: the machine's own .desktop files stay out of the launcher and the dock.
mkdir -p "$WORK/share/applications"
cp "$HERE"/apps/*.desktop "$WORK/share/applications/"
cp "$TREE/parts/settings/drift-settings.desktop" "$WORK/share/applications/"
for d in icons glib-2.0 mime themes glycin-loaders wireplumber; do [ -e "/usr/share/$d" ] && ln -s "/usr/share/$d" "$WORK/share/$d"; done
mkdir -p "$H/.local/state/drift/launcher"
printf '{"firefox": {"usageCount": 40}, "com.mitchellh.ghostty": {"usageCount": 36}, "nemo": {"usageCount": 24}, "org.gnome.Calendar": {"usageCount": 20}, "org.gnome.Papers": {"usageCount": 16}, "org.gnome.clocks": {"usageCount": 12}}\n' >"$H/.local/state/drift/launcher/seed.json"
printf '["firefox", "nemo", "com.mitchellh.ghostty", "org.gnome.Calendar", "org.gnome.Papers", "drift-settings"]\n' >"$H/.local/state/drift/dock/pins.json"
LAT=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["driftRegion"]["latitude"])' "$SETTINGS")
LON=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["driftRegion"]["longitude"])' "$SETTINGS")
node "$HERE/weather.mjs" "$LAT" "$LON" >"$H/.cache/drift/weather.json"
# The wallpaper and the clipboard history's pictures: plain ones, no check looks at them.
mkdir -p "$H/Documents" "$H/Downloads" "$H/Music" "$H/Videos"
pic() { ffmpeg -nostdin -loglevel error -y -f lavfi -i "color=0x334455:s=$2x$(($2 * 5 / 8))" -frames:v 1 "$1"; }
pic "$H/Pictures/Ribbons.jpg" 2880
pic "$H/Pictures/Petals.jpg" 1920
pic "$H/Pictures/Glass.jpg" 1920
python3 "$HERE/thumbs.py" "$H/Pictures" "$H/.cache/thumbnails"
printf '{"wallpaperPath": "%s"}\n' "$H/Pictures/Ribbons.jpg" >"$H/.local/state/drift/session.json"
ICONS=Showcase
GSETTINGS=memory
if [ $MODE = pictures ]; then
	# As a desktop in use looks: Papirus, few large icons in the dock, the wallpaper, a folder of walks
	# with photos (parts of the wallpaper), and GTK told the same fonts and icons.
	ICONS=Papirus-Dark
	GSETTINGS=keyfile
	WALLPAPER=${DRIFT_SHOWCASE_WALLPAPER:-$HERE/wallpaper.jpg}
	printf '{"wallpaperPath": "%s"}\n' "$WALLPAPER" >"$H/.local/state/drift/session.json"
	printf '["firefox", "com.mitchellh.ghostty", "nemo", "org.gnome.Calendar", "org.gnome.Maps", "org.gnome.Showtime", "drift-settings"]\n' >"$H/.local/state/drift/dock/pins.json"
	printf '{"firefox": {"usageCount": 40}, "com.mitchellh.ghostty": {"usageCount": 36}, "nemo": {"usageCount": 24}, "org.gnome.Calendar": {"usageCount": 20}, "org.gnome.Maps": {"usageCount": 16}, "org.gnome.Showtime": {"usageCount": 12}}\n' >"$H/.local/state/drift/launcher/seed.json"
	mkdir -p "$H/field-notes/walks" "$H/field-notes/photos" "$H/.config/glib-2.0/settings"
	(cd "$H/field-notes" && touch walks/along-the-river.md walks/beech-woods.md walks/ridge-path.md README.md)
	cp "$HERE/walks.py" "$H/field-notes/build.py"
	n=0
	for photo in west-ridge snow-peak pine-slope still-water boulder rocky-bank pebbles shallows; do
		ffmpeg -nostdin -loglevel error -y -i "$WALLPAPER" -vf "crop=iw/3:ih/3:iw/3*$((n % 3)):ih/3*$((n / 3)),scale=1280:-2" -frames:v 1 -update 1 "$H/field-notes/photos/$photo.jpg"
		n=$((n + 1))
	done
	python3 "$HERE/thumbs.py" "$H/field-notes/photos" "$H/.cache/thumbnails"
	printf '[org/gnome/desktop/interface]\nicon-theme='"'Papirus-Dark'"'\nfont-name='"'Manrope 11'"'\ngtk-theme='"'adw-gtk3-dark'"'\ncolor-scheme='"'prefer-dark'"'\ncursor-theme='"'Bibata-Modern-Classic'"'\n\n[org/nemo/window-state]\nstart-with-sidebar=false\nstart-with-status-bar=false\n\n[org/nemo/icon-view]\ndefault-zoom-level='"'larger'"'\n' >"$H/.config/glib-2.0/settings/keyfile"
	printf 'theme = drift\nfont-family = JetBrainsMono Nerd Font\nfont-size = 11\nwindow-padding-x = 12\nwindow-padding-y = 12\nwindow-decoration = none\nconfirm-close-surface = false\ngtk-single-instance = false\ncursor-style = block\ncursor-style-blink = false\nshell-integration = none\nresize-overlay = never\nbackground-opacity = 0.82\napp-notifications = false\ncommand = sh %s\n' "$HERE/terminal.sh" >"$H/.config/ghostty/config"
fi
# The made-up day: the calendar feed (read by the real drift-calendar, linked where `drift
# install` puts it), the work file, the update news and the system's pending updates (demo.py).
mkdir -p "$H/.local/bin"
ln -s "$TREE/parts/calendar/drift-calendar" "$H/.local/bin/drift-calendar"
ln -s "$TREE/parts/runningTasks/drift-task" "$H/.local/bin/drift-task"
ln -s "$TREE/parts/runningTasks/drift-claude-tasks" "$H/.local/bin/drift-claude-tasks"
python3 "$HERE/demo.py" "$H"
# The clipboard history, as cliphist recorded it, oldest first: three lines of text, a copied
# file, a picture, a link, a word.
clip_store() { env HOME="$H" XDG_CACHE_HOME="$H/.cache" XDG_CONFIG_HOME="$H/.config" cliphist store; }
printf 'Low water 06:42 (0.6 m)\nHigh water 12:58 (3.4 m)\nLow water 19:11 (0.7 m)' | clip_store
printf 'file://%s/Pictures/Glass.jpg' "$H" | clip_store
ffmpeg -nostdin -loglevel error -i "$H/Pictures/Petals.jpg" -vf scale=640:-2 -q:v 4 -f mjpeg - | clip_store
printf 'https://fieldnotes.example/walks/spring/' | clip_store
printf 'Harbour Lights' | clip_store
# The session manager of the demo PipeWire (wireplumber.conf): only its linking policy.
mkdir -p "$H/.config/wireplumber/wireplumber.conf.d"
cp "$HERE/wireplumber.conf" "$H/.config/wireplumber/wireplumber.conf.d/showcase.conf"
# Stand-ins: nothing reaches the machine's services (as `drift test`'s sandbox, bin/drift_lib/testing.py).
for name in loginctl systemctl nmcli pw-play systemd-inhibit; do
	printf '#!/bin/sh\necho "%s $*" >>"$HOME/calls.log"\n' "$name" >"$WORK/stubs/$name"
done
printf '#!/bin/sh\n# Launch.app (kit/launch): run it here, in the nested session.\nwhile [ $# -gt 0 ]; do case $1 in --) shift; break ;; -*) shift ;; *) break ;; esac; done\nexec "$@"\n' >"$WORK/stubs/systemd-run"
printf '#!/bin/sh\necho "drift $*" >>"$HOME/calls.log"\n' >"$WORK/stubs/drift"
# A made-up backlight at 70 %, and no monitor over DDC: the screen's real brightness is never read or set.
printf '#!/bin/sh\necho "brightnessctl $*" >>"$HOME/calls.log"\ncase "$*" in *-l*) echo "demo_backlight,backlight,700,70%%,1000" ;; esac\n' >"$WORK/stubs/brightnessctl"
printf '#!/bin/sh\nexit 1\n' >"$WORK/stubs/ddcutil"
chmod +x "$WORK"/stubs/*
python3 -c "import sys; sys.path.insert(0, sys.argv[1]); from drift_lib.testing import PRIVATE_BUS; open(sys.argv[2], 'w').write(PRIVATE_BUS)" "$TREE/bin" "$WORK/bus.conf"

LOCK=${XDG_CACHE_HOME:-$HOME/.cache}/drift-nested.lock
exec 9>"$LOCK"
flock 9

leftovers() {
	for p in /proc/[0-9]*; do
		p=${p#/proc/}
		[ "$p" = $$ ] && continue
		grep -aqs "XDG_RUNTIME_DIR=$RUN" "/proc/$p/environ" 2>/dev/null && echo "$p"
	done
}
SID=""
cleanup() {
	if [ -n "$SID" ]; then
		kill -TERM -- "-$SID" 2>/dev/null
		sleep 1
		kill -KILL -- "-$SID" 2>/dev/null
		SID=""
	fi
	for p in $(leftovers); do kill "$p" 2>/dev/null; done
	sleep 0.5
	for p in $(leftovers); do kill -9 "$p" 2>/dev/null; done
}
# A failed run keeps its logs, not the demo home and the recordings (90 MB each).
logs_only() {
	find "$WORK" -mindepth 1 \( -type d -o -name '*.log' -o -name '*.earlier' -o -name configerrors \) -o -delete 2>/dev/null
	find "$WORK" -mindepth 1 -type d -empty -delete 2>/dev/null
}
FAILED=0
trap 'cleanup; if [ $KEEP = 1 ]; then :; elif [ $FAILED = 1 ]; then logs_only; else rm -rf "$WORK"; fi' EXIT
trap 'exit 130' INT TERM

# A clean environment: nothing of the desktop's session (its buses, sockets, systemd) is passed in.
setsid env -i PATH="$WORK/stubs:/usr/local/bin:/usr/bin:/bin" HOME="$H" USER=demo LOGNAME=demo LANG=C.UTF-8 TERM=xterm-256color \
	XDG_RUNTIME_DIR="$RUN" XDG_CONFIG_HOME="$H/.config" XDG_STATE_HOME="$H/.local/state" XDG_CACHE_HOME="$H/.cache" \
	XDG_DATA_HOME="$H/.local/share" XDG_DATA_DIRS="$WORK/share" XDG_CURRENT_DESKTOP=Hyprland XDG_SESSION_TYPE=wayland \
	DRIFT_SHOWCASE_INNER=1 DRIFT_SHOWCASE_MODE=$MODE DRIFT_SHOWCASE_GPU="${DRIFT_SHOWCASE_GPU:-}" DRIFT_SHOWCASE_FRAMES="${DRIFT_SHOWCASE_FRAMES:-}" DRIFT_SHOT="${DRIFT_SHOT:-}" DRIFT_OFFLINE=1 DRIFT_BIN="$WORK/stubs/drift" QS_ICON_THEME=$ICONS \
	QSG_ATLAS_WIDTH=512 QSG_ATLAS_HEIGHT=512 GSETTINGS_BACKEND=$GSETTINGS GTK_THEME=adw-gtk3-dark ADW_DEBUG_COLOR_SCHEME=prefer-dark \
	HYPRLAND_NO_SD_NOTIFY=1 HYPRLAND_NO_SD_VARS=1 \
	dbus-run-session --config-file="$WORK/bus.conf" -- bash "$HERE/make.sh" --inner "$WORK" "$@" &
SID=$!
wait "$SID"
code=$?
cleanup
flock -u 9
left=$(leftovers)
[ -z "$left" ] || echo "showcase: WARN processes left: $left"
[ $code = 0 ] || { echo "showcase: the nested run failed ($code); logs in $WORK"; FAILED=1; exit 1; }
[ $MODE = pictures ] || exit 0

# To WebP, twice as wide as GitHub shows it at most, with the corners rounded: a still as it is, a
# clip as a loop of every second frame (30 a second: evenly spaced, and half the size of 60).
WIDTH=1600
mkdir -p "$OUT"
encode() {
	local kind=$1 name=$2 src size h
	src=$WORK/raw/$name.mkv
	[ "$kind" = clip ] || src=$WORK/raw/$name.png
	size=$(ffprobe -v error -select_streams v -show_entries stream=width,height -of csv=p=0:s=x "$src")
	h=$((WIDTH * ${size#*x} / ${size%x*} / 2 * 2))
	magick -size "${WIDTH}x$h" xc:black -fill white -draw "roundrectangle 0,0 $((WIDTH - 1)),$((h - 1)) 20,20" "$WORK/raw/$name-mask.png"
	/usr/bin/python3 "$HERE/animate.py" "$src" "$WORK/raw/$name-mask.png" "$OUT/$name.webp" 80
	echo "showcase: $OUT/$name.webp $(du -k "$OUT/$name.webp" | cut -f1) KiB"
}
while read -r kind name; do encode "$kind" "$name" & done <"$WORK/manifest"
wait
