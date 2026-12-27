-- The environment apps started from Hyprland get. greetd starts Hyprland outside systemd, so
-- environment.d never reaches them; hl.env does. hl.env changes Hyprland's own environment, which
-- outlives a reload. So a variable is set when it is empty or still holds what Drift set last
-- (remembered per Hyprland instance in $XDG_RUNTIME_DIR): a new terminal in Settings → Default apps
-- takes effect with the next reload, and your own hl.env after require("drift") wins (so does a
-- variable the session was started with; `drift doctor` names a file in ~/.config/environment.d that
-- sets one of these).

local drift = require("drift.core")

local NAMES = { "ELECTRON_OZONE_PLATFORM_HINT", "QT_QPA_PLATFORMTHEME", "TERMINAL", "SSH_AUTH_SOCK" }
local file = drift.runtime .. "/drift-env-" .. (os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or "hyprland")

-- name -> the value Drift set at an earlier load of this Hyprland.
local last = {}
local f = io.open(file, "r")
if f then
	for line in f:lines() do
		local name, value = line:match("^([%w_]+)=(.*)$")
		if name then
			last[name] = value
		end
	end
	f:close()
end

-- name -> the value of Drift's in the environment after this load.
local now = {}
local function set(name, value)
	local current = os.getenv(name) or ""
	local ours = current ~= "" and current == last[name]
	if value and value ~= "" and (current == "" or ours) then
		hl.env(name, value)
		now[name] = value
	elseif ours then
		now[name] = current -- nothing to set now; what is there is still Drift's
	end
end

local function on_path(program)
	for dir in (os.getenv("PATH") or ""):gmatch("[^:]+") do
		if drift.exists(dir .. "/" .. program) then
			return true
		end
	end
	return false
end

-- Electron apps use Wayland instead of XWayland when they can.
set("ELECTRON_OZONE_PLATFORM_HINT", "auto")

-- Qt apps take the colours Drift writes for qt6ct, but only where qt6ct is there to read them.
set("QT_QPA_PLATFORMTHEME", on_path("qt6ct") and "qt6ct" or nil)

-- Tools that read $TERMINAL follow the terminal chosen in Settings → Default apps.
local terminal = nil
local tool = drift.home .. "/.local/bin/drift-default-apps"
if drift.exists(tool) then
	local p = io.popen("'" .. tool .. "' terminal-command 2>/dev/null")
	if p then
		terminal = (p:read("*l") or ""):match("^%s*(.-)%s*$")
		p:close()
	end
end
set("TERMINAL", terminal)

-- ssh and git find the SSH agent that already runs for the session: the keyring's
-- (gcr-ssh-agent, whose passphrase prompt is gcr-prompter), else OpenSSH's or GnuPG's systemd socket,
-- the first that listens. Never a second agent; one set before Hyprland started (systemd's
-- environment, your own) stays. `drift doctor` says which agent answers.
local function agent()
	local run = os.getenv("XDG_RUNTIME_DIR")
	if not run or run == "" then
		return nil
	end
	local candidates = { run .. "/gcr/ssh", run .. "/openssh_agent", run .. "/gnupg/S.gpg-agent.ssh" }
	local p = io.popen("for s in '" .. table.concat(candidates, "' '") .. "'; do [ -S \"$s\" ] && { echo \"$s\"; break; }; done")
	if not p then
		return nil
	end
	local found = p:read("*l")
	p:close()
	return found
end
set("SSH_AUTH_SOCK", agent())

f = io.open(file, "w")
if f then
	for _, name in ipairs(NAMES) do
		if now[name] then
			f:write(name, "=", now[name], "\n")
		end
	end
	f:close()
end
