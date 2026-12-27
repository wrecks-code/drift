"""A made-up app for the check pick_up: demoapp.py <app id> <name> <icon> [--windows=N] [other options].
Its windows have the app id as their class; the options it does not know only stand in its command line."""
import sys

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import GLib, Gtk  # noqa: E402

app_id, name, icon = sys.argv[1:4]
count = next((int(a.split("=")[1]) for a in sys.argv if a.startswith("--windows=")), 1)
GLib.set_prgname(app_id)
Gtk.init()
for _ in range(count):
    window = Gtk.Window(title=name)
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=24, valign=Gtk.Align.CENTER, halign=Gtk.Align.CENTER)
    box.append(Gtk.Image(icon_name=icon, pixel_size=160))
    label = Gtk.Label()
    label.set_markup(f"<span size='30000'>{GLib.markup_escape_text(name)}</span>")
    box.append(label)
    window.set_child(box)
    window.present()
GLib.MainLoop().run()
