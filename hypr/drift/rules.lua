-- Drift's layer and window rules. Yours go after require("drift") and win.

local drift = require("drift.core")

-- Drift's surfaces move themselves (Appear), every one on a layer named drift-<part> (a new
-- surface from `drift new surface` too); Hyprland's layer animation would run on top. A part's
-- other layers (the bar's screenshot selector and its frozen screen) are its part.json `layers`.
hl.layer_rule({ match = { namespace = "^drift-.*$" }, no_anim = true })
for _, namespace in ipairs(drift.parts().layers) do
	hl.layer_rule({ match = { namespace = "^" .. namespace:gsub("%.", "\\.") .. "$" }, no_anim = true })
end

hl.window_rule({ match = { class = [[^drift-settings$]] }, float = true, center = true })
-- Settings → Displays opens nwg-displays, which saves to monitors.lua. needs-exempt: a window's class
hl.window_rule({ match = { class = [[^nwg-displays$]] }, float = true, center = true })
-- Settings → Bluetooth → "More" opens Blueman. needs-exempt: a window's class
hl.window_rule({ match = { class = [[^blueman-manager$]] }, float = true, center = true })
-- A VPN's own sign-in window (drift-nm-agent runs the NetworkManager plugin's auth dialog: OpenConnect,
-- OpenVPN, PPTP) is a small GTK dialog; it would tile. Plain gtk_init, so the class is the program name:
-- nm-openconnect-auth-dialog (Wayland app id); XWayland capitalises it. Both spellings match.
hl.window_rule({ match = { class = [[^[Nn]m-[a-z0-9]+-auth-dialog$]] }, float = true, center = true })
-- Controller input doesn't count as activity: fullscreen games keep the screens on.
hl.window_rule({ match = { class = "^(steam_app_.*|.*\\.exe|gamescope)$" }, idle_inhibit = "fullscreen" })

-- The keyring's password prompt (gcr-prompter, a native Wayland window): unlocking the keyring, an SSH
-- key's passphrase (gcr-ssh-agent), GnuPG's pinentry-gnome3. Seen floating and centred as a dialog in
-- 0.56 already; the rule keeps it so. Graphical pinentries that draw their own window too.
hl.window_rule({ match = { class = [[^(gcr-prompter|[Pp]inentry(-qt|-gtk-2|-gtk)?|org\.gnupg\.pinentry-qt)$]] }, float = true, center = true })

-- File pickers (the portal's: GTK, GNOME, KDE) would tile and take half a monitor.
hl.window_rule({ match = { class = [[^(xdg-desktop-portal-(gtk|gnome|kde)|org\.freedesktop\.impl\.portal\.desktop\.kde)$]] }, float = true, center = true })
hl.window_rule({ match = { class = [[^(qalculate-gtk|org\.gnome\.Calculator|galculator)$]] }, float = true })

-- The two rules below place floating windows in a corner. They come after Settings → Windows →
-- "Centre floating windows" (hypr-settings.lua, loaded by look.lua) and so win over it.
-- Picture-in-picture (Firefox, Chromium, Brave): a small video that stays in the bottom right corner
-- (24 px off the edges) on every workspace. `move` sees the size the window asked for, not the one
-- `size` gives it: hence the numbers. Hyprland knows no picture-in-picture hint (no xdg tag, no
-- class of its own: Firefox's is "firefox", Chromium's the browser's), so the title is all there
-- is: the browsers' own words for it in the common languages, any case, with a space or a
-- hyphen. Another title: a rule of yours on Settings → Window Rules.
local PIP = {
	"picture in picture", "picture-in-picture", -- English, and most browsers' own in other languages
	"bild im bild", "bild i bild", "bilde i bilde", "billede i billede", "beeld in beeld", "kuva kuvassa",
	"image dans l'image", "incrustation vidéo", "imagen en imagen", "imagem em imagem", "immagine nell'immagine",
	"obraz w obrazie", "obraz v obraze", "kép a képben", "slika u slici", "imagine în imagine",
	"картинка в картинке", "картина в картине", "зображення в зображенні", "εικόνα σε εικόνα",
	"resim içinde resim", "pencere içinde pencere", "תמונה בתוך תמונה", "صورة داخل صورة",
	"ピクチャー イン ピクチャー", "ピクチャーインピクチャー", "画中画", "子母畫面", "화면 속 화면",
}
local function pip_pattern()
	local alts = {}
	for _, words in ipairs(PIP) do
		local rx = {}
		-- Each Latin letter either case, a space also a hyphen; anything else as it is (escaped).
		for ch in words:gmatch("[\1-\127\194-\244][\128-\191]*") do
			if ch:match("^%a$") then
				rx[#rx + 1] = "[" .. ch:upper() .. ch:lower() .. "]"
			elseif ch == " " or ch == "-" then
				rx[#rx + 1] = "[- ]"
			elseif ch:match("^[%p]$") then
				rx[#rx + 1] = "\\" .. ch
			else
				rx[#rx + 1] = ch
			end
		end
		alts[#alts + 1] = table.concat(rx)
	end
	return "^(" .. table.concat(alts, "|") .. ")$"
end
hl.window_rule({
	match = { title = pip_pattern() },
	float = true,
	pin = true,
	keep_aspect_ratio = true,
	size = "640 360",
	move = "monitor_w-664 monitor_h-384",
})
-- Steam's notification toasts must not take the keyboard from a game.
hl.window_rule({ match = { class = [[^steam$]], title = [[^notificationtoasts.*]] }, float = true, no_initial_focus = true,
	move = "monitor_w-window_w-24 monitor_h-window_h-24" })

-- The rules added on Settings → Window Rules (driftRules in ~/.config/drift/settings.json): `drift
-- apply` writes them to ~/.config/drift/rules-settings.lua (parts/rules/apply.py), a list of
-- hl.window_rule tables. drift.lua calls yours() after workspaces.lua, so a workspace name from the
-- Workspaces page is its id there (Hyprland's `name:` otherwise). Only the fields below are passed on.
local M = {}
local EFFECTS = { float = "boolean", tile = "boolean", center = "boolean", pin = "boolean", opaque = "boolean",
	size = "string", monitor = "string", workspace = "string" }

function M.yours()
	local file = drift.config .. "/drift/rules-settings.lua"
	if not drift.exists(file) then
		return
	end
	-- Absolute: Hyprland watches it and reloads when `drift apply` changes it.
	local list = drift.loaded(file, pcall(require, file))
	local ws = package.loaded["drift.workspaces"]
	for _, r in ipairs(type(list) == "table" and list or {}) do
		local m = type(r) == "table" and r.match
		if type(m) == "table" and type(m.class) == "string" then
			local rule = { match = { class = m.class, title = type(m.title) == "string" and m.title or nil } }
			for k, kind in pairs(EFFECTS) do
				if type(r[k]) == kind then
					rule[k] = r[k]
				end
			end
			local name = rule.workspace and rule.workspace:match("^name:(.+)$")
			local id = name and type(ws) == "table" and ws.id and ws.id(name)
			if id then
				rule.workspace = tostring(id)
			end
			hl.window_rule(rule)
		end
	end
end

return M
