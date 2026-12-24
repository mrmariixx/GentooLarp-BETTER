-- Copied here by Shell Settings from quickshell/hypr/shell-settings-pre.lua (overwritten on updates).
-- Loaded at the TOP of hyprland.lua: records every hl.bind (keys, action, where it
-- was written) so the Settings window can list your shortcuts and move one to new
-- keys while keeping its action, even when that action is a Lua function.

shell_binds = {}
shell_disabled = {}

local orig_bind = rawget(_G, "__shell_orig_bind") or hl.bind
local orig_unbind = rawget(_G, "__shell_orig_unbind") or hl.unbind
local orig_define_submap = rawget(_G, "__shell_orig_define_submap") or hl.define_submap
__shell_orig_bind, __shell_orig_unbind, __shell_orig_define_submap = orig_bind, orig_unbind, orig_define_submap

local MODS = { SUPER = "SUPER", WIN = "SUPER", LOGO = "SUPER", MOD4 = "SUPER", META = "SUPER",
	CTRL = "CTRL", CONTROL = "CTRL", ALT = "ALT", MOD1 = "ALT", SHIFT = "SHIFT" }
local ORDER = { "SUPER", "CTRL", "ALT", "SHIFT" }

-- "super + shift + q" -> "SUPER + SHIFT + q" (mods in a fixed order; compare lowercased)
function shell_norm(keys)
	local mods, held = {}, {}
	for piece in tostring(keys):gmatch("[^+]+") do
		local part = piece:gsub("^%s+", ""):gsub("%s+$", "")       -- a loop's own variable is read-only since Lua 5.5
		local m = MODS[part:upper()]
		if m then mods[m] = true elseif part ~= "" then held[#held + 1] = part end
	end
	local out = {}
	for _, m in ipairs(ORDER) do if mods[m] then out[#out + 1] = m end end
	-- more than one of these is a chord: "SUPER + SPACE + C" isn't "SUPER + C"
	out[#out + 1] = table.concat(held, " + ")
	return table.concat(out, " + ")
end
local function same(a, b) return shell_norm(a):lower() == shell_norm(b):lower() end

local defining_submap = nil
hl.define_submap = function(name, ...)
	local args = { ... }
	for i, a in ipairs(args) do
		if type(a) == "function" then
			local f = a
			args[i] = function(...) local prev = defining_submap; defining_submap = name; local r = { f(...) }; defining_submap = prev; return table.unpack(r) end
		end
	end
	return orig_define_submap(name, table.unpack(args))
end

hl.bind = function(keys, dsp, opts, ...)
	local info = debug.getinfo(2, "Sl")
	shell_binds[#shell_binds + 1] = {
		keys = keys, id = shell_norm(keys), dsp = dsp, opts = opts, submap = defining_submap,
		src = info and info.short_src or "", line = info and info.currentline or 0,
	}
	return orig_bind(keys, dsp, opts, ...)
end

hl.unbind = function(keys, ...)
	local kept = {}
	for _, r in ipairs(shell_binds) do
		if r.submap or not same(r.keys, keys) then kept[#kept + 1] = r end
	end
	shell_binds = kept
	return orig_unbind(keys, ...)
end

-- moves = { { "OLD KEYS", "NEW KEYS" }, ... }: every bind on OLD moves to NEW with the
-- same action. All old keys are released first, so two binds can swap keys.
function shell_apply_moves(moves)
	local plan = {}
	for _, mv in ipairs(moves) do
		for _, r in ipairs(shell_binds) do
			if not r.submap and same(r.keys, mv[1]) then plan[#plan + 1] = { r = r, to = mv[2] } end
		end
	end
	for _, mv in ipairs(moves) do hl.unbind(mv[1]) end
	for _, p in ipairs(plan) do
		hl.bind(p.to, p.r.dsp, p.r.opts)
		local n = shell_binds[#shell_binds]
		n.src, n.line, n.moved_from = p.r.src, p.r.line, p.r.moved_from or p.r.id
	end
end

-- keys = { "KEYS", ... }: turned off, but still listed so they can be turned back on
function shell_disable(keys)
	for _, k in ipairs(keys) do
		for _, r in ipairs(shell_binds) do
			if not r.submap and same(r.keys, k) then shell_disabled[#shell_disabled + 1] = r end
		end
		hl.unbind(k)
	end
end

-- shortcuts made in the Settings window
function shell_add(keys, command, label)
	hl.bind(keys, hl.dsp.exec_cmd(command), { description = label })
	local n = shell_binds[#shell_binds]
	n.custom, n.command = true, command
end

local function jstr(s)
	return '"' .. tostring(s):gsub('[%c"\\]', function(c)
		if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
		return string.format("\\u%04x", c:byte())
	end) .. '"'
end
local function entry(r, disabled)
	local o = type(r.opts) == "table" and r.opts or {}
	local d = type(r.dsp) == "function" and "function" or tostring(r.dsp)
	return "{" .. table.concat({
		'"keys":' .. jstr(r.keys), '"id":' .. jstr(r.id), '"dispatcher":' .. jstr(d),
		'"description":' .. jstr(o.description or ""), '"src":' .. jstr(r.src), '"line":' .. tostring(r.line),
		'"submap":' .. jstr(r.submap or ""), '"moved_from":' .. jstr(r.moved_from or ""),
		'"mouse":' .. tostring(o.mouse == true), '"repeating":' .. tostring(o.repeating == true),
		'"locked":' .. tostring(o.locked == true), '"disabled":' .. tostring(disabled == true),
		'"custom":' .. tostring(r.custom == true), '"command":' .. jstr(r.command or ""),
	}, ",") .. "}"
end
function shell_dump(path)
	local out = {}
	for _, r in ipairs(shell_binds) do out[#out + 1] = entry(r, false) end
	for _, r in ipairs(shell_disabled) do out[#out + 1] = entry(r, true) end
	local f = io.open(path, "w")
	if f then f:write("[" .. table.concat(out, ",\n") .. "]\n"); f:close() end
end
