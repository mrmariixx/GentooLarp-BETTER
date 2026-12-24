-- Shortcuts that open parts of the shell. The app menu, wallpapers, clipboard, lock, Print and the
-- media keys come from quickshell/hypr/gentoolarp-shell.lua (keys: gentoolarp-setup.lua).
local mainMod = _G.mainMod or "SUPER"
local shell = os.getenv("HOME") .. "/.config/quickshell"

local function bind(keys, action, label, opts)
  hl.unbind(keys)
  opts = opts or {}
  opts.description = label
  hl.bind(keys, action, opts)
end
local function ipc(call) return hl.dsp.exec_cmd("qs -p '" .. shell .. "/shell.qml' ipc call " .. call) end
local function script(name, args) return hl.dsp.exec_cmd("'" .. shell .. "/scripts/" .. name .. "'" .. (args and " " .. args or "")) end

bind(mainMod .. " + S", ipc("calendar toggle"), "Calendar")
bind(mainMod .. " + N", ipc("network toggle"), "Wi-Fi")
bind(mainMod .. " + V", ipc("audio toggle"), "Volume")
bind(mainMod .. " + A", ipc("performance toggle"), "Performance center")
bind(mainMod .. " + E", script("open", "files"), "Files")
bind(mainMod .. " + R", ipc("shell reload"), "Reload the shell")
bind("XF86PowerOff", script("lock"), "Lock", { locked = true })

bind("SHIFT + Print", script("screenshot"), "Screenshot")
bind(mainMod .. " + SHIFT + S", script("screenshot"), "Screenshot")
local shot = [[d="$(xdg-user-dir PICTURES)/Screenshots"; mkdir -p "$d"; f="$d/$(date +%Y%m%d-%H%M%S).png"; grim "$f" && wl-copy --type image/png < "$f"]]
bind(mainMod .. " + Print", hl.dsp.exec_cmd(shot .. [[ && notify-send -i "$f" "Screenshot saved" "$f"]]), "Whole screen")
bind(mainMod .. " + SHIFT + Print", hl.dsp.exec_cmd(shot .. " && qs -p '" .. shell .. "/shell.qml' ipc call screenshot open \"$f\""), "Whole screen, then edit")

for i = 1, 10 do
  bind(mainMod .. " + " .. tostring(i % 10), hl.dsp.focus({ workspace = tostring(i) }), "Workspace " .. i)
end
