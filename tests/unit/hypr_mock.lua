-- Loads a Hyprland Lua config against a recording stand-in for `hl` and prints what ends up in
-- effect, one thing a line: lua hypr_mock.lua <config dir>   (reads only; runs nothing)
-- DRIFT_MOCK_ROOT, if set, stands in for / when the config looks at /proc or /sys.
-- DRIFT_MOCK_MONITORS: the monitors' names, comma separated (default MON-1).
-- DRIFT_MOCK_SECTIONS: print each bind's drift.section() as well ("section\t<key>\t<section>\t<description>").
-- A config (the test's user part) can set up monitors and workspaces and act through the global
-- `mock`: mock.state{monitors = {{name, description, active}}, workspaces = {{id, monitor, windows}},
-- focused = name, windows = {{address, class, title, pid, floating, workspace (an id), fullscreen, at, size}},
-- cursor = {x, y}},
-- mock.press(key), mock.emit(event, arg), mock.timers(), mock.start(), mock.focus(address): each returns what was
-- dispatched, as a bind's effect is printed. mock.window(address) is a window of the state, as
-- Hyprland hands it to an event. mock.monitor(output): the monitor rule in effect for that output.
-- Like Hyprland (0.56.2, hlMonitor), hl.monitor merges into the earlier rule for the same output:
-- a key it leaves out keeps its value; a `rule monitor` line shows the merged rule.
local dir = arg[1]
package.path = dir .. "/?.lua;" .. package.path
-- Like Hyprland: require("/abs/path.lua") (also ./, ../, ~/) loads that file.
table.insert(package.searchers, 2, function(name)
	if not (name:find("^/") or name:find("^%.%.?/") or name:find("^~/")) then return nil end
	local path = name:gsub("^~", os.getenv("HOME") or "~")
	if not path:find("%.lua$") then path = path .. ".lua" end
	local f, err = loadfile(path)
	if not f then return "\n\t" .. err end
	return f, path
end)
local binds, out, config, env, anim, start = {}, {}, {}, {}, {}, {}

local root = os.getenv("DRIFT_MOCK_ROOT")
if root then
	local open = io.open
	io.open = function(path, ...)
		if path:find("^/proc/") or path:find("^/sys/") then
			path = root .. path
		end
		return open(path, ...)
	end
end

local function ser(v)
	if type(v) ~= "table" then
		return type(v) == "function" and "<lua>" or tostring(v)
	end
	local keys = {}
	for k in pairs(v) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local p = {}
	for _, k in ipairs(keys) do p[#p + 1] = tostring(k) .. "=" .. ser(v[k]) end
	return "{" .. table.concat(p, ",") .. "}"
end
local function dsp(path)
	return setmetatable({}, {
		__index = function(_, k) return dsp(path == "" and k or path .. "." .. k) end,
		__call = function(_, ...)
			local a = {}
			for _, x in ipairs({ ... }) do a[#a + 1] = ser(x) end
			return path .. "(" .. table.concat(a, ",") .. ")"
		end,
	})
end
local function norm(key) return (key:gsub("%s", ""):upper()) end
local function merge(into, from, prefix)
	for k, v in pairs(from) do
		if type(v) == "table" then merge(into, v, prefix .. k .. ".")
		else into[prefix .. k] = tostring(v) end
	end
end
local function add(kind) return function(t) out[#out + 1] = kind .. " " .. ser(t) end end

local dispatched = {}
local handlers, timers, workspaces, windows, cursor, active = {}, {}, {}, {}, nil, nil
local monitors, monitor_rules = {}, {}
for name in (os.getenv("DRIFT_MOCK_MONITORS") or "MON-1"):gmatch("[^,]+") do
	monitors[#monitors + 1] = { name = name, id = #monitors, description = "mock", active_workspace = { id = 1 },
		width = 2880, height = 1800, refresh_rate = 60, x = 2560 * #monitors, y = 0, scale = 2 }
end
local monitor = monitors[1]
hl = {
	dsp = dsp(""),
	bind = function(key, d, o)
		o = o or {}
		local flags = {}
		for k, v in pairs(o) do if k ~= "description" and v then flags[#flags + 1] = k end end
		table.sort(flags)
		local core = package.loaded["drift.core"]
		binds[#binds + 1] = { key = norm(key), shown = key, d = d, flags = table.concat(flags, ","), desc = o.description or "",
			section = type(core) == "table" and core.section_name or "" }
	end,
	unbind = function(key)
		for i = #binds, 1, -1 do if binds[i].key == norm(key) then table.remove(binds, i) end end
	end,
	dispatch = function(d) if type(d) == "function" then d() else dispatched[#dispatched + 1] = d end end,
	config = function(t) merge(config, t, "") end,
	env = function(k, v) env[k] = v end,
	animation = function(t) anim[t.leaf] = ser(t) end,
	curve = function(n, t) out[#out + 1] = "curve " .. n .. " " .. ser(t) end,
	window_rule = add("window_rule"),
	layer_rule = add("layer_rule"),
	workspace_rule = add("workspace_rule"),
	monitor = function(t)
		local rule = monitor_rules[t.output] or {}
		for k, v in pairs(t) do rule[k] = v end
		monitor_rules[t.output] = rule
		out[#out + 1] = "monitor " .. ser(rule)
	end,
	gesture = add("gesture"),
	device = add("device"),
	exec_cmd = function(c) start[#start + 1] = c end,
	on = function(ev, f)
		if ev == "hyprland.start" then start[#start + 1] = f
		else
			out[#out + 1] = "on " .. ev
			handlers[ev] = handlers[ev] or {}
			table.insert(handlers[ev], f)
		end
		return { remove = function() end }
	end,
	timer = function(f, o)
		out[#out + 1] = "timer " .. ser(o)
		timers[#timers + 1] = f
	end,
	get_config = function() return true end,
	get_monitor_at_cursor = function() return monitor end,
	get_active_monitor = function() return monitor end,
	get_monitors = function() return monitors end,
	get_monitor = function(name)
		for _, m in ipairs(monitors) do if m.name == name then return m end end
	end,
	get_workspaces = function() return workspaces end,
	get_workspace_windows = function(ws)
		local list = {}
		for _, w in ipairs(windows) do if w.workspace and w.workspace.id == ws.id then list[#list + 1] = w end end
		if #list > 0 then return list end
		for i = 1, ws.windows or 0 do list[i] = { address = string.format("0x%d%02d", ws.id, i) } end
		return list
	end,
	get_windows = function() return windows end,
	get_window = function(sel)
		for _, w in ipairs(windows) do if "address:" .. w.address == sel then return w end end
	end,
	get_active_window = function() return active end,
	get_cursor_pos = function() return cursor end,
}

-- What a bind does when pressed: Lua functions are run and their dispatches listed.
local function effect(d)
	if type(d) ~= "function" then return d end
	dispatched = {}
	local ok = pcall(d)
	return "lua[" .. table.concat(dispatched, "; ") .. (ok and "" or " !error") .. "]"
end

mock = {
	state = function(t)
		monitors, workspaces, windows, cursor = {}, {}, {}, t.cursor
		local named = {}
		for i, m in ipairs(t.monitors) do
			monitors[i] = { name = m.name, id = i - 1, description = m.description or "mock", width = 2560, height = 1440,
				refresh_rate = 60, x = 2560 * (i - 1), y = 0, scale = 1 }
			named[m.name] = monitors[i]
		end
		for _, w in ipairs(t.workspaces or {}) do
			workspaces[#workspaces + 1] = { id = w.id, name = tostring(w.id), special = w.special or false, is_persistent = w.persistent or nil,
				monitor = named[w.monitor] and { id = named[w.monitor].id, name = w.monitor }, windows = w.windows or 0 }
		end
		for _, w in ipairs(t.windows or {}) do
			local win = {}
			for k, v in pairs(w) do win[k] = v end
			for _, ws in ipairs(workspaces) do if ws.id == w.workspace then win.workspace = ws end end
			if type(w.workspace) ~= "table" and win.workspace == w.workspace then
				win.workspace = { id = w.workspace, special = type(w.workspace) == "string" }
			end
			windows[#windows + 1] = win
		end
		for _, m in ipairs(t.monitors) do
			for _, ws in ipairs(workspaces) do
				if ws.id == m.active then named[m.name].active_workspace = ws end
			end
		end
		monitor = named[t.focused or (t.monitors[1] or {}).name]
	end,
	window = function(address)
		for _, w in ipairs(windows) do if w.address == address then return w end end
	end,
	monitor = function(output) return monitor_rules[output] and ser(monitor_rules[output]) or "none" end,
	press = function(key)
		local found
		for _, b in ipairs(binds) do if b.key == norm(key) then found = b end end
		return found and effect(found.d) or "unbound"
	end,
	emit = function(ev, arg)
		return effect(function() for _, f in ipairs(handlers[ev] or {}) do f(arg) end end)
	end,
	-- Hyprland's start: the hyprland.start handlers registered so far.
	start = function()
		local handlers_now = {}
		for _, h in ipairs(start) do if type(h) == "function" then handlers_now[#handlers_now + 1] = h end end
		return effect(function() for _, f in ipairs(handlers_now) do f() end end)
	end,
	-- The focus goes to a window of the state (nil: to none; the event then brings the window that
	-- closed, as Hyprland 0.57 does).
	focus = function(address)
		local before = active
		active = address and mock.window(address)
		return mock.emit("window.active", active or before)
	end,
	timers = function()
		local due = timers
		timers = {}
		return effect(function() for _, f in ipairs(due) do f() end end)
	end,
}

dofile(dir .. "/hyprland.lua")

local registered = start
local started = {}
for _, h in ipairs(registered) do
	if type(h) == "function" then
		start = {}
		h()
		for _, c in ipairs(start) do started[#started + 1] = c end
	else
		started[#started + 1] = h
	end
end

for i, b in ipairs(binds) do print(table.concat({ "bind", b.shown, b.flags, effect(b.d), b.desc }, "\t")) end
-- DRIFT_MOCK_SECTIONS: also each bind's drift.section() (core.lua), for `drift docs` (bin/drift_lib/keys.py).
if os.getenv("DRIFT_MOCK_SECTIONS") then
	for _, b in ipairs(binds) do print(table.concat({ "section", b.shown, b.section, b.desc }, "\t")) end
end
for k, v in pairs(config) do print("config\t" .. k .. " = " .. v) end
for k, v in pairs(env) do print("env\t" .. k .. " = " .. v) end
for _, v in pairs(anim) do print("animation\t" .. v) end
for _, v in ipairs(out) do print("rule\t" .. v) end
for _, v in ipairs(started) do print("start\t" .. v) end
for _, name in ipairs({ "drift_launch_workspace", "drift_switcher_empty" }) do
	if _G[name] then print("function\t" .. name) end
end
for _, name in ipairs({ "launch_workspace", "switcher_empty", "workspace_step", "free_keys", "screens_on" }) do
	if type(drift) == "table" and drift[name] then print("function\tdrift." .. name) end
end
