// Preloaded into the headless sway of session.sh: sway offers version 5 of xdg_wm_base, Hyprland as a
// client asks for 6 and aborts. wlroots itself can do 6, so it is asked for that.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>

struct wl_display;
struct wlr_xdg_shell;

struct wlr_xdg_shell *wlr_xdg_shell_create(struct wl_display *display, uint32_t version) {
	struct wlr_xdg_shell *(*create)(struct wl_display *, uint32_t) = dlsym(RTLD_NEXT, "wlr_xdg_shell_create");
	return create(display, version < 6 ? 6 : version);
}
