-- What the other modules share: where things are, which parts are installed and on, and the
-- actions a user config can put on its own keys (require("drift").toggle(…) and the like).

local M = {}

M.home = os.getenv("HOME") or ""
M.config = os.getenv("XDG_CONFIG_HOME") or (M.home .. "/.config")
-- Files that last one login: $XDG_RUNTIME_DIR, else /run/user/<uid> as systemd makes it;
-- never /tmp, which everyone may write to (displays.lua loads Lua from here).
M.runtime = os.getenv("XDG_RUNTIME_DIR") or ""
if M.runtime:sub(1, 1) ~= "/" then
	local id = io.popen("id -u")
	M.runtime = "/run/user/" .. ((id and id:read("l")) or "0")
	if id then
		id:close()
	end
end

function M.exists(path)
	local f = io.open(path, "r")
	if f then
		f:close()
	end
	return f ~= nil
end

-- What `pcall(require, name)` gave for a generated or user file (`drift apply`'s *-settings.lua,
-- nwg-displays' monitors.lua): its value, or nil when it failed, so the caller keeps its defaults
-- and the rest of the module still loads (keys, autostart, the bar). Hyprland 0.56's own
-- `require` already turns an error inside the file into a config error (`hyprctl configerrors`)
-- and returns an empty table; what reaches here is what it lets through (a module it can't find)
-- or any error under plain Lua (the tests): one line in Hyprland's log.
function M.loaded(name, ok, value)
	if ok then
		return value
	end
	print("drift: " .. name .. " not loaded, its defaults stay: " .. tostring(value))
	return nil
end

local off = {}
local list = io.open(M.config .. "/drift/off", "r")
if list then
	for line in list:lines() do
		local id = line:gsub("#.*", ""):match("^%s*(.-)%s*$")
		if id ~= "" then
			off[id] = true
		end
	end
	list:close()
end

function M.installed(surface)
	return M.exists(M.config .. "/quickshell/" .. surface .. "/shell.qml")
end

-- Installed and not switched off (~/.config/drift/off, `drift parts off <id>`).
function M.on(part)
	return M.installed(part) and not off[part]
end

-- A surface's global shortcut (`action`: toggle, notifications …) on the monitor under the pointer,
-- no process spawned; with no monitor there, its IPC call of the same name (or `call`).
function M.shortcut(name, action, call)
	return function()
		local m = hl.get_monitor_at_cursor()
		if m then
			hl.dispatch(hl.dsp.global("drift" .. name .. ":" .. action .. "-" .. m.name))
		else
			hl.dispatch(hl.dsp.exec_cmd("qs -c " .. name .. " ipc call " .. name .. " " .. (call or action)))
		end
	end
end

-- A surface's toggle on the monitor under the pointer.
function M.toggle(name)
	return M.shortcut(name, "toggle")
end

-- The keys and layers the parts declare in part.json (`keys`, `layers`): ~/.config/drift/parts.lua,
-- written by `drift apply` and `drift install` (bin/drift_lib/partlua.py). Empty lists without it.
local parts
function M.parts()
	if parts == nil then
		local file = M.config .. "/drift/parts.lua"
		local t = M.exists(file) and M.loaded(file, pcall(require, file)) or nil
		parts = type(t) == "table" and t or {}
		parts.keys = type(parts.keys) == "table" and parts.keys or {}
		parts.layers = type(parts.layers) == "table" and parts.layers or {}
	end
	return parts
end

-- The group the binds after it belong to on Settings → Keys and in docs/KEYS.md
-- (`drift docs` reads it by loading this module against tests/unit/hypr_mock.lua). Nothing in
-- Hyprland reads it.
M.section_name = ""
function M.section(name)
	M.section_name = name
end

function M.run(key, cmd, description, opts)
	opts = opts or {}
	opts.description = description
	hl.bind(key, hl.dsp.exec_cmd(cmd), opts)
end

-- A bare Super tap opens the launcher. For your own Super combinations that Hyprland may still
-- count as a tap (Super + wheel): call this from them.
M.tap_cancelled = false
function M.cancel_super_tap()
	M.tap_cancelled = true
end

-- Keys that are yours if you bind them yourself, before or after require("drift").
-- Hyprland keeps every hl.bind of a key and runs them all, and its Lua API can't list the binds
-- made so far. So M.bind_free's keys are bound only after the whole config has loaded: on
-- config.reloaded (and at hyprland.start, should hyprctl not be up at the first load) Hyprland's
-- own list (`hyprctl binds -j`) goes to a file, then `hyprctl eval` calls drift.free_keys(), which
-- binds only the keys nobody else has and you did not hl.unbind. No list readable: nothing bound.

-- "SUPER + SHIFT + left" -> "65:left", as a bind in `hyprctl binds -j` (modmask, key) reads.
local MODS = { SHIFT = 1, CTRL = 4, CONTROL = 4, ALT = 8, SUPER = 64 }
local SAME = { next = "page_down", prior = "page_up" }
local function id_of(mask, key)
	key = key:lower()
	return mask .. ":" .. (SAME[key] or key)
end
function M.key_id(spec)
	local mask, key = 0, nil
	for part in spec:gmatch("[^+%s]+") do
		if MODS[part:upper()] then
			mask = mask + MODS[part:upper()]
		else
			key = part
		end
	end
	return id_of(mask, key or "")
end

-- The keys bound in a `hyprctl binds -j` dump, outside submaps; nil if it isn't a whole dump.
local function taken(text)
	if not (text and text:match("^%s*%[") and text:match("%]%s*$")) then
		return nil
	end
	local set = {}
	for bind in text:gmatch("%b{}") do
		local mask, key = tonumber(bind:match('"modmask":%s*(%d+)')), bind:match('"key":%s*"(.-)"')
		if mask and key and key ~= "" and bind:match('"submap":%s*""') then
			set[id_of(mask, key)] = true
		end
	end
	return set
end

-- What hl.unbind took away after the include stays free. A reload starts a fresh Lua state
-- (Hyprland 0.56: every module, global, handler, timer and bind is gone and the config runs again),
-- so the wrapper goes on at every load and nothing here needs a guard against stacking.
local unbound = {}
local real_unbind = hl.unbind
hl.unbind = function(key, ...)
	unbound[key == "all" and "all" or M.key_id(tostring(key))] = true
	return real_unbind(key, ...)
end

local pending, bound, last = {}, {}, nil
local dump = M.runtime .. "/drift-free-keys-" .. (tostring({}):match("0x(%x+)") or os.time()) .. ".json"

-- Free and wanted: nobody else has the key, you did not hl.unbind it, and its `when` (if any) holds.
local function wanted(k, id)
	return not (last[id] or unbound[id] or unbound.all) and (k[5] == nil or k[5]())
end

function M.free_keys(file)
	if file ~= dump then
		return -- from before a reload
	end
	local f = io.open(dump, "r")
	local set = f and taken(f:read("a"))
	if f then
		f:close()
		os.remove(dump)
	end
	if not set or unbound.all then
		return
	end
	last = set
	for _, k in ipairs(pending) do
		local id = M.key_id(k[1])
		if not bound[id] and wanted(k, id) then
			bound[id] = true
			M.section_name = k[4]
			hl.bind(k[1], k[2], k[3])
		end
	end
end

-- A key with a `when` (the swap keys: both monitors connected) asks again: bound when it holds now,
-- unbound when it no longer does. Nothing before the first free_keys (`last`: Hyprland's own list).
function M.recheck_keys()
	if not last then
		return
	end
	for _, k in ipairs(pending) do
		local id = M.key_id(k[1])
		if k[5] then
			if bound[id] and not k[5]() then
				bound[id] = nil
				real_unbind(k[1])
			elseif not bound[id] and wanted(k, id) then
				bound[id] = true
				M.section_name = k[4]
				hl.bind(k[1], k[2], k[3])
			end
		end
	end
end

local function look()
	-- Through a file of its own, written only once hyprctl answered: a failed hyprctl leaves nothing
	-- behind (not even while it tries again: --verify-config has no socket at all). At the start
	-- Hyprland's socket may not answer yet (seen in a nested 0.56.2: no key bound until the next
	-- reload), so it tries again for 10 s.
	hl.exec_cmd(string.format([[for i in $(seq 20); do j=$(hyprctl binds -j) && printf '%%s' "$j" > '%s' && hyprctl eval 'drift.free_keys("%s")' && break; sleep 0.5; done]],
		dump, dump))
end

-- Bind `key` to `action` (a dispatcher or a function) once the config has loaded, unless the user
-- has the key: `opts` as for hl.bind.
function M.bind_free(key, action, opts)
	if #pending == 0 then
		hl.on("config.reloaded", look)
		hl.on("hyprland.start", look)
	end
	-- opts.when: a function, the key is bound only while it returns true (M.recheck_keys).
	local when
	if opts and opts.when then
		when = opts.when
		local copy = {}
		for k, v in pairs(opts) do
			if k ~= "when" then
				copy[k] = v
			end
		end
		opts = copy
	end
	pending[#pending + 1] = { key, action, opts, M.section_name, when }
end

return M
