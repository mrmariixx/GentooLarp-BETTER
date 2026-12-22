-- What game mode changes in Hyprland: nothing between the game and the screen. The shell runs
-- this when game mode goes on; gentoolarp-shell.lua runs it again after a reload of the config.
hl.config({
	animations = { enabled = false },
	decoration = {
		rounding = 0,
		active_opacity = 1.0,
		inactive_opacity = 1.0,
		blur = { enabled = false },
		shadow = { enabled = false },
	},
	general = { gaps_in = 0, gaps_out = 0 },
	-- the wallpaper may be off: black then, not the logo
	misc = { disable_hyprland_logo = true, disable_splash_rendering = true, background_color = "rgb(000000)" },
})
