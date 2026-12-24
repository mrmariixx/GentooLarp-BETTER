-- What you keep of the Hyprland settings from before this shell. previous.py writes which ones, in
-- ~/.config/hypr/gentoolarp-previous.lua, and hyprland.lua loads this near its end, so that they win.
--
-- The old config runs as it is, but with an `hl` of its own that only lets through the parts that were
-- chosen. Whatever belongs to another shell (its bar, its launcher, its shortcuts) stays out.
local config = (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr"
local found, setup = pcall(dofile, config .. "/gentoolarp-previous.lua")
if not found or type(setup) ~= "table" or type(setup.source) ~= "string" then return end
local keep = type(setup.keep) == "table" and setup.keep or {}
local any = false
for _, on in pairs(keep) do any = any or on == true end
if not any then return end

local folder = setup.source:match("^(.*)/[^/]*$")
local real = hl

-- other bars, launchers, wallpapers, notification and password programs
local others = { "serpantinum", "serpantinumd", "waybar", "eww", "ags", "astal", "gjs", "noctalia", "caelestia", "dms", "hyprpanel", "ashell",
	"ironbar", "nwg", "swaync", "dunst", "mako", "hyprpaper", "swww", "awww", "mpvpaper", "swaybg", "wpaperd", "waypaper", "yin",
	"hyprpolkitagent", "polkit", "lxpolkit", "qs", "quickshell" }
local function foreign(command)
	command = tostring(command):lower()
	if command:find("/.config/quickshell/", 1, true) then return false end      -- that is this one
	for _, name in ipairs(others) do
		if command:find("%f[%w]" .. name .. "%f[^%w]") then return true end
	end
	return false
end

-- which part a call belongs to; hl.config is split further, by section
local parts = { monitor = "monitors", device = "input", gesture = "input", animation = "animations", curve = "animations", env = "env",
	bind = "binds", unbind = "binds", define_submap = "binds", window_rule = "rules", layer_rule = "rules", workspace_rule = "rules",
	permission = "rules", exec_cmd = "autostart" }
local sections = { input = "input", gestures = "input", cursor = "input", animations = "animations", binds = "input" }

local proxy, commands, bound, starting = {}, setmetatable({}, { __mode = "k" }), {}, false

local dsp = setmetatable({}, { __index = real.dsp })
for _, name in ipairs({ "exec_cmd", "exec_raw" }) do
	dsp[name] = function(command, ...)
		local action = real.dsp[name](command, ...)
		if type(action) == "userdata" or type(action) == "table" or type(action) == "function" then commands[action] = command end
		return action
	end
end
proxy.dsp = dsp

local function nothing() end
-- what a rule or a shortcut that was left out gives back: anything may be called on it
local blank = setmetatable({}, { __index = function() return nothing end })

function proxy.config(t)
	local out, some = {}, false
	for section, values in pairs(t) do
		if keep[sections[tostring(section):match("^[^.:]+")] or "look"] then out[section] = values; some = true end
	end
	if some then real.config(out) end
end
function proxy.bind(keys, action, opts)
	if not keep.binds or commands[action] and foreign(commands[action]) then return blank end
	-- instead of what the new config has on these keys, but several of the old ones may share them
	local plain = keys:lower():gsub("%s", "")
	if not bound[plain] then
		pcall(real.unbind, keys)
		bound[plain] = true
	end
	return real.bind(keys, action, opts)
end
function proxy.unbind(keys) if keep.binds then pcall(real.unbind, keys) end end
function proxy.env(name, ...) if keep.env and not foreign(tostring(name):gsub("_", " ")) then return real.env(name, ...) end end
function proxy.exec_cmd(command, ...)
	if (starting or keep.autostart) and not foreign(command) then return real.exec_cmd(command, ...) end
end
function proxy.on(event, action)
	if not keep.autostart then return blank end
	return real.on(event, function(...)
		starting = true
		local ok, why = pcall(action, ...)
		starting = false
		if not ok then print("previous config: " .. tostring(why)) end
	end)
end
setmetatable(proxy, { __index = function(_, name)
	local part = parts[name]
	if not part then return real[name] end
	return function(...)
		if keep[part] then return real[name](...) or blank end
		return blank
	end
end })

-- Its files find each other in the old folder, and it can't change anything global
local env, loaded = {}, {}
local function run(path)
	local chunk, why = loadfile(path, "t", env)
	if not chunk then error(why, 0) end
	return chunk()
end
env = setmetatable({ hl = proxy }, { __index = _G })
env._G = env
env.dofile = function(path)
	path = tostring(path)
	if path:find("/quickshell/", 1, true) or path:match("shell%-settings[^/]*%.lua$") or path:match("gentoolarp%-[^/]*%.lua$") then return end
	local name = path:sub(1, #config + 1) == config .. "/" and path:sub(#config + 2)
	local moved = name and io.open(folder .. "/" .. name, "r")
	if moved then
		moved:close()
		path = folder .. "/" .. name
	end
	return run(path)
end
env.require = function(name)
	if loaded[name] ~= nil then return loaded[name] end
	local file = folder .. "/" .. (name:find("/", 1, true) and name or name:gsub("%.", "/")) .. ".lua"
	local f = io.open(file, "r")
	if not f then
		if package.loaded[name] ~= nil then return package.loaded[name] end
		return require(name)
	end
	f:close()
	loaded[name] = true
	local value = run(file)
	if value ~= nil then loaded[name] = value end
	return loaded[name]
end

local ok, why = pcall(run, setup.source)
if not ok then
	print("previous config: " .. tostring(why))
	real.exec_cmd("notify-send 'Hyprland' 'Your earlier settings stopped halfway: " .. tostring(why):gsub("'", "") .. "'")
end
