-- "Bring back open apps" (Settings → Autostart, `pickUp` in ~/.config/drift/autostart-settings.lua,
-- written by `drift apply`). Off, or no file: nothing here runs. Else two halves:
--
-- Recording. When a window opens, closes or changes its workspace, the list of windows goes to a file
-- in $XDG_RUNTIME_DIR, RECORD_MS later at the earliest and only when it changed, and `drift-autostart
-- record` makes the snapshot from it (which app each one is, on disk in one step). No process waits.
-- Games and launchers (games.lua) and special workspaces are left out here, the rest there.
-- Nothing is recorded before the login is settled (`pick_up_done`, or SETTLE_SECONDS after the login), so
-- a freeze in the first minutes keeps the list from before, nor while Log out closes the windows
-- (`pick_up_hold`, called by the power menu).
--
-- Bringing back. `drift-autostart pick-up` runs at login. Before it starts an app it says where each
-- of its windows goes (`pick_up_expect`); a window that then opens is moved there without focus.
local drift = require("drift.core")
local autostart = require("drift.autostart")
local games = require("drift.games")
local workspaces = require("drift.workspaces")

local RECORD_MS = 5000
-- Only which workspace a monitor shows changed: that can wait.
local SHOWN_MS = 60000
local SETTLE_SECONDS = 180
local HOLD_SECONDS = 150
-- How long a window that was announced may take to open.
local EXPECT_SECONDS = 120

function drift.pick_up_hold() end

local file = drift.config .. "/drift/autostart-settings.lua"
local s = drift.exists(file) and drift.loaded(file, pcall(require, file)) or nil
local mode = type(s) == "table" and s.pickUp or "off"
if mode ~= "ask" and mode ~= "always" then
	return
end

local instance = os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or "hyprland"
local TOOL = drift.home .. "/.local/bin/drift-autostart"
local windows_file = drift.runtime .. "/drift-windows-" .. instance
local settled_file = drift.runtime .. "/drift-picked-up-" .. instance
local login = autostart.login_time()
local settled = drift.exists(settled_file)
local held_until, last = 0, nil

local function clean(text)
	return (tostring(text or ""):gsub("[%c]", " "))
end

-- One line a window (tab separated: class, pid, floating, workspace, monitor's description and name),
-- by workspace and place on it, then one a monitor: the workspace it shows.
local function listing()
	local rows = {}
	for _, w in ipairs(hl.get_windows() or {}) do
		local ws, mon = w.workspace, w.monitor
		if ws and mon and not ws.special and (w.class or "") ~= "" and not games.is_launcher(w) and not games.is_game(w) then
			local at = type(w.at) == "table" and w.at or {}
			rows[#rows + 1] = {
				ws.id or 0, tonumber(at.x or at[1]) or 0, tonumber(at.y or at[2]) or 0,
				table.concat({ "window", clean(w.class), w.pid or 0, w.floating and 1 or 0, ws.id or 0, clean(mon.description), clean(mon.name) }, "\t"),
			}
		end
	end
	table.sort(rows, function(a, b)
		for i = 1, 3 do
			if a[i] ~= b[i] then
				return a[i] < b[i]
			end
		end
		return a[4] < b[4]
	end)
	local out = {}
	for i, r in ipairs(rows) do
		out[i] = r[4]
	end
	for _, m in ipairs(hl.get_monitors() or {}) do
		if m.active_workspace then
			out[#out + 1] = table.concat({ "shown", m.active_workspace.id or 0, clean(m.description), clean(m.name) }, "\t")
		end
	end
	return table.concat(out, "\n") .. "\n"
end

-- One recording waits at a time, the earlier of two.
local due, turn = nil, 0
local function record_in(ms)
	local at = os.time() + ms / 1000
	if due and due <= at then
		return
	end
	due, turn = at, turn + 1
	local mine = turn
	hl.timer(function()
		if mine ~= turn then
			return
		end
		due = nil
		local now = os.time()
		local wait = math.max(held_until - now, settled and 0 or login + SETTLE_SECONDS - now)
		if wait > 0 then
			return record_in(wait * 1000 + 1000)
		end
		local text = listing()
		if text == last then
			return
		end
		-- The runtime folder is the user's own (0700) and in RAM.
		local f = io.open(windows_file, "w")
		if f then
			f:write(text)
			f:close()
			last = text
			hl.exec_cmd(TOOL .. " record " .. windows_file)
		end
	end, { timeout = math.max(1, math.floor(ms)), type = "oneshot" })
end

for _, event in ipairs({ "window.open", "window.close", "window.move_to_workspace", "workspace.move_to_monitor" }) do
	hl.on(event, function()
		record_in(RECORD_MS)
	end)
end
hl.on("workspace.active", function()
	record_in(SHOWN_MS)
end)
-- After a login, and when it was just switched on.
record_in(RECORD_MS)

function drift.pick_up_hold()
	held_until = os.time() + HOLD_SECONDS
end

-- ---- bringing back ----

local expected = {}
-- A workspace of before ("monitor\tid") -> the one it is now.
local now_on = {}

local function monitor_of(desc, name)
	for _, m in ipairs(hl.get_monitors() or {}) do
		if (desc ~= "" and m.description == desc) or (desc == "" and m.name == name) then
			return m
		end
	end
end

-- The workspace a window of before goes to, and its monitor: the same id where that monitor is there
-- and the id is not in use on another one, else a free one, the same for all that shared it. A monitor
-- that is not connected: the focused one's.
local function target(monitor, name, id)
	local key = monitor .. "\t" .. name .. "\t" .. id
	local mon = monitor_of(monitor, name)
	if now_on[key] then
		return now_on[key], mon or hl.get_active_monitor()
	end
	local to
	if mon then
		local block = workspaces.block(mon)
		to = (not block or (id >= block.first and id <= block.last)) and id or nil
		for _, ws in ipairs(hl.get_workspaces() or {}) do
			if ws.id == id and ws.monitor and ws.monitor.id ~= mon.id then
				to = nil
			end
		end
	else
		mon = hl.get_active_monitor()
	end
	if not mon then
		return nil
	end
	now_on[key] = to or autostart.free_on(mon)
	return now_on[key], mon
end

local function command_line(pid)
	local f = io.open(("/proc/%d/cmdline"):format(tonumber(pid) or 0), "rb")
	local text = f and f:read("a") or ""
	if f then
		f:close()
	end
	return " " .. text:gsub("%z", " ") .. " "
end

-- All of `options` stand in the command line `line`.
local function has_all(line, options)
	for _, o in ipairs(options) do
		if not line:find(" " .. o .. " ", 1, true) then
			return false
		end
	end
	return true
end

-- The first announced window `w` can be: its class, its profile's options, and no other profile's.
local function match(w)
	local line
	for i, e in ipairs(expected) do
		if (w.class == e.class or w.initial_class == e.class) and os.time() <= e.till then
			line = line or command_line(w.pid)
			local other = false
			for _, options in ipairs(e.without) do
				other = other or has_all(line, options)
			end
			if has_all(line, e.with) and not other then
				return i, e
			end
		end
	end
end

local function release(e)
	for _, o in ipairs(expected) do
		if o.class == e.class then
			return
		end
	end
	if e.rule then
		e.rule:set_enabled(false)
	end
end

hl.on("window.open", function(w)
	if #expected == 0 or not w then
		return
	end
	local i, e = match(w)
	if not e then
		return
	end
	local id, mon = target(e.monitor, e.name, e.workspace)
	if not id then
		return
	end
	-- A new workspace is made on the window's monitor whatever the rules say (games.lua).
	hl.dispatch(hl.dsp.window.move({ window = w, workspace = tostring(id), follow = false }))
	hl.dispatch(hl.dsp.workspace.move({ workspace = tostring(id), monitor = mon.name }))
	-- A splash or a dialog comes before the window it belongs to.
	if not w.floating or e.floating then
		table.remove(expected, i)
		release(e)
	end
end)

-- list: { { class, with = {options}, without = {{options}, …}, monitor = description, name, workspace, floating }, … }
function drift.pick_up_expect(list)
	for _, e in ipairs(list) do
		e.till = os.time() + EXPECT_SECONDS
		e.rule = hl.window_rule({
			name = "drift-pick-up-" .. e.class,
			match = { class = "^(" .. e.class:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?{}|\\]", "\\%0") .. ")$" },
			no_initial_focus = true,
		})
		if e.rule then
			e.rule:set_enabled(true)
		end
		expected[#expected + 1] = e
	end
	hl.timer(function()
		for i = #expected, 1, -1 do
			if os.time() >= expected[i].till then
				release(table.remove(expected, i))
			end
		end
	end, { timeout = (EXPECT_SECONDS + 1) * 1000, type = "oneshot" })
end

-- Every app is started. shown: { { monitor = description, name, workspace }, … }: a monitor that
-- still shows an empty workspace shows the one it did. The focus stays on its monitor.
function drift.pick_up_done(shown)
	for _, e in ipairs(shown or {}) do
		local mon = monitor_of(e.monitor, e.name)
		local id = mon and now_on[e.monitor .. "\t" .. e.name .. "\t" .. e.workspace]
		local active = mon and mon.active_workspace
		if id and active and active.id ~= id and (tonumber(active.windows) or 0) == 0 then
			mon:set_workspace(tostring(id))
		end
	end
	local f = io.open(settled_file, "w")
	if f then
		f:close()
	end
	settled = true
	due = nil
	record_in(RECORD_MS)
end

hl.on("hyprland.start", function()
	hl.exec_cmd(TOOL .. " pick-up")
end)
