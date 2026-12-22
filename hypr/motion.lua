-- How windows move. gentoolarp-shell.lua and the setup wizard use it as
--   dofile(".../hypr/motion.lua")("springy")
return function(name)
	if name == "springy" then
		hl.curve("larpSpring", { type = "spring", mass = 1, stiffness = 140, damping = 16 })
		hl.animation({ leaf = "windows", enabled = true, speed = 6, spring = "larpSpring", style = "popin 85%" })
		hl.animation({ leaf = "windowsMove", enabled = true, speed = 6, spring = "larpSpring" })
		hl.animation({ leaf = "workspaces", enabled = true, speed = 8, spring = "larpSpring", style = "slide" })
	elseif name == "calm" then
		hl.curve("larpCalm", { type = "bezier", points = { { 0.33, 1 }, { 0.68, 1 } } })
		hl.animation({ leaf = "windows", enabled = true, speed = 2.4, bezier = "larpCalm", style = "popin 94%" })
		hl.animation({ leaf = "windowsMove", enabled = true, speed = 2.4, bezier = "larpCalm" })
		hl.animation({ leaf = "workspaces", enabled = true, speed = 2.6, bezier = "larpCalm", style = "slide" })
	end
end
