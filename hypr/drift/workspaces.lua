-- Workspaces per monitor: drift · Workspaces (~/.config/drift/workspaces-settings.lua, written by
-- `drift apply` from driftWorkspaces in settings.json). With no monitors listed there: Hyprland's own
-- workspaces, the keys below on them (Super+1…9 on the plain ids 1…9), "Go here at login", and the
-- launcher's and switcher's hooks do nothing.
--
-- Each listed monitor gets its own block of workspace ids, in the list's order: the first ids
-- 1-50, the second 101-150, the third 201-250 … Workspace ids are global, not per monitor; without
-- blocks a second monitor's new workspaces run into the first one's numbers. Every id of a block has
-- a rule binding it to its monitor by description (`desc:`, from the EDID: a dock's connector names
-- change between dockings), so a workspace created by scrolling or by `workspace N silent` lands on
-- the right monitor and not on the focused one. A monitor that is not connected gets nothing; its
-- block comes back when it does.
--
-- Within a block, `default` (21st id unless set) is where the monitor lands when it has nothing to
-- remember (just connected, or its last workspace was removed). It sits in the middle so scrolling
-- can grow below it too (Hyprland has no regular workspace under id 1). `names` are given to the
-- default and the ids after it, `namesBefore` to the ids right below the default (in id order: the
-- last one is the default's neighbour, one Super+wheel-up away), as targets for your autostart
-- (`place <class> on web`) and for the bar; they must be unique (Quickshell matches windows to
-- workspaces by name). No workspace is kept when empty unless `persistent` is set, which keeps the
-- default one, or its name is in `keep`.
--
--   Super + wheel          next / previous workspace of the monitor, never wrapping around; past
--                          the last (or first) one a new one is made, up to the block's edge
--   Super + Ctrl + wheel   the same, taking the focused window along
--   Super + Page_Down/Up   like the wheel (Ctrl: taking the window along)
--   Super + 1…9            the Nth workspace of the focused monitor, from its default (Shift: move
--                          the window there); without blocks workspace 1…9
--   Super + A / S / D      swap the windows of monitors 1 and 2 / 1 and 3 / 2 and 3 (each monitor
--                          keeps its workspace, only the windows change sides)
-- Each of these keys is yours if you bind it yourself, before or after require("drift"), or
-- hl.unbind it after: they go through drift.bind_free (core.lua). Scrolling needs focus to follow
-- the mouse (Settings → Keyboard & Mouse) to act on the monitor under it.
--
-- drift.launch_workspace(name) and drift.switcher_empty(name): the launcher and the switcher call
-- them (hyprctl dispatch) to move monitor `name` to an empty workspace of its block first.

local drift = require("drift.core")

local settings = drift.config .. "/drift/workspaces-settings.lua"
local s = {}
if drift.exists(settings) then
	-- Absolute: Hyprland watches it and reloads when `drift apply` changes it.
	local t = drift.loaded(settings, pcall(require, settings))
	if type(t) == "table" then
		s = t
	end
end

-- The block's numbers come with the file (`drift apply` reads them from parts/workspaces/workspaces.js,
-- their one source): BLOCK ids a block has, monitor n's block starts at (n - 1) * STRIDE + 1.
-- A file without them (from before) makes no blocks until the next `drift apply`.
local BLOCK, STRIDE, DEFAULT = tonumber(s.block), tonumber(s.stride), tonumber(s.default)
local blocks = {}
for i, m in ipairs(BLOCK and STRIDE and DEFAULT and type(s.monitors) == "table" and s.monitors or {}) do
	if type(m) == "table" and type(m.desc) == "string" and m.desc ~= "" then
		local base = (i - 1) * STRIDE + 1
		local b = {
			desc = m.desc,
			base = base,
			last = base + BLOCK - 1,
			default = base + (tonumber(m.default) or DEFAULT) - 1,
			named = {}, -- id -> name
			kept = {}, -- id -> true: kept when empty
		}
		local function name(id, n)
			if type(n) == "string" and id >= b.base and id <= b.last then
				b.named[id] = n
			end
		end
		local after = type(m.names) == "table" and m.names or {}
		local before = type(m.namesBefore) == "table" and m.namesBefore or {}
		for k, n in ipairs(after) do
			name(b.default + k - 1, n)
		end
		for k, n in ipairs(before) do
			name(b.default - #before + k - 1, n)
		end
		local keep = {}
		for _, n in ipairs(type(m.keep) == "table" and m.keep or {}) do
			keep[n] = true
		end
		for id, n in pairs(b.named) do
			b.kept[id] = keep[n] or nil
		end
		if m.persistent == true then
			b.kept[b.default] = true
		end
		blocks[#blocks + 1] = b
	end
end
-- Go here at login (startMonitor, startWorkspace): once, at Hyprland's start, never at a reload
-- (a reload gets a fresh Lua state, but no second hyprland.start). drift.lua loads autostart.lua
-- first, so its start handler (the session, the apps) has run; apps are placed silently and don't
-- take the focus from here. A workspace is a name from the blocks, an id, or else Hyprland's
-- `name:`. Its monitor (or the chosen one) not connected yet: waits up to 30 s for it.
local start_monitor = type(s.startMonitor) == "string" and s.startMonitor or ""
local start_workspace = type(s.startWorkspace) == "string" and s.startWorkspace or ""

local function start_target()
	if start_workspace == "" then
		return nil
	end
	for _, b in ipairs(blocks) do
		for id, name in pairs(b.named) do
			if name == start_workspace then
				return id, b
			end
		end
	end
	local id = tonumber(start_workspace:match("^%d+$"))
	if id then
		for _, b in ipairs(blocks) do
			if id >= b.base and id <= b.last then
				return id, b
			end
		end
		return id
	end
	return "name:" .. start_workspace
end

if start_monitor ~= "" or start_workspace ~= "" then
	local target, block = start_target()
	local waiting = false

	-- The monitors the focus needs: the chosen one, and the one the workspace's block is bound to.
	local function ready()
		local want = { start_monitor ~= "" and start_monitor or nil, block and block.desc or nil }
		for _, desc in pairs(want) do
			local found = false
			for _, m in ipairs(hl.get_monitors() or {}) do
				if m.description and m.description:sub(1, #desc) == desc then
					found = true
				end
			end
			if not found then
				return false
			end
		end
		return true
	end

	local function go()
		waiting = false
		if start_monitor ~= "" then
			hl.dispatch(hl.dsp.focus({ monitor = "desc:" .. start_monitor }))
		end
		if target then
			hl.dispatch(hl.dsp.focus({ workspace = tostring(target) }))
		end
	end

	hl.on("hyprland.start", function()
		if ready() then
			return go()
		end
		waiting = true
		hl.timer(function()
			waiting = false
		end, { timeout = 30000, type = "oneshot" })
	end)
	hl.on("monitor.added", function()
		if waiting and ready() then
			go()
		end
	end)
end

local function inside(b, id)
	return id >= b.base and id <= b.last
end

-- Hyprland's `desc:` takes the start of the description, so does this.
local function block_of_monitor(mon)
	if not (mon and mon.description) then
		return nil
	end
	for _, b in ipairs(blocks) do
		if mon.description:sub(1, #b.desc) == b.desc then
			return b
		end
	end
end

local function block_of_id(id)
	for _, b in ipairs(blocks) do
		if inside(b, id) then
			return b
		end
	end
end

-- The connected monitor a block belongs to.
local function monitor_of(b)
	for _, m in ipairs(hl.get_monitors() or {}) do
		if block_of_monitor(m) == b then
			return m
		end
	end
end

local function monitor_named(name)
	for _, m in ipairs(hl.get_monitors() or {}) do
		if m.name == name then
			return m
		end
	end
end

-- The monitor's regular workspaces, sorted by id: what Hyprland's `m~N` counts.
local function ids_on(mon)
	local ids = {}
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		if not ws.special and ws.monitor and ws.monitor.id == mon.id then
			ids[#ids + 1] = ws.id
		end
	end
	table.sort(ids)
	return ids
end

local function focus(id)
	return hl.dsp.focus({ workspace = tostring(id) })
end

-- Where `step` (1 or -1) goes from the focused monitor's workspace, or nil at the block's edge.
-- `e+1` and `m+1` wrap around at the end, and Hyprland slides by id, so wrapping from the last to
-- the first slides the wrong way. `m~N` (the Nth workspace of the monitor) doesn't wrap, but only
-- picks existing ones: past the edge the next free id of the block is returned instead, and
-- Hyprland creates it. Empty ones go away when left, so only what is in use stays.
-- `mon`: the monitor to step on (the bar's wheel), nil for the focused one.
local function ws_step(step, mon)
	mon = mon or hl.get_active_monitor()
	local active = mon and mon.active_workspace
	if not active then
		return nil
	end
	local b = block_of_monitor(mon) or block_of_id(active.id)
	if not b then
		return nil
	end
	-- Outside the block (an id Hyprland gave before the rules applied, a hotplug left-over): back
	-- to the default first.
	if not inside(b, active.id) then
		return tostring(b.default)
	end
	local ids = ids_on(mon)
	local index
	for i, id in ipairs(ids) do
		if id == active.id then
			index = i
		end
	end
	if not index then
		return nil
	end
	local target = index + step
	if target >= 1 and target <= #ids then
		return "m~" .. target
	end
	local new = target > #ids and ids[#ids] + 1 or ids[1] - 1
	return inside(b, new) and tostring(new) or nil
end

-- For your own config: `local ws = require("drift.workspaces")` (after require("drift"), which
-- loads it). A monitor is a monitor object (hl.get_monitors()), a connector name ("DP-1"), a
-- description with `desc:` in front (the start is enough, as in Hyprland; a listed monitor that is
-- not connected still has its block), or nil for the focused one. Without a block: nil.
--   ws.block(monitor)       { first, default, last, desc } of the monitor's block
--   ws.first_free(monitor)  the lowest free id of the block from the default upward, then below it;
--                           a workspace with windows or a kept one (persistent, `keep`) is taken
--   ws.step(n)              the id Super+wheel goes to from the focused monitor's workspace (1 next,
--                           -1 previous), nil at the block's edge
--   ws.id(name)             the id of a workspace named on the Workspaces page (names, namesBefore),
--                           nil for a name no block has
local M = {}

local function block_of(monitor)
	if monitor == nil then
		return block_of_monitor(hl.get_active_monitor())
	end
	if type(monitor) ~= "string" then
		return block_of_monitor(monitor)
	end
	local desc = monitor:match("^desc:(.*)$")
	if not desc then
		return block_of_monitor(monitor_named(monitor))
	end
	for _, m in ipairs(hl.get_monitors() or {}) do
		if m.description and m.description:sub(1, #desc) == desc then
			return block_of_monitor(m)
		end
	end
	for _, b in ipairs(blocks) do
		if desc:sub(1, #b.desc) == b.desc or b.desc:sub(1, #desc) == desc then
			return b
		end
	end
end

function M.block(monitor)
	local b = block_of(monitor)
	return b and { first = b.base, default = b.default, last = b.last, desc = b.desc } or nil
end

function M.first_free(monitor)
	local b = block_of(monitor)
	if not b then
		return nil
	end
	local taken = {}
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		if not ws.special and ((tonumber(ws.windows) or 0) > 0 or ws.is_persistent) then
			taken[ws.id] = true
		end
	end
	for id in pairs(b.kept) do
		taken[id] = true
	end
	for id = b.default, b.last do
		if not taken[id] then
			return id
		end
	end
	for id = b.default - 1, b.base, -1 do
		if not taken[id] then
			return id
		end
	end
end

function M.id(name)
	for _, b in ipairs(blocks) do
		for id, n in pairs(b.named) do
			if n == name then
				return id
			end
		end
	end
end

function M.step(n)
	local target = ws_step(n)
	local nth = target and tonumber(target:match("^m~(%d+)$"))
	if nth then
		return ids_on(hl.get_active_monitor())[nth]
	end
	return tonumber(target)
end

-- The wheel and the keys: Super+wheel and Super+Page_Down/Page_Up go to the next or previous
-- workspace of the monitor, with Ctrl taking the window along; Super+1…9 to the Nth one, with Shift
-- moving the window there. With blocks the steps stay in the monitor's block (ws_step) and Super+1 is
-- its default, the names following. Without (no monitor listed on the Workspaces page) the same keys
-- work on Hyprland's own workspaces: the wheel and Page through `r+1`/`r-1` (the focused monitor's
-- next or previous id, empty ones too, skipping other monitors', never wrapping), Super+1…9 on the
-- plain ids 1…9.
--
-- Every one is yours if you bind it yourself, wherever it is in your config, before or after
-- require("drift"), and so is a key you hl.unbind: they go through drift.bind_free (core.lua).
local function nth(n)
	local b = block_of_monitor(hl.get_active_monitor())
	local id = b and b.default + n - 1
	return id and id <= b.last and tostring(id) or nil
end

local step, number
if #blocks > 0 then
	step, number = ws_step, nth
else
	step = function(n)
		return n > 0 and "r+1" or "r-1"
	end
	number = function(n)
		return tostring(n)
	end
end

local function go(target)
	return hl.dsp.focus({ workspace = target })
end
local function take(target)
	return hl.dsp.window.move({ workspace = target })
end

-- The wheel over an empty part of the bar (Settings → Bar): `hyprctl dispatch
-- 'drift.workspace_step("DP-1", 1)'` goes to the next workspace of that monitor (-1: previous),
-- like Super+wheel, never wrapping; nothing happens at the block's edge. Without blocks the
-- focused monitor's `r+1` / `r-1`.
function drift.workspace_step(name, n)
	local mon = monitor_named(name)
	local target
	if #blocks > 0 and mon then
		target = ws_step(n, mon)
		local nth = target and tonumber(target:match("^m~(%d+)$"))
		if nth then
			target = ids_on(mon)[nth]
		end
	else
		target = step(n)
	end
	if target then
		return go(target)
	end
	local active = mon and mon.active_workspace
	return focus(active and active.id or 1)
end

drift.section("Workspaces")
local keys = {}
if s.scroll ~= false then
	keys[#keys + 1] = { "SUPER + mouse_down", function() return step(1) end, go, "next workspace" }
	keys[#keys + 1] = { "SUPER + mouse_up", function() return step(-1) end, go, "previous workspace" }
	keys[#keys + 1] = { "SUPER + CTRL + mouse_down", function() return step(1) end, take, "window to the next workspace" }
	keys[#keys + 1] = { "SUPER + CTRL + mouse_up", function() return step(-1) end, take, "window to the previous workspace" }
end
if s.keys ~= false then
	keys[#keys + 1] = { "SUPER + Page_Down", function() return step(1) end, go, "next workspace" }
	keys[#keys + 1] = { "SUPER + Page_Up", function() return step(-1) end, go, "previous workspace" }
	keys[#keys + 1] = { "SUPER + CTRL + Page_Down", function() return step(1) end, take, "window to the next workspace" }
	keys[#keys + 1] = { "SUPER + CTRL + Page_Up", function() return step(-1) end, take, "window to the previous workspace" }
	local of = #blocks > 0 and " of the monitor" or ""
	for n = 1, 9 do
		keys[#keys + 1] = { "SUPER + " .. n, function() return number(n) end, go, "workspace " .. n .. of }
		keys[#keys + 1] = { "SUPER + SHIFT + " .. n, function() return number(n) end, take, "window to workspace " .. n .. of }
	end
end
for _, k in ipairs(keys) do
	drift.bind_free(k[1], function()
		-- Letting go of Super afterwards doesn't open the launcher.
		drift.cancel_super_tap()
		local target = k[2]()
		if target then
			hl.dispatch(k[3](target))
		end
	end, { description = k[4] })
end

-- Launching on an empty workspace. If the app's window lands elsewhere (a window rule, a game) or
-- none comes within 10 s (the app was running), the monitor goes back instead of staying on an
-- empty workspace. One launch at a time is watched. It works without monitors listed too: the
-- launcher's "Open apps on an empty workspace" is on by default.
local pending = nil

local function back(p)
	if pending ~= p then
		return
	end
	pending = nil
	local mon = hl.get_active_monitor()
	local active = mon and mon.active_workspace
	if active and active.id == p.target and #(hl.get_workspace_windows(active) or {}) == 0 then
		hl.dispatch(focus(p.from))
	end
end

-- Both return a dispatcher: `hyprctl dispatch 'drift.launch_workspace("DP-1")'` dispatches it.
-- Doing nothing is focusing the workspace the monitor is on.
local function here()
	local mon = hl.get_active_monitor()
	return focus(mon and mon.active_workspace and mon.active_workspace.id or 1)
end

-- Without monitors listed (no blocks): the first id above `from` that no workspace has; Hyprland
-- makes it on the focused monitor.
local function free_above(from)
	local taken = {}
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		taken[ws.id] = true
	end
	local id = math.max(from, 0) + 1
	while taken[id] do
		id = id + 1
	end
	return id
end

-- The id above the highest workspace of the monitor in its block (at least above `from`), or nil
-- when that is past the block's edge.
local function above(mon, b, from)
	local highest = from
	for _, id in ipairs(ids_on(mon)) do
		if inside(b, id) and id > highest then
			highest = id
		end
	end
	return highest + 1 <= b.last and highest + 1 or nil
end

-- Watched from the first launch on, so a session that never launches this way has no handler.
local watching = false
local function watch()
	if watching then
		return
	end
	watching = true
	hl.on("window.open", function(win)
		local p = pending
		if not p then
			return
		end
		pending = nil
		if win.workspace and win.workspace.id ~= p.target then
			pending = p
			back(p)
		end
	end)
end

function drift.launch_workspace(name)
	local mon = monitor_named(name)
	local active = mon and mon.active_workspace
	if not active then
		return here()
	end
	local stay = focus(active.id)
	if #(hl.get_workspace_windows(active) or {}) == 0 then
		return stay
	end
	local target
	if #blocks == 0 then
		target = free_above(active.id)
	else
		local b = block_of_monitor(mon) or block_of_id(active.id)
		target = b and above(mon, b, math.max(b.base, active.id))
	end
	if not target then
		return stay
	end
	local p = { from = active.id, target = target }
	watch()
	pending = p
	hl.timer(function()
		back(p)
	end, { timeout = 10000, type = "oneshot" })
	return focus(target)
end


if #blocks == 0 then
	return M
end

for _, b in ipairs(blocks) do
	for id = b.base, b.last do
		hl.workspace_rule({
			workspace = tostring(id),
			monitor = "desc:" .. b.desc,
			default = (id == b.default) or nil,
			default_name = b.named[id],
			persistent = b.kept[id],
		})
	end
end

-- A monitor back (docked again, switched on, another display profile): its block's workspaces come
-- home from the monitor Hyprland moved them to when it went. Hyprland does that itself only for an
-- output of the same connector name, and a dock's MST outputs come back under a new one.
hl.on("monitor.added", function(mon)
	local b = block_of_monitor(mon)
	if not (b and mon.name) then
		return
	end
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		if not ws.special and inside(b, ws.id) and ws.monitor and ws.monitor.name ~= mon.name then
			hl.dispatch(hl.dsp.workspace.move({ workspace = tostring(ws.id), monitor = mon.name }))
		end
	end
end)

-- Not swap_monitors: that moves the workspaces with their windows. Here each monitor keeps its
-- workspace; both window lists are taken before the first move, then each window goes over silently.
local function swap(a, b)
	local ma, mb = monitor_of(blocks[a]), monitor_of(blocks[b])
	local wa, wb = ma and ma.active_workspace, mb and mb.active_workspace
	if not (wa and wb) then
		return
	end
	local from_a, from_b = hl.get_workspace_windows(wa) or {}, hl.get_workspace_windows(wb) or {}
	for _, w in ipairs(from_a) do
		hl.dispatch(hl.dsp.window.move({ window = w, workspace = wb, follow = false }))
	end
	for _, w in ipairs(from_b) do
		hl.dispatch(hl.dsp.window.move({ window = w, workspace = wa, follow = false }))
	end
end

-- Bound only while both monitors of the pair are connected: one monitor, no swap key; a
-- monitor that comes or goes binds or unbinds its pairs (drift.recheck_keys, core.lua).
if s.swapKeys ~= false then
	for _, k in ipairs({ { "SUPER + A", 1, 2 }, { "SUPER + S", 1, 3 }, { "SUPER + D", 2, 3 } }) do
		if blocks[k[3]] then
			drift.bind_free(k[1], function()
				swap(k[2], k[3])
			end, {
				description = string.format("swap the windows of monitors %d and %d", k[2], k[3]),
				when = function()
					return monitor_of(blocks[k[2]]) ~= nil and monitor_of(blocks[k[3]]) ~= nil
				end,
			})
		end
	end
	local function later()
		-- monitor.removed may still list the monitor that goes: look once Hyprland is done.
		hl.timer(drift.recheck_keys, { timeout = 300, type = "oneshot" })
	end
	hl.on("monitor.added", later)
	hl.on("monitor.removed", later)
end

-- When the last window of a monitor's visible workspace closes. To its windows (toWindows):
-- the monitor goes to its workspace with the window used last (Hyprland's focus history), so
-- closing one app shows the next instead of an empty workspace; the default, kept and persistent
-- workspaces too. Back to the default (backToDefault): with no windows left in the block (or
-- toWindows off), the monitor goes to its default and the empty one goes away (Hyprland removes it
-- once it is left); the default and the kept workspaces (persistent, `keep`) stay. At window.close
-- the window still counts on its workspace, so this looks 300 ms later; by then the user may have
-- gone elsewhere, which wins. A monitor without the focus gets it for the switch (the default may
-- not exist yet, and Hyprland makes a new one on the focused monitor), then the focus goes back.
local function last_used(b, except)
	local best, best_h
	for _, w in ipairs(hl.get_windows() or {}) do
		local ws = w.workspace
		local h = tonumber(w.focus_history_id)
		if ws and not ws.special and ws.id ~= except and inside(b, ws.id) and w.mapped ~= false and not w.hidden
			and h and h >= 0 and (not best_h or h < best_h) then
			best, best_h = ws.id, h
		end
	end
	return best
end

local function after_close(id)
	local focused = hl.get_active_monitor()
	for _, mon in ipairs(hl.get_monitors() or {}) do
		local active = mon.active_workspace
		local b = block_of_monitor(mon)
		if b and active and active.id == id and not active.special and #(hl.get_workspace_windows(active) or {}) == 0 then
			local target = s.toWindows ~= false and last_used(b, id) or nil
			if not target and s.backToDefault ~= false and id ~= b.default and not b.kept[id] and not active.is_persistent then
				target = b.default
			end
			if target then
				local away = focused and focused.name ~= mon.name
				if away then
					hl.dispatch(hl.dsp.focus({ monitor = mon.name }))
				end
				hl.dispatch(focus(target))
				if away then
					hl.dispatch(hl.dsp.focus({ monitor = focused.name }))
				end
			end
		end
	end
end

if s.backToDefault ~= false or s.toWindows ~= false then
	hl.on("window.close", function(win)
		local id = win and win.workspace and win.workspace.id
		if id then
			hl.timer(function()
				after_close(id)
			end, { timeout = 300, type = "oneshot" })
		end
	end)
end

-- A lone window on the monitor: Alt+Tab goes to an empty workspace, the next Alt+Tab comes back.
function drift.switcher_empty(name)
	local mon = monitor_named(name)
	local active = mon and mon.active_workspace
	if not active then
		return here()
	end
	if #(hl.get_workspace_windows(active) or {}) == 0 then
		return hl.dsp.focus({ workspace = "previous" })
	end
	local b = block_of_monitor(mon) or block_of_id(active.id)
	local target = b and above(mon, b, math.max(b.base, active.id))
	return focus(target or active.id)
end

return M
