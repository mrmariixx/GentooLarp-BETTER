-- Everything the shell needs from Hyprland: autostart, blur and shortcuts.
-- Load it from hyprland.lua with
--
--   dofile(os.getenv("HOME") .. "/.config/quickshell/hypr/gentoolarp-shell.lua")
--
-- What is on and which keys it uses comes from the setup wizard (setup.qml), which
-- writes ~/.config/hypr/gentoolarp-setup.lua. Without that file the defaults below apply.
-- Single shortcuts are also easily moved in logo > Settings > Keyboard & mouse > Keybinds.

local home = os.getenv("HOME")
local shell = debug.getinfo(1, "S").source:match("^@(.*)/hypr/[^/]*$") or (home .. "/.config/quickshell")
local config = (os.getenv("XDG_CONFIG_HOME") or (home .. "/.config")) .. "/hypr"
local function q(path) return "'" .. path:gsub("'", "'\\''") .. "'" end
-- The bar's allocator gives freed memory back to the system: about 80 MB less.
-- ShellConfig.appEnv and theme-picker/themes.py keep the setting away from other programs.
local bar = [[exec env "MALLOC_CONF=${MALLOC_CONF:-narenas:2,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0}" qs -p ]]
local function ipc(call) return hl.dsp.exec_cmd("qs -p " .. q(shell .. "/shell.qml") .. " ipc call " .. call) end
local function script(name) return hl.dsp.exec_cmd(q(shell .. "/scripts/" .. name:match("^%S+")) .. name:match("^%S+(.*)$")) end

local found, setup = pcall(dofile, config .. "/gentoolarp-setup.lua")
local configured = found and type(setup) == "table"
if not configured then setup = {} end
local function section(name) return type(setup[name]) == "table" and setup[name] or {} end
local keys, start, canvas = section("keys"), section("autostart"), section("canvas")
local mod = setup.mod == "ALT" and "ALT" or "SUPER"
-- what hyprland.lua already does by itself, so it isn't done twice
local own = section("own")

---- autostart ----

hl.on("hyprland.start", function()
	-- first sound, where systemd doesn't start it: the bar looks for it once
	-- password prompts; turn off if you run another polkit agent. The bar has them, which saves a process
	local polkit = start.polkit ~= false and not own.polkit
	hl.exec_cmd(q(shell .. "/scripts/audio") .. (own.bar and "" or "; " .. (polkit and "export GENTOOLARP_POLKIT=1; " or "") .. bar .. q(shell .. "/shell.qml")))
	if polkit and own.bar then hl.exec_cmd("MALLOC_CONF=narenas:1,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0 qs -p " .. q(shell .. "/polkit.qml")) end
	-- clipboard history
	if start.clipboard ~= false and not own.clipboard then
		hl.exec_cmd("wl-paste --type text --watch cliphist store")
		hl.exec_cmd("wl-paste --type image --watch cliphist store")
	end
	-- logged in without a password (scripts/autologin): locked whatever the settings say, or logged out
	local mark = "/run/gentoolarp-shell-login/lock"
	local f = io.open(mark, "r")
	if f then
		f:close()
		-- the mark stays until a password was given: scripts/session logs out if Hyprland crashes before
		hl.exec_cmd("if " .. q(shell .. "/scripts/lock") .. "; then rm -f " .. mark .. "; else hyprctl dispatch 'hl.dsp.exit()'; fi")
	elseif start.lock and not own.lock then hl.exec_cmd(q(shell .. "/scripts/lock")) end
end)

---- look ----

-- frosted glass behind the bar and the password prompt
hl.layer_rule({ match = { namespace = "quickshell" }, blur = true, ignore_alpha = 0.1 })
hl.layer_rule({ match = { namespace = "^quickshell-polkit$" }, blur = true, ignore_alpha = 0.05 })
-- these animate themselves
hl.layer_rule({ match = { namespace = "shotfreeze" }, no_anim = true })
hl.layer_rule({ match = { namespace = "wallfade" }, no_anim = true })
hl.layer_rule({ match = { namespace = "gentoolarp-papers" }, no_anim = true })
hl.layer_rule({ match = { namespace = "^gentoolarp-setup$" }, no_anim = true })
-- terminals are clear glass: only the wallpaper shows through, not the windows behind
hl.window_rule({ match = { class = "^(foot|kitty|Alacritty|com.mitchellh.ghostty|gentoolarp-setup-demo)$" }, xray = true })
-- lets scripts/lock replace a lock screen that died
hl.config({ misc = { allow_session_lock_restore = true } })
-- the lock screen is glass over the desktop (scripts/lock sees to it that nothing can be read through it)
hl.config({ misc = { session_lock_xray = true, session_lock_blur = true } })
-- screens turned off after a while (Settings > Shell) always come back on, bar or no bar
hl.config({ misc = { key_press_enables_dpms = true, mouse_move_enables_dpms = true } })

-- Window borders in the theme's colours; theme-picker/themes.py calls this after a switch
if setup.borders then
	function larp_borders()
		local f = io.open(shell .. "/colors.json", "r")
		if not f then return end
		local text = f:read("*a")
		f:close()
		local function colour(name, fallback) return text:match('"' .. name .. '"%s*:%s*"(rgba%(%x+%))"') or fallback end
		hl.config({ general = { col = {
			active_border = colour("hyprBorderActive", "rgba(ffffffcc)"),
			inactive_border = colour("hyprBorderInactive", "rgba(595959aa)"),
		} } })
	end
	larp_borders()
elseif type(setup.borderColor) == "string" and setup.borderColor:match("^%x%x%x%x%x%x$") then
	hl.config({ general = { col = { active_border = "rgba(" .. setup.borderColor .. "ff)", inactive_border = "rgba(595959aa)" } } })
end

if setup.motion then dofile(shell .. "/hypr/motion.lua")(setup.motion) end

for _, m in ipairs(section("monitors")) do hl.monitor(m) end
-- Before the wizard has been through: Hyprland's example config draws a small sharp screen at 150 or
-- 200%. Up to 1440p (1600 on a 16:10 one) it starts at 100% instead, from the first picture on.
if not configured then
	local f = io.open(config .. "/hyprland.lua", "r")
	local text = f and f:read("*a"):gsub("%-%-[^\n]*", "") or ""
	if f then f:close() end
	local _, rules = text:gsub("hl%.monitor%s*%(", "")
	if rules == 1 and text:match('hl%.monitor%s*%(%s*{[^}]*output%s*=%s*""[^}]*scale%s*=%s*"auto"') then
		local drm = (os.getenv("SHELL_SYSFS") or "/sys") .. "/class/drm"
		local list = io.popen("cd " .. q(drm) .. " 2>/dev/null && grep -lx connected card*-*/status 2>/dev/null")
		for line in list and list:lines() or {} do
			local connector = line:match("^(.*)/status$")
			local modes = connector and io.open(drm .. "/" .. connector .. "/modes", "r")
			if modes then
				local w, h = (modes:read("*l") or ""):match("^(%d+)x(%d+)")
				modes:close()
				if w and math.min(tonumber(w), tonumber(h)) <= 1600 then
					hl.monitor({ output = connector:gsub("^card%d+%-", "", 1), mode = "preferred", position = "auto", scale = 1 })
				end
			end
		end
		if list then list:close() end
	end
end
if setup.swipe then hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" }) end

---- shortcuts ----

-- After the wizard a shortcut replaces whatever used its keys before (the wizard shows
-- which). Without it yours stay, and ours step aside to the same keys with Shift; that needs
-- shell-settings-pre.lua, which knows what is taken. Media keys always replace, or one press
-- would count twice.
local function taken(combo)
	if type(shell_binds) ~= "table" or not shell_norm then return false end
	local want = shell_norm(combo):lower()
	for _, b in ipairs(shell_binds) do
		if not b.submap and shell_norm(b.keys):lower() == want then return true end
	end
	return false
end
local function bind(combo, action, label, opts, replace)
	if configured or replace then
		hl.unbind(combo)
	elseif taken(combo) then
		combo = "SHIFT + " .. combo
		if taken(combo) then return end
	end
	opts = opts or {}
	opts.description = label
	hl.bind(combo, action, opts)
end
-- keys[id] is what the wizard chose for it: other keys, or false for off
local function add(id, combo, label, action, opts, replace)
	if keys[id] == false then return end
	if type(keys[id]) == "string" and keys[id] ~= "" then bind(keys[id], action, label, opts, replace)
	else bind((combo:gsub("^SUPER", mod)), action, label, opts, replace) end
end
local function panel(id, combo, label, action) if not own.bar then add(id, combo, label, action) end end
-- a config of your own gets these when the wizard was told it is a laptop
local function media(id, combo, label, action, opts)
	opts = opts or {}
	opts.locked = true       -- on the lock screen too
	if not own.bar or setup.media then add(id, combo, label, action, opts, true) end
end
local function window(id, combo, label, action, opts) if setup.windows then add(id, combo, label, action, opts) end end

-- The wizard reads the next lines: keep one per shortcut, starting with id, keys and name.
panel("launcher", "SUPER + D", "App menu", ipc("launcher toggle"))
panel("notifications", "SUPER + N", "Notifications", ipc("notifications toggle"))
panel("clipboard", "SUPER + C", "Clipboard history", ipc("clipboard toggle"))
panel("media", "SUPER + I", "Media controls", ipc("media toggle"))
panel("themes", "SUPER + P", "Themes", ipc("themes toggle"))
panel("papers", "SUPER + W", "Wallpapers", ipc("papers toggle"))
panel("audio", "SUPER + SHIFT + V", "Volume", ipc("audio toggle"))
panel("network", "SUPER + SHIFT + W", "Wi-Fi", ipc("network toggle"))
panel("performance", "SUPER + SHIFT + P", "Performance center", ipc("performance toggle"))
panel("screenshot", "Print", "Screenshot", script("screenshot"))
panel("lock", "SUPER + L", "Lock", script("lock"))
panel("gamemode", "SUPER + G", "Game mode", ipc("gamemode toggle"))

window("terminal", "SUPER + T", "Terminal", script("open terminal"))
window("browser", "SUPER + B", "Browser", script("open browser"))
window("files", "SUPER + E", "Files", script("open files"))
window("close", "SUPER + Q", "Close window", hl.dsp.window.close())
window("kill", "SUPER + SHIFT + Q", "Force quit", hl.dsp.window.kill())
window("fullscreen", "SUPER + F", "Fullscreen", hl.dsp.window.fullscreen({ action = "toggle" }))
window("float", "SUPER + V", "Float window", hl.dsp.window.float({ action = "toggle" }))
window("split", "SUPER + J", "Turn split", hl.dsp.layout("togglesplit"))
window("logout", "SUPER + M", "Log out", hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"))

media("volume_up", "XF86AudioRaiseVolume", "Volume up", hl.dsp.exec_cmd("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"), { repeating = true })
media("volume_down", "XF86AudioLowerVolume", "Volume down", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), { repeating = true })
media("mute", "XF86AudioMute", "Mute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"))
media("mic_mute", "XF86AudioMicMute", "Mute microphone", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"))
media("play", "XF86AudioPlay", "Play or pause", ipc("media playPause"))
media("next", "XF86AudioNext", "Next track", ipc("media next"))
media("previous", "XF86AudioPrev", "Previous track", ipc("media prev"))
media("brightness_up", "XF86MonBrightnessUp", "Brightness up", ipc("brightness up"), { repeating = true })
media("brightness_down", "XF86MonBrightnessDown", "Brightness down", ipc("brightness down"), { repeating = true })

-- the rows of keys and the mouse, which come as a set
if setup.windows then
	for i = 1, 10 do
		local key = i % 10
		bind(mod .. " + " .. key, hl.dsp.focus({ workspace = i }), "Workspace " .. i)
		bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }), "Move to workspace " .. i)
	end
	bind(mod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }), "Next workspace")
	bind(mod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }), "Previous workspace")
	bind(mod .. " + mouse:272", hl.dsp.window.drag(), "Move window", { mouse = true })
	bind(mod .. " + mouse:273", hl.dsp.window.resize(), "Resize window", { mouse = true })
	if not canvas.enabled then       -- the canvas brings its own arrow keys
		for _, d in ipairs({ "left", "right", "up", "down" }) do
			bind(mod .. " + " .. d, hl.dsp.focus({ direction = d }), "Focus " .. d)
			bind(mod .. " + SHIFT + " .. d, hl.dsp.window.move({ direction = d }), "Move window " .. d)
		end
	end
end

---- infinite canvas ----

-- Installed by the wizard into ~/.local/share/infinite-canvas; its settings, keys included,
-- are in ~/.config/hypr/infinite-canvas.lua.
local canvas_dir = (os.getenv("XDG_DATA_HOME") or (home .. "/.local/share")) .. "/infinite-canvas"
local glue = io.open(canvas_dir .. "/canvas.lua", "r")
if glue then glue:close() end
if canvas.enabled and glue and not own.canvas then
	-- its keys replace earlier ones, like the shortcuts above
	local plain_bind = hl.bind
	hl.bind = function(combo, ...)
		hl.unbind(combo)
		return plain_bind(combo, ...)
	end
	local loaded, why = pcall(dofile, canvas_dir .. "/canvas.lua")
	hl.bind = plain_bind
	if not loaded then hl.exec_cmd("notify-send 'Infinite canvas' " .. q(tostring(why))) end

	-- "toggle": a workspace is tiled until its canvas is switched on. Remembered over
	-- reloads of the config, for as long as this Hyprland runs.
	if canvas.mode == "toggle" then
		local file = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/gentoolarp-canvas"
		local session = os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or ""
		local on, rules = {}, {}
		local function float_new(id, state)
			if not rules[id] and state then
				rules[id] = hl.window_rule({ name = "gentoolarp-canvas-" .. id, match = { workspace = tostring(id) }, float = true })
			elseif rules[id] then
				rules[id]:set_enabled(state)
			end
		end
		local f = io.open(file, "r")
		if f then
			if f:read("l") == session then
				for id in f:lines() do
					on[id] = true
					float_new(id, true)
				end
			end
			f:close()
		end
		add("canvas", "SUPER + Y", "Infinite canvas", function()
			local ws = hl.get_active_workspace()
			if not ws then return end
			local id, windows, floating = tostring(ws.id), hl.get_workspace_windows(ws), false
			for _, w in ipairs(windows) do floating = floating or w.floating end
			-- the script goes by what is on screen, so follow that; an empty workspace just flips
			if #windows > 0 then on[id] = not floating or nil else on[id] = not on[id] or nil end
			float_new(id, on[id] == true)
			local out = io.open(file, "w")
			if out then
				out:write(session, "\n")
				for k in pairs(on) do out:write(k, "\n") end
				out:close()
			end
			hl.exec_cmd("python3 " .. q(canvas_dir .. "/scripts/floating_tile_toggle.py"))
		end)
	end
end

---- game mode ----

-- The shell keeps the session's name in this file while it is on, so a reload doesn't end it.
-- shell-settings.lua comes after this file, hence the event.
hl.on("config.reloaded", function()
	local f = io.open((os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/gentoolarp-gamemode", "r")
	if not f then return end
	local session = f:read("l")
	f:close()
	if session == os.getenv("HYPRLAND_INSTANCE_SIGNATURE") then dofile(shell .. "/hypr/gamemode.lua") end
end)
