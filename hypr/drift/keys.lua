-- The keys added on Settings → Keys (driftKeys in ~/.config/drift/settings.json): `drift apply`
-- writes them to ~/.config/drift/keys-settings.lua (parts/keys/apply.py), loaded here, after every
-- other Drift key. Each one takes its key from Drift: whatever Drift bound there is unbound first,
-- and a Drift key that waits for a free key (drift.bind_free) stays free. Keys in your own Lua
-- (hyprland.lua, conf/, custom.lua) are never touched: a key bound there as well runs both, and the
-- page says so. Action "none" only frees the key.

local drift = require("drift.core")

local file = drift.config .. "/drift/keys-settings.lua"
local list = {}
if drift.exists(file) then
	-- Absolute: Hyprland watches it and reloads when `drift apply` changes it.
	local t = drift.loaded(file, pcall(require, file))
	if type(t) == "table" then
		list = t
	end
end

local function run(cmd)
	return function()
		return hl.dsp.exec_cmd(cmd)
	end
end
local function panel(name)
	return function()
		return drift.toggle(name)
	end
end

-- Action id -> function(arg) giving what to bind. The same ids as parts/keys/apply.py ACTIONS and
-- parts/keys/keys.js `actions` (tests/unit/test_keys.py holds them equal).
local ACTIONS = {
	command = function(arg)
		return hl.dsp.exec_cmd(arg)
	end,
	app = function(arg)
		return hl.dsp.exec_cmd("gtk-launch " .. arg)
	end,
	-- A shortcut an app registered through the portal ("<app id>:<id>"). Bound on the press and
	-- again on the release (below): the app hears Activated and Deactivated, so push-to-talk works.
	appShortcut = function(arg)
		return hl.dsp.global(arg)
	end,
	launcher = function()
		-- Letting go of Super afterwards (Super+Space, say) is no launcher tap.
		local open = drift.toggle("launcher")
		return function()
			open()
			drift.cancel_super_tap()
		end
	end,
	overview = panel("overview"),
	clipboard = panel("clipboard"),
	power = panel("power"),
	notifications = function()
		return function()
			local m = hl.get_monitor_at_cursor()
			if m then
				hl.dispatch(hl.dsp.global("driftbar:notifications-" .. m.name))
			end
		end
	end,
	settings = run("$HOME/.local/bin/drift settings"),
	lock = run("$HOME/.local/bin/drift-lock"),
	close = function()
		return hl.dsp.window.close()
	end,
	float = function()
		return hl.dsp.window.float({ action = "toggle" })
	end,
	fullscreen = function()
		return hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" })
	end,
	maximize = function()
		return hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })
	end,
	pin = function()
		return hl.dsp.window.pin({ action = "toggle" })
	end,
	-- The scratchpad, as binds.lua's Super+Z and Super+Shift+Z.
	scratchpad = function()
		return hl.dsp.workspace.toggle_special("scratchpad")
	end,
	moveToScratchpad = function()
		return hl.dsp.window.move({ workspace = "special:scratchpad", follow = false })
	end,
	workspace = function(arg)
		return hl.dsp.focus({ workspace = arg })
	end,
	moveToWorkspace = function(arg)
		return hl.dsp.window.move({ workspace = arg })
	end,
	none = function()
		return nil
	end,
}

drift.section("Yours")
for _, k in ipairs(list) do
	local make = type(k) == "table" and type(k.key) == "string" and ACTIONS[k.action]
	if make then
		hl.unbind(k.key)
		local action = make(type(k.arg) == "string" and k.arg or "")
		if action then
			hl.bind(k.key, action, { description = type(k.description) == "string" and k.description or "" })
			if k.action == "appShortcut" then
				hl.bind(k.key, action, { release = true, description = "internal: releasing the key ends the app's shortcut" })
			end
		end
	end
end

return {}
