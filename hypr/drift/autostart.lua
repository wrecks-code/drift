-- What starts with the session and what stops with it.

local drift = require("drift.core")

hl.on("hyprland.start", function()
	-- The session's user services (bin/drift-session): its environment and drift-session.target, which
	-- brings up graphical-session.target and every Drift unit. Without drift-session the same, bare.
	hl.exec_cmd(
		[[sh -c '"$HOME/.local/bin/drift-session" || { dbus-update-activation-environment --systemd --all; systemctl --user start drift-session.target; }']]
	)
	-- playerctld (the media keys follow the player used last) is drift-playerctld.service.
	-- The apps in ~/.config/drift/autostart (Settings → Autostart).
	if drift.exists(drift.home .. "/.local/bin/drift-autostart") then
		hl.exec_cmd("$HOME/.local/bin/drift-autostart run")
	end
end)

-- Autostart apps whose entry says `screen <class> on <monitor>` (Settings → Autostart: a monitor's
-- description, or its start, as Hyprland's `desc:` takes it) or, in older lists, `place <class> on
-- <workspace>`: the first window of that class goes to a free workspace of its own on that monitor
-- (its block's first free id, drift · Workspaces; a monitor without a block gets the lowest id no
-- workspace has), or to that workspace, silently (no focus change), once, and only in the
-- first PLACE_SECONDS after the login. Several apps on one screen each get their own workspace: the
-- one placed first has a window on its workspace by the time the next one opens. A screen that is
-- not connected: the window stays where it opens (drift-autostart waits up to 60 s for it). Later the first window of a class is one you started by hand
-- and it opens where you are: a terminal started hours later from Landing landed out of sight on the
-- autostart workspace.
--
-- Not `[workspace N silent]` on the command: Chromium and Electron hand their window to another
-- process, and Hyprland loses the match by pid. Not a window rule with `workspace`: that catches every
-- later window and popup of the class too.
--
-- Survives `hyprctl reload` (a fresh Lua state, no second hyprland.start): the login's time is a file
-- per Hyprland instance in $XDG_RUNTIME_DIR, written only when it is missing; and only a window that
-- is the only one of its class right now (a fresh start) is moved. Popups and later windows open next
-- to a running main window and stay where they open. Nothing here runs until an entry that is on asks
-- for it.
local PLACE_SECONDS = 180

-- A workspace of drift · Workspaces by name: workspaces.lua's own ids (ws.id). Looked up when the
-- window opens: workspaces.lua loads after this file, so that its start handler runs after the one
-- above. An id stays an id.
local function workspace_id(target)
	if target:match("^%d+$") then
		return target
	end
	local id = require("drift.workspaces").id(target)
	return id and tostring(id)
end

local place = {}
local list = io.open(drift.config .. "/drift/autostart", "r")
if list then
	for line in list:lines() do
		local state, waits = line:match("^%s*(%a+)%s*|[^|]*|([^|]*)|")
		if state == "on" then
			for item in waits:gmatch("[^,]+") do
				local class, target = item:match("^%s*place%s+(%S+)%s+on%s+(.-)%s*$")
				if target then
					place[class] = { workspace = target }
				end
				class, target = item:match("^%s*screen%s+(%S+)%s+on%s+(%S.-)%s*$")
				if target then
					place[class] = { screen = target }
				end
			end
		end
	end
	list:close()
end

-- When this Hyprland started (seconds), from the stamp; written now if there is none yet.
local stamp = drift.runtime .. "/drift-autostart-" .. (os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or "hyprland")
local function login_time()
	local f = io.open(stamp, "r")
	if f then
		local t = tonumber(f:read("*l"))
		f:close()
		if t then
			return t
		end
	end
	local now = os.time()
	f = io.open(stamp, "w")
	if f then
		f:write(now, "\n")
		f:close()
	end
	return now
end

-- The connected monitor whose description starts with `desc`, else the one of that connector name.
local function monitor_of(desc)
	for _, m in ipairs(hl.get_monitors() or {}) do
		if m.description and m.description ~= "" and m.description:sub(1, #desc) == desc then
			return m
		end
	end
	for _, m in ipairs(hl.get_monitors() or {}) do
		if m.name == desc then
			return m
		end
	end
end

-- A workspace of its own on the monitor: its block's first free id, else the lowest id no
-- workspace has.
local function free_on(mon)
	local id = require("drift.workspaces").first_free(mon)
	if id then
		return id
	end
	local used = {}
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		used[ws.id] = true
	end
	id = 1
	while used[id] do
		id = id + 1
	end
	return id
end

if next(place) then
	login_time()
	hl.on("window.open", function(win)
		local to = win and place[win.class]
		if not to or os.time() - login_time() > PLACE_SECONDS or #hl.get_windows({ class = win.class }) > 1 then
			return
		end
		if to.workspace then
			local id = workspace_id(to.workspace)
			if id then
				hl.dispatch(hl.dsp.window.move({ window = win, workspace = id, follow = false }))
			end
			return
		end
		local mon = monitor_of(to.screen)
		if mon then
			-- A new workspace is made on the window's monitor whatever the rules say (games.lua):
			-- then it is moved to the screen; the screen keeps showing what it shows.
			local id = tostring(free_on(mon))
			hl.dispatch(hl.dsp.window.move({ window = win, workspace = id, follow = false }))
			hl.dispatch(hl.dsp.workspace.move({ workspace = id, monitor = mon.name }))
		end
	end)
end

-- Logging out: `drift-session stop` stops graphical-session.target, which drift-session.target
-- brought up (and with it every Drift unit), and takes this session's variables out of the user
-- manager. With logind's KillUserProcesses=no the user manager outlives the session, the target
-- would stay active, and the next GNOME login on this seat aborts ("A graphical session is already
-- running!") and drops back to the login screen. Without drift-session at least the stop.
hl.on("hyprland.shutdown", function()
	hl.exec_cmd(
		[[sh -c '"$HOME/.local/bin/drift-session" stop || systemctl --user --no-block stop graphical-session.target']]
	)
end)

-- For pickup.lua.
return { login_time = login_time, free_on = free_on }
