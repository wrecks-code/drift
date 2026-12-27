-- How Hyprland looks and takes input. The values a user picks come from two files `drift apply`
-- writes from settings.json: ~/.config/drift/hypr-settings.lua (gaps, corners, blur, animations:
-- Settings → Windows; the border and shadow colours from the palette) and
-- ~/.config/drift/input-settings.lua (keyboard, mouse, touchpad, cursor: Settings → Keyboard &
-- Mouse); the rest is fixed here. Yours go after require("drift") and win.

local drift = require("drift.core")

hl.config({
	input = {
		numlock_by_default = true,
	},
	general = {
		resize_on_border = false,
		-- The layout is Settings → Windows → Layout (hypr-settings.lua; defaults.lua without it).
	},
	decoration = {
		active_opacity = 1.0,
		inactive_opacity = 1.0,
		-- Its colour is the palette's shadow role, from hypr-settings.lua.
		shadow = {
			enabled = true,
			range = 30,
			render_power = 4,
			offset = "0 5",
		},
	},
	cursor = {
		inactive_timeout = 3,
	},
	misc = {
		disable_hyprland_logo = true,
		disable_splash_rendering = true,
		-- A lock screen that crashed (a GPU reset, a kill) may be started again: drift-lock --hold
		-- does it, so the session comes back to a password field, not to "locker crashed".
		allow_session_lock_restore = true,
	},
	dwindle = {
		preserve_split = true,
	},
	-- On, Hyprland draws a buffer the app already shrank at its own size while the window's box still
	-- animates, and leaves the rest of the box empty: with the bar making room, a maximised Brave
	-- commits its smaller buffer in the first frame and its bottom edge jumped up for two frames.
	-- Off stretches the buffer over the box, so the edge stays put.
	render = {
		expand_undersized_textures = false,
	},
})

hl.animation({ leaf = "fade", enabled = true, speed = 3, bezier = "default" })
hl.animation({ leaf = "border", enabled = true, speed = 3, bezier = "default" })

hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- Hyprland's names of the touchpads: the kernel's device names, lower case, spaces as dashes
-- ("ACME0AB1:00 12AB:34CD Touchpad" is acme0ab1:00-12ab:34cd-touchpad). Hyprland has no list of
-- its own in Lua; one plugged in later counts from the next reload.
local function touchpads()
	local names = {}
	local f = io.open("/proc/bus/input/devices", "r")
	if not f then
		return names
	end
	for name in f:read("*a"):gmatch('N: Name="([^"\n]*)"') do
		local lower = name:lower()
		if lower:find("touchpad") or lower:find("trackpad") then
			names[#names + 1] = lower:gsub(" ", "-")
		end
	end
	f:close()
	return names
end

-- Absolute paths: Hyprland watches what it requires that way and reloads when `drift apply`
-- writes the file. Missing until the first `drift apply` (`drift install` runs it).
-- Drift's defaults (defaults.lua, generated from parts/hypr/defaults.js) go first, the file's values
-- over them: a missing or broken file (core.lua, `loaded`; Hyprland's own require hands back an
-- empty table) leaves those, never Hyprland's own, and never stops the module. The switches the file
-- returns: centring floating windows (here) and the basic and more window keys (drift.hypr, binds.lua).
local defaults = require("drift.defaults")
hl.config(defaults.config)
local settings = drift.config .. "/drift/hypr-settings.lua"
local picked = {}
if drift.exists(settings) then
	local t = drift.loaded(settings, pcall(require, settings))
	if type(t) == "table" then
		picked = t
	end
end
local function switch(name)
	if type(picked[name]) == "boolean" then
		return picked[name]
	end
	return defaults[name]
end
drift.hypr = { basic_keys = switch("basic_keys"), more_keys = switch("more_keys") }

-- The workspace switch (Settings → Windows), on springs, not beziers. Drift's own moves the
-- two workspaces by different amounts: the one left goes far, the one coming in only settles, so
-- they read as layers (parallax). Rise brings the new one up on a spring that overshoots a little
-- while the old one fades; Glide slides sideways, the one left going further. Classic is the switch
-- of older versions; the rest are Hyprland's styles as they are, on Drift's spring. The base leaf
-- `workspaces` also moves the special workspace. "Window animations" off and Appearance's "Reduce
-- motion" switch it off with the rest (animations.enabled).
hl.curve("driftWorkspace", { type = "spring", mass = 1, stiffness = 300, dampening = 33 })
hl.curve("driftWorkspaceRise", { type = "spring", mass = 1, stiffness = 260, dampening = 22 })
hl.curve("driftWorkspaceGlide", { type = "spring", mass = 1, stiffness = 200, dampening = 27 })
hl.curve("driftWorkspaceClassic", { type = "spring", mass = 1, stiffness = 320, dampening = 34 })
local workspace_switches = {
	drift = { spring = "driftWorkspace", all = "slidefadevert 20%", into = "slidefadevert 12%", out = "slidefadevert 45%" },
	rise = { spring = "driftWorkspaceRise", all = "slidefadevert 30%", into = "slidefadevert 30%", out = "fade" },
	glide = { spring = "driftWorkspaceGlide", all = "slidefade 20%", into = "slidefade 10%", out = "slidefade 35%" },
	classic = { spring = "driftWorkspaceClassic", all = "slidefadevert 20%" },
	sideways = { spring = "driftWorkspace", all = "slide" },
	upDown = { spring = "driftWorkspace", all = "slidevert" },
	slideFade = { spring = "driftWorkspace", all = "slidefade" },
	fade = { spring = "driftWorkspace", all = "fade" },
}
local workspace_switch = picked.workspace_switch
if workspace_switch ~= "off" and not workspace_switches[workspace_switch] then
	workspace_switch = defaults.workspace_switch
end
local ws_switch = workspace_switches[workspace_switch]
if not ws_switch then
	hl.animation({ leaf = "workspaces", enabled = false })
else
	local function leaf(name, style)
		hl.animation({ leaf = name, enabled = true, speed = 5, spring = ws_switch.spring, style = style })
	end
	leaf("workspaces", ws_switch.all)
	if ws_switch.into then
		leaf("workspacesIn", ws_switch.into)
		leaf("workspacesOut", ws_switch.out)
	end
end
-- The windows' moves: moving and resizing (the bar making room, tiling, dragging) and opening
-- on one critically damped spring timed by Appearance's motion style, closing on a quicker one, so
-- the bar's slide and the windows making room read as one (parts/hypr/apply.py `window_spring`).
-- false ("Fade") keeps Hyprland's curve. Off with the rest (animations.enabled).
local function window_curve(t)
	return type(t) == "table" and type(t.stiffness) == "number" and type(t.dampening) == "number"
end
local window = picked.window_spring
if window ~= false and not (type(window) == "table" and window_curve(window.move) and window_curve(window.out)) then
	window = defaults.window_spring
end
if window then
	hl.curve("driftWindow", { type = "spring", mass = 1, stiffness = window.move.stiffness, dampening = window.move.dampening })
	hl.curve("driftWindowOut", { type = "spring", mass = 1, stiffness = window.out.stiffness, dampening = window.out.dampening })
	hl.animation({ leaf = "windowsIn", enabled = true, speed = 3, spring = "driftWindow" })
	hl.animation({ leaf = "windowsOut", enabled = true, speed = 3, spring = "driftWindowOut" })
	hl.animation({ leaf = "windowsMove", enabled = true, speed = 4, spring = "driftWindow" })
else
	hl.animation({ leaf = "windowsIn", enabled = true, speed = 3, bezier = "default" })
	hl.animation({ leaf = "windowsOut", enabled = true, speed = 3, bezier = "default" })
	hl.animation({ leaf = "windowsMove", enabled = true, speed = 4, bezier = "default" })
end
if switch("center_floating") then
	-- Without it a floating window lands where the app asks, often top left on a big monitor.
	hl.window_rule({ match = { float = true }, center = true })
end

local input = drift.config .. "/drift/input-settings.lua"
if drift.exists(input) then
	-- The touchpad speed comes back as a value: Hyprland takes it only per device.
	local picked = drift.loaded(input, pcall(require, input))
	if type(picked) == "table" and picked.touchpad_sensitivity then
		for _, name in ipairs(touchpads()) do
			hl.device({ name = name, sensitivity = picked.touchpad_sensitivity })
		end
	end
	-- A touchscreen or pen tablet tied to one monitor, by its name; one not connected is harmless.
	if type(picked) == "table" and type(picked.devices) == "table" then
		for _, d in ipairs(picked.devices) do
			hl.device({ name = d.name, output = d.output })
		end
	end
end

-- The monitors, as Drift's Displays page (or nwg-displays) saved them. By name, so drift-displays,
-- which reads the config's requires, finds where it loads.
if drift.exists(drift.config .. "/hypr/monitors.lua") then
	drift.loaded("monitors", pcall(require, "monitors"))
end
