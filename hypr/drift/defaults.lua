-- generated from parts/hypr/defaults.js, do not edit: `python3 parts/hypr/apply.py` writes it again.
-- What hypr/drift/look.lua lays down before ~/.config/drift/hypr-settings.lua, so a missing or broken
-- file leaves Drift's defaults (not Hyprland's) and the basic window keys on. tests/unit/test_hypr.py
-- holds it equal to defaults.js.

return {
	config = {
		general = {
			gaps_in = 12,
			gaps_out = 12,
			border_size = 0,
			layout = "dwindle",
		},
		decoration = {
			rounding = 14,
			blur = {
				enabled = true,
				passes = 2,
			},
		},
		animations = {
			enabled = true,
		},
		misc = {
			key_press_enables_dpms = true,
			mouse_move_enables_dpms = true,
		},
		group = {
			groupbar = {
				gradients = true,
				height = 22,
				font_size = 11,
				indicator_height = 2,
				rounding = 8,
				gradient_rounding = 8,
			},
		},
	},
	basic_keys = true,
	more_keys = true,
	center_floating = true,
	workspace_switch = "drift",
	window_spring = {
		move = {
			stiffness = 4409,
			dampening = 133,
		},
		out = {
			stiffness = 7838,
			dampening = 178,
		},
	},
}
