# shellcheck shell=sh
# The tray wait, in one place: drift-autostart's `tray` wait and before an installed app's
# entry, and the games part's drift-wine-tray before xembedsniproxy.
# Source it by the helper's real path: . "<repo>/bin/drift_lib/tray.sh"
# drift_tray_up: whether the bar's tray (org.kde.StatusNotifierWatcher) is on the session bus.
drift_tray_up() {
	dbus-send --session --dest=org.freedesktop.DBus --print-reply /org/freedesktop/DBus \
		org.freedesktop.DBus.GetNameOwner string:org.kde.StatusNotifierWatcher >/dev/null 2>&1
}
# drift_tray_wait [half-seconds]: until the tray is up, checked every 0.5 s; at most that many
# times when given, else for as long as it takes. Always returns 0.
drift_tray_wait() {
	if [ -n "${1:-}" ]; then
		for _ in $(seq "$1"); do drift_tray_up && return 0; sleep 0.5; done
		return 0
	fi
	until drift_tray_up; do sleep 0.5; done
}
