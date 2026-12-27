# shellcheck shell=bash
# drift_log <name> <text> [priority]: a shell helper's log line, the form of
# drift_lib.helpers.log: "<name>: <text>" on stderr. When stderr is not the journal (a helper run by
# Hyprland, a key or logind, outside a unit; JOURNAL_STREAM names the journal's stream otherwise),
# the same line goes to the journal too, tagged <name>, priority info unless given (warning, err).
# Source it by the helper's real path: . "$(dirname "$(readlink -f -- "$0")")/drift_lib/log.sh"
drift_log() {
	echo "$1: $2" >&2
	[ -n "${JOURNAL_STREAM:-}" ] && [ "$JOURNAL_STREAM" = "$(stat -L -c '%d:%i' /proc/self/fd/3 3>&2 2>/dev/null)" ] && return 0
	echo "$1: $2" | systemd-cat -t "$1" -p "${3:-info}" 2>/dev/null || true
}
