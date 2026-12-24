-- Windows on the infinite canvas (Super+Y): a border around each, and a new one opens beside the
-- others instead of on top of them, with the view moving along to it.
hl.window_rule({ name = "canvas-border", match = { float = true }, border_size = 2 })

local GAP = 16
local TERMINALS = { alacritty = true, kitty = true, foot = true, ["com.mitchellh.ghostty"] = true }
local TERMINAL_W, TERMINAL_H = 1300, 720       -- wide enough for fastfetch

-- hypr/gentoolarp-shell.lua keeps the workspaces that are a canvas in this file
local function is_canvas(id)
  local f = io.open((os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/gentoolarp-canvas", "r")
  if not f then return false end
  local found = false
  if f:read("l") == os.getenv("HYPRLAND_INSTANCE_SIGNATURE") then
    for line in f:lines() do found = found or line == tostring(id) end
  end
  f:close()
  return found
end

hl.on("window.open", function(w)
  if not w or not w.floating or not w.workspace or not w.monitor or not is_canvas(w.workspace.id) then return end
  local m = w.monitor
  local mw, mh = m.width / m.scale, m.height / m.scale
  local width, height = w.size.x, w.size.y
  -- small ones are dialogs, and what isn't in the middle was put there on purpose (drawn with Super+drag)
  if width < 500 or height < 350 or w.class:match("portal") then return end
  local r = m.reserved or {}
  local cx = m.x + ((r.left or 0) + mw - (r.right or 0)) / 2
  local cy = m.y + ((r.top or 0) + mh - (r.bottom or 0)) / 2
  if math.abs(w.at.x + width / 2 - cx) > 40 or math.abs(w.at.y + height / 2 - cy) > 40 then return end

  if TERMINALS[w.class:lower()] then
    width, height = math.min(TERMINAL_W, mw - 80), math.min(TERMINAL_H, mh - 120)
    hl.dispatch(hl.dsp.window.resize({ x = width, y = height, relative = false, window = w }))
  end
  local left, top = math.floor(cx - width / 2), math.floor(cy - height / 2)
  local x, others = left, {}
  for _, o in ipairs(hl.get_workspace_windows(w.workspace)) do
    if o.address ~= w.address and o.floating then others[#others + 1] = o end
  end
  -- to the right, until nothing is in the way
  local moved = true
  while moved do
    moved = false
    for _, o in ipairs(others) do
      if x < o.at.x + o.size.x + GAP and x + width + GAP > o.at.x and top < o.at.y + o.size.y and top + height > o.at.y then
        x, moved = o.at.x + o.size.x + GAP, true
      end
    end
  end
  hl.dispatch(hl.dsp.window.move({ x = x, y = top, relative = false, window = w }))
  if x ~= left then hl.exec_cmd(string.format("hyprctl canvaszoom pan %d 0", math.floor(left - x))) end
end)
