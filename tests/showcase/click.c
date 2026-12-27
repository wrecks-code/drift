// click X Y [move]: a virtual pointer moves to X Y (global, in a 5760 x 1200 layout: make.sh's three
// outputs; DRIFT_SHOWCASE_LAYOUT=<w>x<h>: another) and clicks the left button there, or only moves with "move". For checks.sh.
// click glide: moves to each "X Y" line of stdin, one every 16 ms, as a mouse would (pictures.sh).
// click X Y drag X2 Y2: presses at X Y, moves to X2 Y2 in 30 steps of 16 ms, releases there.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <linux/input-event-codes.h>
#include <wayland-client.h>
#include "wlr-virtual-pointer-unstable-v1.h"

static struct zwlr_virtual_pointer_manager_v1 *mgr;
static struct wl_seat *seat;
static void global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
	if (!strcmp(iface, zwlr_virtual_pointer_manager_v1_interface.name))
		mgr = wl_registry_bind(r, name, &zwlr_virtual_pointer_manager_v1_interface, 1);
	else if (!strcmp(iface, wl_seat_interface.name) && !seat)
		seat = wl_registry_bind(r, name, &wl_seat_interface, 1);
}
static void global_remove(void *d, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener rl = {global, global_remove};

int main(int argc, char **argv) {
	int glide = argc == 2 && !strcmp(argv[1], "glide");
	if (argc < 3 && !glide) { fprintf(stderr, "usage: click X Y [move | drag X2 Y2] | click glide\n"); return 2; }
	uint32_t x = glide ? 0 : atoi(argv[1]), y = glide ? 0 : atoi(argv[2]);
	int move_only = argc > 3 && !strcmp(argv[3], "move");
	int drag = argc > 5 && !strcmp(argv[3], "drag");
	uint32_t w = 5760, h = 1200;
	const char *layout = getenv("DRIFT_SHOWCASE_LAYOUT");
	if (layout) sscanf(layout, "%ux%u", &w, &h);
	struct wl_display *dpy = wl_display_connect(NULL);
	if (!dpy) { fprintf(stderr, "click: no display\n"); return 1; }
	struct wl_registry *reg = wl_display_get_registry(dpy);
	wl_registry_add_listener(reg, &rl, NULL);
	wl_display_roundtrip(dpy);
	if (!mgr) { fprintf(stderr, "click: no virtual pointer manager\n"); return 1; }
	struct zwlr_virtual_pointer_v1 *p = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(mgr, seat);
	uint32_t t = 1;
	if (glide) {
		wl_display_roundtrip(dpy); // there before the first line of stdin
		while (scanf("%u %u", &x, &y) == 2) {
			zwlr_virtual_pointer_v1_motion_absolute(p, t += 16, x, y, w, h);
			zwlr_virtual_pointer_v1_frame(p);
			wl_display_flush(dpy);
			usleep(16000);
		}
		wl_display_roundtrip(dpy);
		goto done;
	}
	zwlr_virtual_pointer_v1_motion_absolute(p, t++, x, y, w, h);
	zwlr_virtual_pointer_v1_frame(p);
	wl_display_roundtrip(dpy);
	usleep(150000);
	if (move_only) goto done;
	if (drag) {
		uint32_t x2 = atoi(argv[4]), y2 = atoi(argv[5]);
		zwlr_virtual_pointer_v1_button(p, t++, BTN_LEFT, WL_POINTER_BUTTON_STATE_PRESSED);
		zwlr_virtual_pointer_v1_frame(p);
		wl_display_roundtrip(dpy);
		for (int i = 1; i <= 30; i++) {
			zwlr_virtual_pointer_v1_motion_absolute(p, t += 16, x + ((int)x2 - (int)x) * i / 30, y + ((int)y2 - (int)y) * i / 30, w, h);
			zwlr_virtual_pointer_v1_frame(p);
			wl_display_flush(dpy);
			usleep(16000);
		}
		wl_display_roundtrip(dpy);
		usleep(150000);
	}
	zwlr_virtual_pointer_v1_button(p, t++, BTN_LEFT, WL_POINTER_BUTTON_STATE_PRESSED);
	zwlr_virtual_pointer_v1_frame(p);
	wl_display_roundtrip(dpy);
	usleep(60000);
	zwlr_virtual_pointer_v1_button(p, t++, BTN_LEFT, WL_POINTER_BUTTON_STATE_RELEASED);
	zwlr_virtual_pointer_v1_frame(p);
	wl_display_roundtrip(dpy);
	usleep(100000);
done:
	zwlr_virtual_pointer_v1_destroy(p);
	wl_display_roundtrip(dpy);
	wl_display_disconnect(dpy);
	return 0;
}
