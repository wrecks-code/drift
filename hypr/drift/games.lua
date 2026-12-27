-- Games: drift · Games (~/.config/drift/games-settings.lua, written by `drift apply` from driftGames
-- in settings.json). Off by default: with `enabled` false, or no file, nothing here runs (no rule,
-- no key, no handler), so a machine without games behaves as without this module.
--
-- What works for every game lives here; what names one game or tool (a game's own window titles, a
-- tracker app) stays in your own config. The detection below is shared by everything game-related
-- and usable from your config too, on or off (`local games = require("drift.games")`, after
-- `require("drift")`):
--
--   games.is_game(w)        true for a game's window (w: a Hyprland window, or { class, title, pid }),
--                           with why as the second value: "class" or "steam"; false for anything else
--   games.is_game_class(c)  steam_app_<digits> or steam_app_default (Proton, Lutris/umu)
--   games.steam_app_id(pid) the SteamAppId in the process's environment (native Steam games keep
--                           their own class, e.g. dota2), nil without one
--   games.not_a_game(w)     "title" (a launcher's or installer's), "program" (a known launcher or
--                           Wine helper, from /proc/<pid>/cmdline) or nil
--   games.is_launcher(w)    its process runs one of games.LAUNCHERS
--   games.is_wine_helper(w) its process runs one of games.WINE_HELPERS
--   games.wine_menu(w)      x, y, width, height of a Wine popup menu (an untitled floating window of
--                           a steam_app_* class), nil for anything else
--   games.units(pid)        the systemd units of a program under app.slice, outermost first, nil for
--                           one that has none of its own (in the compositor's, a terminal login …)
--   games.enabled           drift · Games is switched on
--
-- Switched on, as the page says (each on unless switched off):
--   ownWorkspace    each game on a fresh workspace of `monitor`, fullscreen; a second window of
--                   the same process joins it; launchers share one workspace and stay windowed
--   focusedGameFirst  (off unless switched on) the focused game gets a larger CPU share
--   steamWorkspace  the Steam client on a workspace of its own on `monitor`, its dialogs float
--   wineTray        xembedsniproxy for Wine's tray icons, its container windows out of sight,
--                   Wine menus closed by a click outside them
--   monitor         the start of a monitor's description; "" = the focused monitor

local drift = require("drift.core")

local M = {}

local settings = drift.config .. "/drift/games-settings.lua"
local s = {}
if drift.exists(settings) then
	-- Absolute: Hyprland watches it and reloads when `drift apply` changes it.
	local t = drift.loaded(settings, pcall(require, settings))
	if type(t) == "table" then
		s = t
	end
end
M.enabled = s.enabled == true

-- Programs that are never a game, lower case: launchers and their helpers, and Wine's own
-- processes (they open windows and tray icons in a game's prefix).
M.LAUNCHERS = {
	"battle.net.exe",
	"battle.net launcher.exe",
	"battle.net helper.exe",
	"agent.exe",
	"blizzarderror.exe",
	"epicgameslauncher.exe",
	"epicwebhelper.exe",
	"upc.exe",
	"ubisoftconnect.exe",
	"uplaywebcore.exe",
}
M.WINE_HELPERS = {
	"explorer.exe",
	"services.exe",
	"winedevice.exe",
	"rundll32.exe",
	"conhost.exe",
}

local function read(path)
	local f = io.open(path, "rb")
	if not f then
		return nil
	end
	local data = f:read("a")
	f:close()
	return data
end

local function proc(pid, file)
	pid = tonumber(pid)
	if not pid or pid <= 0 or pid ~= math.floor(pid) then
		return nil
	end
	return read(("/proc/%d/%s"):format(pid, file))
end

function M.is_game_class(class)
	return type(class) == "string" and (class == "steam_app_default" or class:match("^steam_app_%d+$") ~= nil)
end

-- /proc/<pid>/environ: NUL-separated NAME=value entries.
function M.steam_app_id(pid)
	local env = proc(pid, "environ")
	if not env then
		return nil
	end
	local pos = 1
	while pos <= #env do
		local stop = env:find("\0", pos, true) or (#env + 1)
		local entry = env:sub(pos, stop - 1)
		local id = entry:match("^SteamAppId=(.+)$")
		if id then
			return id
		end
		pos = stop + 1
	end
	return nil
end

-- A listed program in the command line: as its own path component (after the start, / or \) and
-- ending there (end, NUL, space or quote). Wine rewrites a process's command line to the Windows
-- one ("C:\Program Files (x86)\Battle.net\Battle.net Launcher.exe" --flag), so it is not split
-- into arguments but searched as a whole.
local function runs(cmdline, names)
	for _, name in ipairs(names) do
		local from = 1
		while true do
			local a, b = cmdline:find(name, from, true)
			if not a then
				break
			end
			local before, after = cmdline:sub(a - 1, a - 1), cmdline:sub(b + 1, b + 1)
			if (a == 1 or before == "/" or before == "\\" or before == "\0" or before == '"')
				and (after == "" or after == "\0" or after == " " or after == '"') then
				return true
			end
			from = a + 1
		end
	end
	return false
end

local function runs_one_of(w, names)
	local cmdline = proc(w.pid, "cmdline")
	return cmdline ~= nil and runs(cmdline:lower(), names)
end

function M.is_launcher(w)
	return w ~= nil and runs_one_of(w, M.LAUNCHERS)
end

function M.is_wine_helper(w)
	return w ~= nil and runs_one_of(w, M.WINE_HELPERS)
end

function M.not_a_game(w)
	local title = type(w.title) == "string" and w.title or ""
	if title:find("^Setup") or title:find("InstallShield", 1, true) then
		return "title"
	end
	if M.is_launcher(w) or M.is_wine_helper(w) then
		return "program"
	end
	return nil
end

function M.is_game(w)
	if w == nil or M.not_a_game(w) then
		return false
	end
	if M.is_game_class(w.class) then
		return true, "class"
	end
	if M.steam_app_id(w.pid) then
		return true, "steam"
	end
	return false
end

-- An untitled floating window of a Wine game class: a Wine popup menu (a tray icon's). Its x, y,
-- width, height when it is one.
function M.wine_menu(w)
	if not (w and w.floating and w.at and w.size) or not (w.class or ""):match("^steam_app_") then
		return nil
	end
	if (w.title or "") ~= "" or (w.workspace and w.workspace.special) then
		return nil
	end
	return w.at[1] or w.at.x, w.at[2] or w.at.y, w.size[1] or w.size.x, w.size[2] or w.size.y
end

-- /proc/<pid>/cgroup: the units from below app.slice down to the program's own scope or service.
-- A CPU weight counts only among siblings, so each of them needs it (Flatpak apps sit one slice
-- deeper). Anything outside app.slice (the shell's session.slice, a login's own scope) has none
-- here, nor has a program that shares its unit with the compositor.
function M.units(pid)
	local function path(cgroup)
		return cgroup and cgroup:match("0::[^\n]*/user@%d+%.service/app%.slice/([^\n]+)")
	end
	local own, units = path(proc(pid, "cgroup")), {}
	for name in (own or ""):gmatch("[^/]+") do
		units[#units + 1] = name
		if name:match("%.scope$") or name:match("%.service$") then
			local compositor = path(read("/proc/self/cgroup"))
			local ours = table.concat(units, "/")
			if compositor and (compositor .. "/"):sub(1, #ours + 1) == ours .. "/" then
				return nil
			end
			return units
		elseif not name:match("%.slice$") then
			return nil
		end
	end
	return nil
end

-- The focused game first (focusedGameFirst): the units that should have the larger CPU share now go
-- to a file, one a line, and drift-game-share makes it so. Through a file: two runs may overtake
-- each other, and each does what the file says last. It also outlives a reload or a crash of
-- Hyprland, so the next load knows what is still raised.
local want_file = drift.runtime .. "/drift-games-want"
local wanted = read(want_file) or ""

local function give_share(units)
	local text = table.concat(units or {}, "\n") .. (units and "\n" or "")
	if text == wanted then
		return
	end
	local f = io.open(want_file, "w")
	if not f then
		return
	end
	f:write(text)
	f:close()
	wanted = text
	hl.dispatch(hl.dsp.exec_cmd('"$HOME/.local/bin/drift-game-share"'))
end

-- What the start asks: now on a reload, once Hyprland is up at login. Not in `--verify-config`,
-- which has no monitor and would take the share from the running session's game.
local function at_start(f)
	if #(hl.get_monitors() or {}) > 0 then
		f()
	else
		hl.on("hyprland.start", f)
	end
end

if wanted ~= "" and not (M.enabled and s.focusedGameFirst == true) then
	at_start(function()
		give_share(nil) -- switched off while a game had it
	end)
end

if not M.enabled then
	return M
end

-- Switched on. Everything below calls the detection through M (M.is_game, M.is_launcher,
-- M.is_wine_helper, M.wine_menu) when a window opens, so your config can widen or narrow it by
-- replacing the function after require("drift"), e.g. a tool that runs under Steam but is no game:
--
--   local games = require("drift.games")
--   local is_game = games.is_game
--   games.is_game = function(w) if w.class == "steam_app_overlay" then return false end return is_game(w) end

local ws = require("drift.workspaces")

local function on(key)
	return s[key] ~= false
end

-- The monitor games and the Steam client go to: the chosen one (start of its description) while
-- it is connected, else the focused one.
local want = type(s.monitor) == "string" and s.monitor:gsub("^desc:", "") or ""

local function target_monitor()
	if want ~= "" then
		for _, m in ipairs(hl.get_monitors() or {}) do
			if m.description and m.description:sub(1, #want) == want then
				return m
			end
		end
	end
	return hl.get_active_monitor()
end

local function workspace(id)
	for _, w in ipairs(hl.get_workspaces() or {}) do
		if w.id == id then
			return w
		end
	end
end

local function in_use(id)
	local w = id and workspace(id)
	return w ~= nil and (tonumber(w.windows) or 0) > 0
end

-- A fresh workspace on the monitor: drift · Workspaces' first free id of its block, or without
-- a block the next free id above the highest one the monitor has.
local function fresh_id(mon)
	local id = ws.first_free(mon)
	if id then
		return id
	end
	local used, highest = {}, 0
	for _, w in ipairs(hl.get_workspaces() or {}) do
		if not w.special and w.id > 0 then
			used[w.id] = true
			if mon and w.monitor and w.monitor.id == mon.id and w.id > highest then
				highest = w.id
			end
		end
	end
	id = highest + 1
	while used[id] do
		id = id + 1
	end
	return id
end

local function addr(w)
	return "address:" .. w.address
end

local function fullscreen(w)
	hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set", window = addr(w) }))
end

local function windowed(w)
	hl.dispatch(hl.dsp.window.fullscreen({ action = "unset", window = addr(w) }))
end

-- Moves the window to workspace `id` silently (a later window of the game must not pull the view
-- over). A new workspace is made on the window's current monitor, whatever the rules say, so it
-- is moved to `mon` and focused.
local function place(w, id, new, mon)
	hl.dispatch(hl.dsp.window.move({ workspace = tostring(id), window = addr(w), follow = false }))
	if new then
		if mon then
			hl.dispatch(hl.dsp.workspace.move({ workspace = tostring(id), monitor = mon.name }))
		end
		hl.dispatch(hl.dsp.focus({ workspace = tostring(id) }))
	end
end

-- The workspace of another window `match` accepts, found rather than kept, so it survives a
-- config reload.
local function shared_workspace(w, match)
	for _, o in ipairs(hl.get_windows() or {}) do
		if o.address ~= w.address and o.workspace and not o.workspace.special and match(o) then
			return o.workspace.id
		end
	end
end

-- Each game on its own workspace (ownWorkspace).
if on("ownWorkspace") then
	local GAME_CLASS = [[^(steam_app_(\d+|default))$]]
	-- Untitled windows are left out: Wine's tray menus and systray helper. A game that maps
	-- untitled still gets its workspace and fullscreen from the handler below.
	hl.window_rule({
		match = { class = GAME_CLASS, title = [[negative:^(|Setup.*|.*InstallShield.*)$]] },
		monitor = want ~= "" and "desc:" .. want or nil,
		fullscreen = true,
		suppress_event = "fullscreen",
	})

	-- pid -> workspace id: a second window of the same game joins it, another game gets its own
	-- (Lutris games all have the class steam_app_default, so the process is the only key).
	local game_ws = {}

	local function launcher(w)
		windowed(w)
		-- Floating launcher windows are menus and popups (a tray menu opens at the pointer).
		if w.floating then
			return
		end
		local id = shared_workspace(w, function(o)
			return M.is_launcher(o) and not o.floating
		end)
		local mon = id == nil and target_monitor() or nil
		place(w, id or fresh_id(mon), id == nil, mon)
	end

	-- The fullscreen rule also caught Wine's helper window, and a workspace holds one fullscreen
	-- window: the game dropped to windowed. It gets it back.
	local function helper(w)
		windowed(w)
		for _, g in ipairs(w.workspace and hl.get_workspace_windows(w.workspace) or {}) do
			if g.address ~= w.address and M.is_game(g) then
				fullscreen(g)
			end
		end
	end

	local function game(w)
		local id = game_ws[w.pid]
		if in_use(id) then
			return place(w, id, false)
		end
		local mon = target_monitor()
		id = fresh_id(mon)
		game_ws[w.pid] = id
		place(w, id, true, mon)
		-- The rule alone doesn't always hold: games that size their own window (seen under
		-- PROTON_ENABLE_WAYLAND) end up floating. Again once the game has set up its window.
		fullscreen(w)
		local a = addr(w)
		hl.timer(function()
			local g = hl.get_window(a)
			if g and (g.fullscreen or 0) ~= 2 then
				hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set", window = a }))
			end
		end, { timeout = 5000, type = "oneshot" })
	end

	hl.on("window.open", function(w)
		if (w.class or "") == "xembedsniproxy" then
			return
		end
		if M.is_wine_helper(w) then
			return helper(w)
		end
		if M.is_launcher(w) then
			return launcher(w)
		end
		if M.is_game(w) then
			return game(w)
		end
	end)

	-- Forget a game's workspace once its last window is gone, so a new process with the same pid
	-- doesn't inherit it. Going back to the default is drift · Workspaces' (backToDefault).
	hl.on("window.close", function(w)
		local id = w and game_ws[w.pid]
		if not id then
			return
		end
		hl.timer(function()
			if game_ws[w.pid] == id and not in_use(id) then
				game_ws[w.pid] = nil
			end
		end, { timeout = 300, type = "oneshot" })
	end)
end

-- The Steam client on its own workspace (steamWorkspace): class steam, not the games
-- (steam_app_*). Its notification toasts are rules.lua's (bottom-right, no focus) and stay put.
if on("steamWorkspace") then
	local TOAST = [[^(notificationtoasts_\d+_desktop)$]]
	-- Mapped on the chosen monitor from the start: Steam opens a splash first, then the main window.
	if want ~= "" then
		hl.window_rule({ match = { class = [[^(steam)$]], title = "negative:" .. TOAST }, monitor = "desc:" .. want })
	end
	-- Everything but the main window floats: friends list, chat, settings, game properties.
	hl.window_rule({
		match = { class = [[^(steam)$]], title = [[negative:^(Steam|Steam Big Picture Mode|notificationtoasts_\d+_desktop)$]] },
		float = true,
	})

	local function client(w)
		return w and w.class == "steam" and not (w.title or ""):match("^notificationtoasts_%d+_desktop$")
	end

	hl.on("window.open", function(w)
		if not client(w) then
			return
		end
		local id = shared_workspace(w, client)
		local mon = id == nil and target_monitor() or nil
		place(w, id or fresh_id(mon), id == nil, mon)
	end)
end

-- While a game has the focus, its units get a larger CPU share (focusedGameFirst): what else runs
-- yields when the CPU is full, and nothing changes while it isn't.
if s.focusedGameFirst == true then
	-- Asked for, not taken from the event: when the last window of a workspace closes, window.active
	-- still brings that window (Hyprland 0.57), and there is no active one.
	local function look()
		local w = hl.get_active_window()
		give_share(w and M.is_game(w) and M.units(w.pid) or nil)
	end
	hl.on("window.active", look)
	hl.on("window.class", look) -- an X11 window may get its class after the focus
	at_start(look)
end

-- Tray icons of Wine apps (wineTray): xembedsniproxy (drift-xembedsniproxy.service) bridges Wine's XEmbed tray to the bar's
-- tray (SNI). It maps an empty 32x32 container window per icon, kept out of sight on
-- special:tray; a tray click moves it under the pointer to deliver the click, so it is never
-- focusable and invisible wherever it lands, and goes back afterwards.
if on("wineTray") then
	-- xembedsniproxy itself is drift-xembedsniproxy.service: `drift apply` starts it while
	-- this switch is on (parts/games/apply.py), and it waits for the tray and XWayland's socket.
	hl.window_rule({
		match = { class = [[^(xembedsniproxy)$]] },
		tag = "+drift-skip",
		float = true,
		workspace = "special:tray silent",
		no_initial_focus = true,
		no_focus = true,
		opacity = "0.0 override 0.0 override 0.0 override",
		no_shadow = true,
		decorate = false,
		border_size = 0,
		no_anim = true,
	})

	-- A tray click empties special:tray, which removes it; moving a container back makes it again
	-- and shows it over the monitor, where it takes every click. Nothing should show it.
	hl.on("workspace.special_active", function()
		for _, m in ipairs(hl.get_monitors() or {}) do
			local sp = m.active_special_workspace
			if sp and sp.name == "special:tray" then
				m:set_special_workspace(nil)
			end
		end
	end)

	local function menu_open()
		for _, w in ipairs(hl.get_windows() or {}) do
			if M.wine_menu(w) then
				return true
			end
		end
		return false
	end

	local function hide(w)
		hl.dispatch(hl.dsp.window.move({ window = addr(w), workspace = "special:tray", follow = false }))
	end

	-- Moving the container shows special:tray for a moment, which takes the focus from the menu
	-- the click just opened, and some menus close on that: wait while one is open.
	local function rehide(w)
		if not w or w.class ~= "xembedsniproxy" or (w.workspace and w.workspace.special) then
			return
		end
		hl.timer(function()
			if not menu_open() then
				hide(w)
			end
		end, { timeout = 500, type = "oneshot" })
	end
	hl.on("window.move_to_workspace", rehide)
	hl.on("window.update_rules", rehide)
	-- Some moves raise no event at all (a newly docked icon's container lands on the visible
	-- workspace and keeps it alive), so also every 2 s.
	hl.timer(function()
		if menu_open() then
			return
		end
		for _, w in ipairs(hl.get_windows() or {}) do
			if w.class == "xembedsniproxy" and not (w.workspace and w.workspace.special) then
				hide(w)
			end
		end
	end, { timeout = 2000, type = "repeat" })

	-- Wine closes its popup menus only on clicks it sees (on other X windows); a click on a
	-- Wayland window or the desktop left them open. Any click outside one closes it.
	local function close_menus()
		local c = hl.get_cursor_pos()
		if not c then
			return
		end
		for _, w in ipairs(hl.get_windows() or {}) do
			local x, y, wd, ht = M.wine_menu(w)
			if x and (c.x < x or c.x > x + wd or c.y < y or c.y > y + ht) then
				hl.dispatch(hl.dsp.window.close({ window = addr(w) }))
			end
		end
	end
	hl.bind("mouse:272", close_menus, { non_consuming = true, ignore_mods = true, description = "internal: close Wine menus on a click outside" })
	hl.bind("mouse:273", close_menus, { non_consuming = true, ignore_mods = true, description = "internal: close Wine menus on a click outside" })
end

return M
