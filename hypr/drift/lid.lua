-- Closing and opening a laptop's lid. What closing does is one of Screen & Sleep's two lid settings
-- (~/.config/drift/lid-settings.lua, written by `drift apply`): `lidClosed` while another screen
-- is on, `lidUndocked` when the internal one is the only one (a laptop in a bag).
--   suspend    with another screen: nothing here (logind ignores the lid while docked); without:
--              `systemctl suspend` (logind's own handling when both settings are suspend); when it
--              is refused (a sleep inhibitor), the session locks and the screen goes dark instead
--   hibernate  `systemctl hibernate`, docked or not, refused the same way
--   nothing    nothing: the internal screen stays on
--   screenOff  the internal screen (eDP, LVDS, DSI) off, back on when the lid opens (lidClosed only)
--   lock       the same, and the session locks
-- Unless both are suspend, drift-lid.service holds logind's handle-lid-switch inhibitor, so
-- logind never suspends on the lid (not even when external screens drop off while dark).
--
-- Turning the internal screen off moves its workspaces to the others; opening restores the mode,
-- position and scale it had. That state survives a config reload with the lid closed in
-- $XDG_RUNTIME_DIR/drift-lid.lua; without it the screen comes back with Hyprland's preferred mode.
-- Without another screen the internal one stays enabled and only goes dark (DPMS): Hyprland with no
-- output at all has nowhere to put the workspaces, the lock screen or a screen plugged in later.
--
-- While the lid is closed, a screen that comes or goes asks again: docked, the internal
-- screen goes off as `lidClosed` says; the last external one unplugged turns the internal one back on
-- and does what `lidUndocked` says. A screen that was dark when it dropped off is not unplugged (a
-- dock's MST monitors drop off when they go dark), and a removal waits 3 s for a dock that only
-- blinked.
--
-- With display profiles (displays.lua) the lid takes the same way as a monitor that comes:
-- opening, and the last external screen going while the lid is closed, turn the internal screen on
-- as it was and then ask drift-displays to apply the profile of the screens there are now.

local drift = require("drift.core")
local displays = require("drift.displays")

local settings = drift.config .. "/drift/lid-settings.lua"
local docked, undocked = "suspend", "suspend"
local usable = false
if drift.exists(settings) then
	-- Absolute: Hyprland watches it and reloads when `drift apply` changes it.
	local s = drift.loaded(settings, pcall(require, settings))
	-- Hyprland's require hands back an empty table for a file with an error in it.
	if type(s) == "table" and (s.lidClosed or s.lidUndocked) then
		usable = true
		docked = s.lidClosed or docked
		-- A file from before lidUndocked (Hyprland reloaded this before `drift migrate` and `drift
		-- apply` ran): what the migration will make of lidClosed, never a suspend it did not do.
		local before = { screenOff = "lock", lock = "lock", nothing = "nothing" }
		undocked = s.lidUndocked or before[docked] or undocked
	end
end
-- drift-lid holds logind's lid switch while lid-inhibit is there: without settings to go by the lid
-- would do nothing at all, so it locks.
if not usable and drift.exists(drift.config .. "/drift/lid-inhibit") then
	docked, undocked = "lock", "lock"
end

local saved_file = drift.runtime .. "/drift-lid.lua"

local function internal(name)
	return name:find("^eDP") or name:find("^LVDS") or name:find("^DSI")
end

-- The firmware's word on the lid, where it has one: a closed lid is not
-- remembered past a crash or a new login when it was opened meanwhile.
local function lid_closed()
	for _, d in ipairs({ "LID0", "LID", "LID1", "LID2" }) do
		local f = io.open("/proc/acpi/button/lid/" .. d .. "/state", "r")
		if f then
			local s = f:read("a") or ""
			f:close()
			return s:find("closed") ~= nil
		end
	end
	return nil
end

-- What closing turned off or darkened: { output, mode, position, scale } (disabled) or
-- { output, dpms = true } (dark). nil when there is no file.
local function read_saved()
	local f = loadfile(saved_file)
	local ok, t = pcall(f or function() end)
	return (ok and type(t) == "table") and t or nil
end

-- Closed, as the firmware says, or (without an ACPI lid) as the binds last saw it.
local shut = read_saved() ~= nil
local function closed_now()
	local c = lid_closed()
	if c == nil then
		return shut
	end
	return c
end

-- hypridle's way back from screens off and from sleep (DPMS_ON in parts/idle/apply.py): every
-- screen on, except the internal one a closed lid turned dark (the lid's opening turns it on).
-- Defined whatever the lid settings, so the call always finds it.
function drift.screens_on()
	local dark = {}
	if closed_now() then
		for _, m in ipairs(read_saved() or {}) do
			dark[m.output] = true
		end
	end
	for _, m in ipairs(hl.get_monitors() or {}) do
		if not dark[m.name] then
			hl.dispatch(hl.dsp.dpms({ action = "enable", monitor = m.name }))
		end
	end
end

-- Both suspend: logind's own handling, no inhibitor. Both nothing: nothing to do. Neither binds here.
if docked == undocked and (docked == "suspend" or docked == "nothing") then
	return
end

local function write_saved(list)
	local f = io.open(saved_file, "w")
	if not f then
		return
	end
	f:write("return {\n")
	for _, m in ipairs(list) do
		if m.dpms then
			f:write(string.format("\t{ output = %q, dpms = true },\n", m.output))
		else
			f:write(string.format("\t{ output = %q, mode = %q, position = %q, scale = %s },\n", m.output, m.mode, m.position, m.scale))
		end
	end
	f:write("}\n")
	f:close()
end

-- The entry for `output` in a saved list replaced by `entry` (or only looked up, without one).
local function entry_of(list, output, entry)
	for i, m in ipairs(list) do
		if m.output == output then
			if entry then
				list[i] = entry
			end
			return m
		end
	end
	if entry then
		list[#list + 1] = entry
	end
end

-- Another screen Hyprland shows things on (an external one, also while it is dark).
local function others()
	for _, m in ipairs(hl.get_monitors() or {}) do
		if not internal(m.name) then
			return true
		end
	end
	return false
end

-- drift-lock (bin/): locks with Screen & Sleep's hypridle stopped too.
local LOCK = "$HOME/.local/bin/drift-lock"

local function lock()
	hl.dispatch(hl.dsp.exec_cmd(LOCK))
end

-- Suspend; refused (a sleep inhibitor, polkit), the session locks and the screen goes dark instead,
-- and a notification says why (as the power menu does), so the laptop never runs open in a bag.
local function sleep_cmd(verb)
	return [[out=$(systemctl ]] .. verb .. [[ 2>&1) || { "$HOME/.local/bin/drift-lock"; ]]
		.. [[hyprctl dispatch 'hl.dsp.dpms({ action = "disable" })'; ]]
		.. [[notify-send -a Drift -i system-suspend "Could not ]] .. verb .. [[" "The lid is closed: locked and the screen turned off instead. $out"; }]]
end

-- On: as it was saved (or Hyprland's preferred mode for the internal outputs the kernel knows),
-- saying outright that it is not disabled and mirrors nothing: hl.monitor merges into the rule
-- closing left for the same output (Hyprland 0.56.2, hlMonitor), which says disabled.
local function turn_on(list)
	local any = false
	for _, m in ipairs(list) do
		if not m.dpms then
			any = true
			hl.monitor({ output = m.output, mode = m.mode, position = m.position, scale = m.scale, disabled = false, mirror = "" })
		end
	end
	if any then
		return
	end
	for card = 0, 3 do
		for _, name in ipairs({ "eDP-1", "eDP-2", "LVDS-1", "DSI-1" }) do
			if drift.exists("/sys/class/drm/card" .. card .. "-" .. name .. "/status") then
				hl.monitor({ output = name, mode = "preferred", position = "auto", scale = "auto", disabled = false, mirror = "" })
			end
		end
	end
end

-- What the closed lid does with the screens there are now. `saved`: what it did so far ({} when
-- the lid just closed: `fresh`). Run again it does only what is not done yet.
local function act(saved, fresh)
	local inside, outside = {}, false
	for _, m in ipairs(hl.get_monitors() or {}) do
		if internal(m.name) then
			inside[#inside + 1] = m
		else
			outside = true
		end
	end
	if not outside and #inside == 0 then
		-- No screen left on (the last external one went while the internal one was off): the
		-- internal one comes back, and when Hyprland has added it this runs again for it.
		turn_on(saved)
		if displays.soon then
			displays.soon(500)
		end
		local kept = {}
		for _, m in ipairs(saved) do
			if m.dpms then
				kept[#kept + 1] = m
			end
		end
		write_saved(kept)
		return
	end
	local mode = outside and docked or undocked
	-- Nothing to do: "nothing", and "suspend" while docked (logind leaves a docked lid alone).
	if mode == "nothing" or (outside and mode == "suspend") then
		-- Nothing to restore on open (an empty list, not a lost one).
		if fresh then
			write_saved(saved)
		end
		return
	end
	-- Hibernating with another screen on: once, when the lid closes, as nothing else would stop it.
	if outside and mode == "hibernate" then
		if fresh then
			write_saved(saved)
			hl.dispatch(hl.dsp.exec_cmd(sleep_cmd("hibernate")))
		end
		return
	end
	if outside then
		for _, m in ipairs(inside) do
			-- Darkened while it was the only screen: lit first, as Hyprland keeps a monitor's DPMS
			-- state through disabling, and it would come back dark when the lid opens.
			local was = entry_of(saved, m.name)
			if was and was.dpms then
				hl.dispatch(hl.dsp.dpms({ action = "enable", monitor = m.name }))
			end
			entry_of(saved, m.name, {
				output = m.name,
				mode = string.format("%dx%d@%.3f", m.width, m.height, m.refresh_rate),
				position = string.format("%dx%d", m.x, m.y),
				scale = m.scale,
			})
			hl.monitor({ output = m.name, disabled = true })
		end
		-- None turned off (already off when the lid closed): open falls back to the preferred mode.
		if #saved > 0 then
			write_saved(saved)
		end
		if mode == "lock" and (fresh or #inside > 0) then
			lock()
		end
		return
	end
	-- The only screen: dark, but still there (and on again when the lid opens, also after a suspend).
	local now = {}
	for _, m in ipairs(inside) do
		if not entry_of(saved, m.name) then
			entry_of(saved, m.name, { output = m.name, dpms = true })
			now[#now + 1] = m
		end
	end
	if #now == 0 then
		return
	end
	write_saved(saved)
	if mode == "suspend" or mode == "hibernate" then
		hl.dispatch(hl.dsp.exec_cmd(sleep_cmd(mode)))
		return
	end
	for _, m in ipairs(now) do
		hl.dispatch(hl.dsp.dpms({ action = "disable", monitor = m.name }))
	end
	if mode == "lock" then
		lock()
	end
end

local function close()
	shut = true
	act({}, true)
end

local function open()
	shut = false
	local list = read_saved()
	os.remove(saved_file)
	-- The profile of the screens there are now, after the internal one is back.
	if displays.soon then
		displays.soon(500)
	end
	if not list then
		-- Lost (or closed before Drift ran): the internal outputs the kernel knows, preferred mode.
		return turn_on({})
	end
	for _, m in ipairs(list) do
		if m.dpms then
			hl.dispatch(hl.dsp.dpms({ action = "enable", monitor = m.output }))
		end
	end
	local off = {}
	for _, m in ipairs(list) do
		if not m.dpms then
			off[#off + 1] = m
		end
	end
	if #off > 0 then
		turn_on(off)
	end
end

-- locked: also while the session is locked (closing the lid often goes with locking).
drift.section("Laptop")
hl.bind("switch:on:Lid Switch", close, { locked = true, description = "Lid closed: internal screen off" })
hl.bind("switch:off:Lid Switch", open, { locked = true, description = "Lid opened: internal screen on" })

local function again()
	if closed_now() then
		act(read_saved() or {}, false)
	end
end
hl.on("monitor.added", again)
hl.on("monitor.removed", function(m)
	if not closed_now() or (m and (internal(m.name or "") or m.dpms_status == false)) then
		return
	end
	hl.timer(again, { timeout = 3000, type = "oneshot" })
end)

-- Config reloaded with the lid closed: monitors.lua turned the internal screen on again.
local saved = read_saved()
local closed = lid_closed()
if closed == false and saved then
	os.remove(saved_file)
	shut = false
elseif saved and closed ~= false and others() then
	for _, m in ipairs(saved) do
		if not m.dpms then
			hl.monitor({ output = m.output, disabled = true })
		end
	end
end
