-- Drift's keys. A key is only bound while its part is installed and not switched off
-- (~/.config/drift/off, `drift parts off <id>`; takes effect with `hyprctl reload`).
-- Change one after require("drift"):  hl.unbind("SUPER + V")  then your own hl.bind(...), or on
-- Settings → Keys (hypr/drift/keys.lua). Every key has a description (`drift lint`): Settings → Keys
-- and docs/KEYS.md show it, under the drift.section() above it.

local drift = require("drift.core")

-- Basic window keys (Settings → Windows → Basic window keys, on by default). Each is yours if you
-- bind the key yourself, before or after require("drift"), or hl.unbind it after: they are bound
-- once the whole config has loaded, only where nobody else has the key (drift.bind_free).
drift.section("Windows")
if drift.hypr.basic_keys then
	local key = drift.bind_free
	key("SUPER + Q", hl.dsp.window.close(), { description = "close window" })
	key("SUPER + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }), { description = "maximise window (again: back)" })
	key("SUPER + SHIFT + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }), { description = "fullscreen (again: back)" })
	key("SUPER + SHIFT + T", hl.dsp.window.float({ action = "toggle" }), { description = "float window (again: tile)" })
	-- Arrows and hjkl: the window that way; Shift moves the window, Ctrl the monitor that way,
	-- Shift+Ctrl moves the window to it.
	local names = { l = "left", r = "right", u = "up", d = "down" }
	for _, k in ipairs({ { "left", "l" }, { "right", "r" }, { "up", "u" }, { "down", "d" }, { "H", "l" }, { "L", "r" }, { "K", "u" }, { "J", "d" } }) do
		local dir, name = k[2], names[k[2]]
		key("SUPER + " .. k[1], hl.dsp.focus({ direction = dir }), { description = "focus the window " .. name })
		key("SUPER + SHIFT + " .. k[1], hl.dsp.window.move({ direction = dir }), { description = "move window " .. name })
		key("SUPER + CTRL + " .. k[1], hl.dsp.focus({ monitor = dir }), { description = "focus the monitor " .. name })
		key("SUPER + SHIFT + CTRL + " .. k[1], hl.dsp.window.move({ monitor = dir }), { description = "move window to the monitor " .. name })
	end
	key("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true, description = "drag window" })
	key("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "resize window" })
	drift.section("Apps")
	-- The apps chosen in Settings → Default apps: the terminal (xdg-terminals.list) and the file manager.
	key("SUPER + T", hl.dsp.exec_cmd("xdg-terminal-exec"), { description = "terminal" })
	key("SUPER + E", hl.dsp.exec_cmd([[app=$("$HOME/.local/bin/drift-default-apps" file-manager); ]]
		.. [[if [ -n "$app" ]; then gtk-launch "$app"; else xdg-open "$HOME"; fi]]), { description = "file manager" })
end

-- More window keys (Settings → Windows → More window keys, on by default), bound the same way: a
-- key you bind yourself wins.
drift.section("Windows")
if drift.hypr.more_keys then
	local key = drift.bind_free
	-- Super+Alt+arrows: the window's edge that way (tiled: the split moves; floating: it grows).
	for _, k in ipairs({ { "left", -50, 0, "narrower" }, { "right", 50, 0, "wider" }, { "up", 0, -50, "shorter" }, { "down", 0, 50, "taller" } }) do
		key("SUPER + ALT + " .. k[1], hl.dsp.window.resize({ x = k[2], y = k[3], relative = true }), { repeating = true, description = "resize window: " .. k[4] })
	end
	key("SUPER + R", hl.dsp.layout("togglesplit"), { description = "turn the split (side by side / above each other)" })
	key("SUPER + W", hl.dsp.window.swap({ next = true }), { description = "swap with the next window" })
	-- Groups: windows as tabs in one place. Super+G makes one (again: back to windows),
	-- Super+Shift+G takes the window out, Super+Ctrl+Tab the next tab (Shift: the one before).
	key("SUPER + G", hl.dsp.group.toggle(), { description = "group windows as tabs (again: ungroup)" })
	key("SUPER + SHIFT + G", hl.dsp.window.move({ out_of_group = true }), { description = "take the window out of its group" })
	key("SUPER + CTRL + TAB", hl.dsp.group.next(), { description = "next tab of the group" })
	key("SUPER + CTRL + SHIFT + TAB", hl.dsp.group.prev(), { description = "previous tab of the group" })
	key("SUPER + P", hl.dsp.window.pin({ action = "toggle" }), { description = "pin floating window to every workspace (again: unpin)" })
	key("SUPER + C", hl.dsp.window.center(), { description = "centre floating window" })
	-- The scratchpad: a special workspace over the desk. The bar, dock, overview and switcher
	-- leave special workspaces out, as before.
	key("SUPER + Z", hl.dsp.workspace.toggle_special("scratchpad"), { description = "show the scratchpad (again: hide it)" })
	key("SUPER + SHIFT + Z", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }), { description = "move window to the scratchpad" })
	-- Any key or the mouse wakes them (misc in look.lua's defaults).
	key("SUPER + SHIFT + Escape", hl.dsp.dpms({ action = "off" }), { description = "screens off (any key wakes them)" })
end

drift.section("Panels")

-- Launcher: a bare Super tap, its one default key. Another key for it: Settings → Keys.
-- registry-exempt: the tap needs a press, a release and a flag; part.json `keys` binds one action
if drift.on("launcher") then
	-- Every Super press clears the flag: Hyprland doesn't always fire the release after a scroll,
	-- and a flag left over would swallow the next real tap.
	hl.bind("SUPER_L", function()
		drift.tap_cancelled = false
	end, { non_consuming = true, ignore_mods = true, description = "internal: Super press resets the launcher tap" })
	-- A release bind sends only the release, which `toggle` leaves out (a held key sends one too).
	local open = drift.shortcut("launcher", "tap", "toggle")
	hl.bind("SUPER + SUPER_L", function()
		if drift.tap_cancelled then
			drift.tap_cancelled = false
			return
		end
		open()
	end, { release = true, description = "launcher (tap Super)" })
end

-- The keys the parts declare in part.json (`keys`; parts.lua, `drift apply`): a key with a
-- `shortcut` fires that global shortcut of the part for the monitor under the pointer while the
-- part is on, one with `run` runs its command while the part is installed. The power key opens
-- the power menu only while it holds logind's power key inhibitor (kit/qs/power.js); held for
-- seconds, the firmware cuts the power whatever is open.
for _, k in ipairs(drift.parts().keys) do
	if k.run and drift.installed(k.qs) then
		drift.section(k.section)
		drift.run(k.key, k.run, k.description, { locked = k.locked })
	elseif not k.run and drift.on(k.part) then
		drift.section(k.section)
		hl.bind(k.key, drift.shortcut(k.qs, k.shortcut), { locked = k.locked, description = k.description })
	end
end
drift.section("Panels")

-- A plain left click anywhere tells the panels that may be open on which monitor it was
-- (`<surface>:click-<monitor>`): one open on another monitor closes, as on a click outside it on its
-- own (one popout or panel at a time). On real outputs Hyprland hands a press on another
-- monitor neither to a layer that holds the keyboard nor, with the focus, to the window there.
-- non_consuming: the click goes on to whatever is under the pointer; no modifier, so Super+drag
-- and the like stay as they are.
-- registry-exempt: one click tells several surfaces, it is no key of one part
local clicked = {}
for _, s in ipairs({ "bar", "launcher", "power", "clipboard", "switcher", "overview", "desktop" }) do
	if drift.on(s) then
		clicked[#clicked + 1] = "drift" .. s .. ":click-"
	end
end
if #clicked > 0 then
	hl.bind("mouse:272", function()
		local m = hl.get_monitor_at_cursor()
		if m then
			for _, c in ipairs(clicked) do
				hl.dispatch(hl.dsp.global(c .. m.name))
			end
		end
	end, { non_consuming = true, transparent = true, description = "internal: a click closes the panel open on another monitor" })
end

-- A plain right click opens the desktop's menu where nothing but the wallpaper is (drift · Desktop):
-- it goes on to whatever is under the pointer as well (non_consuming), and the surface asks
-- Hyprland what that is. No modifier, so Super+right-drag resizes as before.
-- registry-exempt: a click passed on to the window under it, which a part.json key (a bind that takes it) can't be
if drift.on("desktop") then
	hl.bind("mouse:273", drift.toggle("desktop"), { non_consuming = true, transparent = true, description = "internal: a right click on the empty desktop opens its menu" })
end

-- Window switcher: Tab / Shift+Tab step while Alt is held, releasing Alt switches.
-- registry-exempt: releases with transparent binds and a flag, not one action per key
if drift.on("switcher") then
	local function step(action)
		return function()
			local m = hl.get_monitor_at_cursor()
			if m then
				hl.dispatch(hl.dsp.global("driftswitcher:" .. action .. "-" .. m.name))
			end
		end
	end
	local function commit()
		hl.dispatch(hl.dsp.global("driftswitcher:commit"))
	end
	hl.bind("ALT + TAB", step("next"), { description = "window switcher: next window" })
	hl.bind("ALT + SHIFT + TAB", step("prev"), { description = "window switcher: previous window" })
	-- The switcher sees the release itself once it has the keyboard; this covers a quick Alt+Tab
	-- that ends before it opened. Non-consuming, so apps and games still get every Alt release.
	-- transparent: otherwise Hyprland drops this release once ALT + TAB fired on the same press.
	hl.bind("ALT + ALT_L", commit, { release = true, non_consuming = true, transparent = true, description = "internal: releasing Alt picks the window in the switcher" })
	-- Alt let go before Tab: Hyprland fires nothing for that Alt release while Tab is down, so Tab's
	-- release tells instead. "ALT_L + TAB" matches only while Alt is still held and must stay
	-- registered before the plain TAB bind.
	local tab_alt_held = false
	hl.bind("ALT_L + TAB", function()
		tab_alt_held = true
	end, { release = true, non_consuming = true, transparent = true, ignore_mods = true, description = "internal: Tab let go while Alt is held" })
	hl.bind("TAB", function()
		if tab_alt_held then
			tab_alt_held = false
			return
		end
		commit()
	end, { release = true, non_consuming = true, transparent = true, ignore_mods = true, description = "internal: Tab let go after Alt picks the window in the switcher" })
end

drift.section("Session")
-- The rescue key. First it ends a running screenshot or recording selection and its
-- frozen screen or the colour picker (drift-screenshot stop, which comes with the bar: slurp and hyprpicker go, whoever
-- started them). Then drift-rescue (the session's) frees the keyboard from a surface that hangs: each
-- open launcher, overview, switcher, clipboard, power menu or bar popout (a mapped layer that holds the
-- keyboard, from `hyprctl layers`) has its process killed and its unit restarted; with none open it
-- does nothing. Last it restarts the password dialog's unit, which ends a request that stops
-- answering (polkitd sees the agent go). A command on purpose, not a global shortcut: it must not
-- depend on any Drift process. Compositor close keys can't close either (layers, no windows).
do
	local run, what = {}, {}
	-- registry-exempt: one key made of two parts' commands
	if drift.installed("bar") then
		run[#run + 1] = "$HOME/.local/bin/drift-screenshot stop"
		what[#what + 1] = "end a screenshot selection or frozen screen"
	end
	for _, surface in ipairs({ "launcher", "overview", "switcher", "clipboard", "power", "bar" }) do
		-- registry-exempt: drift-rescue is only of use with a surface that can hold the keyboard
		if drift.installed(surface) then
			run[#run + 1] = "$HOME/.local/bin/drift-rescue"
			what[#what + 1] = "free the keyboard from a hung surface"
			break
		end
	end
	-- registry-exempt: the second half of the rescue key
	if drift.on("polkit") then
		run[#run + 1] = "systemctl --user restart drift-polkit"
		what[#what + 1] = "restart a stuck password dialog"
	end
	if #run > 0 then
		drift.run("CTRL + ALT + Delete", table.concat(run, "; "), "rescue: " .. table.concat(what, ", "))
	end
end

drift.section("Media")
-- The steps of the volume and brightness keys: drift · OSD → Keys (osd-settings.lua, `drift apply`),
-- the values of parts/osd/defaults.js without it (tests/unit/test_hypr.py holds them equal).
local steps = { volume_step = 3, brightness_step = 5 }
do
	local file = drift.config .. "/drift/osd-settings.lua"
	-- registry-exempt: the steps of the OSD's settings, no key
	if drift.installed("osd") and drift.exists(file) then
		local t = drift.loaded(file, pcall(require, file))
		for k in pairs(steps) do
			if type(t) == "table" and tonumber(t[k]) then
				steps[k] = math.floor(tonumber(t[k]))
			end
		end
	end
end

local function held(description)
	return { locked = true, repeating = true, description = description }
end

-- A volume key's step. The OSD sees the change by itself, but at 100 % or 0 % nothing changes: it is
-- told of the key as well, before the step, and shows its card then. With the OSD off nobody
-- listens and only the command counts.
local function step(signal, cmd)
	return function()
		hl.dispatch(hl.dsp.global("driftosd:" .. signal))
		hl.dispatch(hl.dsp.exec_cmd(cmd))
	end
end

-- Volume, mic, player: drift · OSD watches PipeWire and MPRIS, so these stay when it is off.
-- registry-exempt: the steps come from the OSD's settings
if drift.installed("osd") then
	local sink = "@DEFAULT_AUDIO_SINK@"
	local v = steps.volume_step .. "%"
	hl.bind("XF86AudioRaiseVolume", step("volume-up", "wpctl set-mute " .. sink .. " 0; wpctl set-volume -l 1.0 " .. sink .. " " .. v .. "+"), held("volume up"))
	hl.bind("XF86AudioLowerVolume", step("volume-down", "wpctl set-mute " .. sink .. " 0; wpctl set-volume " .. sink .. " " .. v .. "-"), held("volume down"))
	drift.run("XF86AudioMute", "wpctl set-mute " .. sink .. " toggle", "mute", { locked = true })
	drift.run("XF86AudioMicMute", "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", "mute microphone", { locked = true })
	-- A Bluetooth headset's play and pause arrive twice: BlueZ's mpris-proxy tells the player
	-- directly, and the headset's AVRCP input device sends a key. So those keys only play or only
	-- pause: a command handled twice gives the same state. Pause is its own keysym. Play is not:
	-- xkb names the keyboard's single play/pause key (KEY_PLAYPAUSE, code 172) XF86AudioPlay too,
	-- and that one must toggle. The keycodes tell them apart: BlueZ sends KEY_PLAYCD (code 208),
	-- a media remote KEY_PLAY (code 215); a keysym bind would match all three.
	-- Change them with hl.unbind("code:172") & co.
	drift.run("XF86AudioPause", "playerctl pause", "pause", { locked = true })
	drift.run("code:172", "playerctl play-pause", "play / pause", { locked = true })
	drift.run("code:208", "playerctl play", "play (Bluetooth headset)", { locked = true })
	drift.run("code:215", "playerctl play", "play", { locked = true })
	drift.run("XF86AudioPrev", "playerctl previous", "previous track", { locked = true })
	drift.run("XF86AudioNext", "playerctl next", "next track", { locked = true })
	hl.bind("CTRL + XF86AudioRaiseVolume", step("player-volume-up", "playerctl volume 0.03+"), held("player volume up"))
	hl.bind("CTRL + XF86AudioLowerVolume", step("player-volume-down", "playerctl volume 0.03-"), held("player volume down"))
end

-- Brightness and the keyboard light: while the OSD runs it does the step itself (the focused
-- monitor's own, over DDC for an external one) and shows it. With the OSD off brightnessctl does it,
-- the laptop's own panel only (never fully dark: --min-value=1) and the keyboard light one level a press.
-- registry-exempt: another key when the OSD is off
if drift.on("osd") then
	for _, b in ipairs({ { "XF86MonBrightnessUp", "brightness-up", "brightness up" }, { "XF86MonBrightnessDown", "brightness-down", "brightness down" },
		{ "XF86KbdBrightnessUp", "keyboard-light-up", "keyboard light up" }, { "XF86KbdBrightnessDown", "keyboard-light-down", "keyboard light down" } }) do
		hl.bind(b[1], hl.dsp.global("driftosd:" .. b[2]), { locked = true, repeating = true, description = b[3] })
	end
elseif drift.installed("osd") then -- registry-exempt: see above
	local b = steps.brightness_step .. "%"
	drift.run("XF86MonBrightnessUp", "brightnessctl -q -c backlight set " .. b .. "+", "brightness up", held())
	drift.run("XF86MonBrightnessDown", "brightnessctl -q -c backlight --min-value=1 set " .. b .. "-", "brightness down", held())
	drift.run("XF86KbdBrightnessUp", "brightnessctl -q -d '*::kbd_backlight' set +1", "keyboard light up", held())
	drift.run("XF86KbdBrightnessDown", "brightnessctl -q -d '*::kbd_backlight' set 1-", "keyboard light down", held())
end

-- The lock-key popup is the OSD's own.
-- registry-exempt: release binds that let the key through
if drift.on("osd") then
	for _, key in ipairs({ "Caps_Lock", "Num_Lock" }) do
		hl.bind(key, hl.dsp.global("driftosd:locks"), { release = true, locked = true, non_consuming = true, transparent = true, ignore_mods = true, description = "internal: lock key popup" })
	end
end

-- Screen zoom: Super + = / - step Hyprland's cursor:zoom_factor (around the pointer) by 1.25,
-- from 1 up to 10; Super + 0 is back to 1. A reload runs this file again, and Drift reloads after
-- every settings change: the factor is kept in $XDG_RUNTIME_DIR/drift/zoom and set again here, so a
-- reload keeps it and a new login starts at 1. Each key is yours if you bind it yourself.
drift.section("Accessibility")
do
	local dir = drift.runtime .. "/drift"
	local file = dir .. "/zoom"
	local function saved()
		local f = io.open(file, "r")
		local z = f and tonumber(f:read("l"))
		if f then
			f:close()
		end
		return z and z >= 1 and z <= 10 and z or 1
	end
	local current = saved()
	local function set(z)
		z = math.max(1, math.min(10, z))
		if z < 1.01 then
			z = 1
		end
		current = z
		hl.config({ cursor = { zoom_factor = z } })
		local f = io.open(file, "w")
		if not f then
			local p = io.popen("mkdir -p '" .. dir .. "'")
			if p then
				p:close()
			end
			f = io.open(file, "w")
		end
		if f then
			f:write(string.format("%.4f\n", z))
			f:close()
		end
	end
	-- drift.zoom(1) in, drift.zoom(-1) out, drift.zoom(0) off: for a key or `hyprctl eval` of yours.
	function drift.zoom(step)
		set(step == 0 and 1 or current * 1.25 ^ step)
	end
	if current ~= 1 then
		hl.config({ cursor = { zoom_factor = current } })
	end
	drift.bind_free("SUPER + equal", function()
		drift.zoom(1)
	end, { repeating = true, description = "zoom in" })
	drift.bind_free("SUPER + minus", function()
		drift.zoom(-1)
	end, { repeating = true, description = "zoom out" })
	drift.bind_free("SUPER + 0", function()
		drift.zoom(0)
	end, { description = "zoom off" })
end
