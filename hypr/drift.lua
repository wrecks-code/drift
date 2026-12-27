-- Drift's Hyprland module. `drift install` links this file and the drift/ folder next to it into
-- ~/.config/hypr/; include it with one line in your hyprland.lua, before your own settings:
--
--     require("drift")
--
-- Everything below that line is yours and wins. The parts:
--   drift/look.lua       look and input, with your picks from ~/.config/drift/hypr-settings.lua
--                        (Settings → Windows; `drift apply` writes it, drift/defaults.lua holds its
--                        defaults) and monitors.lua
--   drift/env.lua        environment for apps (Electron on Wayland, qt6ct, $TERMINAL), unless set by you
--   drift/binds.lua      Drift's keys (only for parts that are installed and on)
--   drift/rules.lua      layer and window rules, and yours from Settings → Window Rules
--                        (rules-settings.lua), applied after workspaces.lua
--   drift/autostart.lua  what starts with the session and stops with it
--   drift/displays.lua   display profiles: the one in use at a reload, applied when a monitor comes
--                        or goes (Settings → Displays, drift-displays)
--   drift/lid.lua        what closing a laptop's lid does (Screen & Sleep, lid-settings.lua)
--   drift/games.lua      drift · Games: game detection, game handling only while switched on
--   drift/pickup.lua     brings back the apps that were open (Settings → Autostart), only while on
--   drift/keys.lua       the keys you add on Settings → Keys (keys-settings.lua), last
--
-- Change a key on Settings → Keys, or after the include:  hl.unbind("SUPER + V")  then hl.bind(...).
-- The basic window keys (Super+Q, F, arrows …, Settings → Windows) need no unbind: your own bind
-- of the same key wins wherever it is.
-- Move a Drift panel elsewhere:     hl.bind("SUPER + C", require("drift").toggle("clipboard"))

local M = require("drift.core")

require("drift.look")
require("drift.env")
require("drift.binds")
local rules = require("drift.rules")
require("drift.autostart")
require("drift.displays")
require("drift.lid")
require("drift.workspaces")
-- Your rules from Settings → Window Rules, after the workspaces: a workspace name is its id.
rules.yours()
require("drift.games")
require("drift.pickup")
require("drift.keys")

-- Drift's Lua API is this table, also the global `drift`: Drift's own callers reach it
-- through `hyprctl dispatch` / `hyprctl eval` (docs/HYPRLAND.md lists it). Replace one after the
-- include:  require("drift").launch_workspace = function(name) ... end
--   launch_workspace(name)   the launcher, before it starts an app on monitor `name`: what to dispatch
--   switcher_empty(name)     Alt+Tab with one window on monitor `name`: what to dispatch
--   workspace_step(name, n)  the wheel over the bar: the next (1) / previous (-1) workspace of `name`
--   free_keys(file)          binds the keys nobody else has (core.lua), after the config loaded
--   pick_up_expect(list), pick_up_done(shown), pick_up_hold()   drift-autostart and Log out (pickup.lua)
--   screens_on()             hypridle's way back: every screen on but a closed lid's (lid.lua)
-- What "empty workspace on this monitor" means depends on your workspace setup. workspaces.lua
-- defines launch_workspace always (the next free id without monitors listed) and the other
-- two when monitors are listed on the Workspaces page; these do nothing. (`or`: keep that
-- definition. A reload starts a fresh Lua state, so nothing from before a reload is kept.)
local function nothing()
	return function() end
end
drift = M

-- The names from before, drift_launch_workspace() and the rest, stay for one release: each
-- calls the new one, and a config that still defines one of them after the include is still called.
local OLD = {
	launch_workspace = "drift_launch_workspace",
	switcher_empty = "drift_switcher_empty",
	workspace_step = "drift_workspace_step",
	free_keys = "drift_free_keys",
	screens_on = "drift_screens_on",
}
for new, old in pairs(OLD) do
	local own = M[new] or nothing
	local alias = function(...)
		return M[new](...)
	end
	_G[old] = alias
	M[new] = function(...)
		if _G[old] ~= alias and type(_G[old]) == "function" then
			return _G[old](...)
		end
		return own(...)
	end
end

return M
