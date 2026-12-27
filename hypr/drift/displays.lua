-- Display profiles (drift · Displays, bin/drift-displays). A profile is the arrangement for one
-- set of monitors, matched by description: the dock, the laptop on its own, "Laptop only" at the
-- dock. drift-displays saves it when a change is kept and applies it; this file only asks it to.
--
--   at a reload       the rules of the profile in use ($XDG_RUNTIME_DIR/drift/displays/current.lua,
--                     written by drift-displays) go on top of monitors.lua, so a reload keeps them;
--                     not while nwg-displays is open (what it saves wins then)
--   a monitor comes   `drift-displays apply` 0.5 s later: the profile of the monitors there are now
--   a monitor goes    the same 3 s later (a dock that only blinked), not for one that was dark (a
--                     dock's MST monitors drop off when they go dark) or an internal screen (the lid's)
--
--   Super+Shift+P     `drift-displays next`: the next profile, kept or not in a notification
--
-- `apply` changes only what differs from the profile, so the add and remove a change of its own
-- causes ends there. Workspaces follow by themselves: Hyprland moves those of a monitor that goes
-- to another one, and workspaces.lua brings a block's back when its monitor returns.

local drift = require("drift.core")

local runtime = drift.runtime .. "/drift/displays"
-- Where drift-displays kept them earlier: read for one release, until it writes the new place.
local old_runtime = drift.runtime .. "/drift-displays"
local tool = drift.home .. "/.local/bin/drift-displays"

local M = {}

-- nwg-displays is open: drift-displays wrote its pid into `arranging`.
local function arranging()
	local f = io.open(runtime .. "/arranging", "r")
	if not f then
		return false
	end
	local pid = (f:read("a") or ""):match("^%s*(%d+)")
	f:close()
	return pid ~= nil and drift.exists("/proc/" .. pid)
end

if not arranging() then
	-- Not `require`: Hyprland would reload whenever drift-displays writes it.
	local chunk = loadfile(runtime .. "/current.lua") or loadfile(old_runtime .. "/current.lua")
	local ok, rules = pcall(chunk or function() end)
	if ok and type(rules) == "table" then
		for _, rule in ipairs(rules) do
			if type(rule) == "table" and type(rule.output) == "string" then
				hl.monitor(rule)
			end
		end
	end
end

if not drift.exists(tool) then
	return M
end

local function internal(name)
	return name:find("^eDP") or name:find("^LVDS") or name:find("^DSI")
end

-- One run for a burst of monitor events (a dock brings three at once): the last one's timer wins.
local due = 0
function M.soon(ms)
	due = due + 1
	local mine = due
	hl.timer(function()
		if mine == due then
			hl.dispatch(hl.dsp.exec_cmd(tool .. " apply"))
		end
	end, { timeout = ms, type = "oneshot" })
end

hl.on("hyprland.start", function()
	M.soon(500)
end)
hl.on("monitor.added", function()
	M.soon(500)
end)
hl.on("monitor.removed", function(m)
	if m and (internal(m.name or "") or m.dpms_status == false) then
		return
	end
	M.soon(3000)
end)

-- Super+Shift+P: the next profile of these monitors (their own, Laptop only, named ones); a
-- notification asks whether to keep it, else it goes back after 10 s. A key you bind yourself wins.
drift.section("Laptop")
drift.bind_free("SUPER + SHIFT + P", hl.dsp.exec_cmd(tool .. " next"), { description = "next display profile (10 s to keep it)" })

return M
