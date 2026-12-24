local mainMod = _G.mainMod or "SUPER"
local terminal = _G.terminal or "kitty"

-- Hides the active window on a special workspace of its own, and brings it back.
-- The program keeps running, and nothing stays behind in the background.
local function focus_after_hide(ws, hidden_addr)
  for _, w in ipairs(hl.get_windows()) do
    if w.address ~= hidden_addr and w.workspace and w.workspace.id == ws.id then
      hl.dispatch(hl.dsp.focus({ window = w }))
      return
    end
  end

  local last = hl.get_last_window()
  if last and last.address ~= hidden_addr and not (last.workspace and last.workspace.name:match("^special:")) then
    hl.dispatch(hl.dsp.focus({ window = last }))
    return
  end

  hl.dispatch(hl.dsp.focus({ workspace = "e+1" }))
end

local function toggle_hidden(namespace)
  local special = "special:" .. namespace
  local hidden = nil
  for _, w in ipairs(hl.get_windows()) do
    if w.workspace and w.workspace.name == special then
      hidden = w
    end
  end

  if hidden then
    local ws = hl.get_active_workspace()
    hl.dispatch(hl.dsp.window.move({ workspace = ws, window = hidden }))
    hl.dispatch(hl.dsp.focus({ window = hidden }))
    return
  end

  local w = hl.get_active_window()
  if not w then return end

  local ws = hl.get_active_workspace()
  hl.dispatch(hl.dsp.window.move({ workspace = special, window = w }))
  focus_after_hide(ws, w.address)
end

-- Puts the active window on the left or right half of the screen.
local function snap_window(side)
  local w = hl.get_active_window()
  if not w then return end

  local m = w.monitor
  local scale = m.scale or 1.0
  local mw = m.width / scale
  local mh = m.height / scale
  local r = m.reserved or {}
  local left = r.left or 0
  local top = r.top or 0
  local right = r.right or 0
  local bottom = r.bottom or 0

  local x = m.x + left
  local y = m.y + top
  local width = mw - left - right
  local height = mh - top - bottom
  local half = math.floor(width / 2)

  if not w.floating then
    hl.dispatch(hl.dsp.window.float({ action = "toggle", window = w }))
  end

  if side == "left" then
    hl.dispatch(hl.dsp.window.resize({ x = half, y = height, relative = false, window = w }))
    hl.dispatch(hl.dsp.window.move({ x = x, y = y, relative = false, window = w }))
  else
    hl.dispatch(hl.dsp.window.resize({ x = width - half, y = height, relative = false, window = w }))
    hl.dispatch(hl.dsp.window.move({ x = x + half, y = y, relative = false, window = w }))
  end
end

-- Back to normal: no fullscreen, not maximized, not snapped.
local function restore_window()
  local w = hl.get_active_window()
  if not w then return end

  hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset", window = w }))
  hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = w }))

  if w.floating then
    hl.dispatch(hl.dsp.window.float({ action = "toggle", window = w }))
  end
end

hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

hl.bind(mainMod .. " + SHIFT + Left", hl.dsp.window.resize({ x = -50, y = 0, relative = true }), { repeating = true })
hl.bind(mainMod .. " + SHIFT + Right", hl.dsp.window.resize({ x = 50, y = 0, relative = true }), { repeating = true })
hl.bind(mainMod .. " + SHIFT + Up", hl.dsp.window.resize({ x = 0, y = -50, relative = true }), { repeating = true })
hl.bind(mainMod .. " + SHIFT + Down", hl.dsp.window.resize({ x = 0, y = 50, relative = true }), { repeating = true })

hl.bind(mainMod .. " + CTRL + Left", hl.dsp.window.move({ direction = "l" }))
hl.bind(mainMod .. " + CTRL + Right", hl.dsp.window.move({ direction = "r" }))
hl.bind(mainMod .. " + CTRL + Up", hl.dsp.window.move({ direction = "u" }))
hl.bind(mainMod .. " + CTRL + Down", hl.dsp.window.move({ direction = "d" }))

hl.bind(mainMod .. " + Left", function() snap_window("left") end)
hl.bind(mainMod .. " + Right", function() snap_window("right") end)
hl.bind(mainMod .. " + Up", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
hl.bind(mainMod .. " + Down", function() restore_window() end)

hl.bind(mainMod .. " + Q", hl.dsp.window.close())
hl.bind(mainMod .. " + Escape", hl.dsp.window.close())
hl.bind(mainMod .. " + ALT + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
hl.bind(mainMod .. " + SHIFT + F", hl.dsp.window.float({ action = "toggle" }))

hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })

hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
hl.bind(mainMod .. " + T", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + RETURN", hl.dsp.exec_cmd(terminal))

hl.bind(mainMod .. " + D", function() toggle_hidden("winhide") end)
hl.bind(mainMod .. " + H", function() toggle_hidden("winhide") end)
hl.bind(mainMod .. " + M", function() toggle_hidden("minimized") end)
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd("gtk-launch \"$(xdg-settings get default-web-browser)\""))

for i = 1, 10 do
  local ws = tostring(i)
  local key = tostring(i % 10)
  hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.focus({ workspace = ws }))
end
