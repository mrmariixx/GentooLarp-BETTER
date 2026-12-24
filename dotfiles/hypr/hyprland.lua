-- Records shortcuts so the Settings window can list and move them. Keep this first.
pcall(dofile, os.getenv("HOME") .. "/.config/hypr/shell-settings-pre.lua")

require("config/variables")
require("config/env")
require("config/monitors")
require("config/settings")
require("config/keybinds")

-- The shell: bar, blur and its shortcuts, then the ones in config/shell.lua
dofile(os.getenv("HOME") .. "/.config/quickshell/hypr/gentoolarp-shell.lua")
require("config/shell")
require("config/canvas")
-- What you kept of your settings from before (logo > Earlier settings)
pcall(dofile, os.getenv("HOME") .. "/.config/quickshell/hypr/previous.lua")
-- Settings from the shell's Settings window. Keep this at the end so they win.
pcall(dofile, os.getenv("HOME") .. "/.config/hypr/shell-settings.lua")
