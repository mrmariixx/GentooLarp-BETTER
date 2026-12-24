.pragma library
// The format of ~/.config/hypr/shell-settings.{json,lua,conf} and the handling of
// shortcuts, shared by the Settings window (settings.qml) and the setup wizard (setup.qml).
// data = { overrides: { "general.gaps_in": 5 }, original: {}, keybinds: { moves, disabled, custom } }

function nest(flat) {
    const root = {}
    for (const k of Object.keys(flat).sort()) {
        const parts = k.split(".")
        let o = root
        for (let i = 0; i < parts.length - 1; i++) o = o[parts[i]] = o[parts[i]] ?? {}
        o[parts[parts.length - 1]] = flat[k]
    }
    return root
}
// hyprctl spells it tap-to-click, the Lua config tap_to_click
function luaKey(k) { k = k.replace(/-/g, "_"); return /^[A-Za-z_][A-Za-z0-9_]*$/.test(k) ? k : "[" + luaVal(k) + "]" }
function luaVal(v) {
    if (typeof v === "boolean") return v ? "true" : "false"
    if (typeof v === "number") return String(v)
    return '"' + String(v).replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\n/g, "\\n").replace(/\r/g, "\\r").replace(/\0/g, "") + '"'
}
function luaTable(o, ind) {
    const inner = ind + "\t"
    const rows = Object.keys(o).map(k => inner + luaKey(k) + " = "
        + (typeof o[k] === "object" ? luaTable(o[k], inner) : luaVal(o[k])) + ",")
    return rows.length ? "{\n" + rows.join("\n") + "\n" + ind + "}" : "{}"
}
function confVal(v) { return typeof v === "boolean" ? (v ? "true" : "false") : String(v) }

// shell-settings.json as it was read: whatever isn't what it should be is left out
function clean(d) {
    const table = v => v && typeof v === "object" && !Array.isArray(v) ? v : {}
    const list = v => Array.isArray(v) ? v : []
    const options = o => {
        const out = {}
        for (const k of Object.keys(table(o))) if (k.includes(".") && ["boolean", "number", "string"].includes(typeof o[k])) out[k] = o[k]
        return out
    }
    d = table(d)
    const kb = table(d.keybinds), moves = {}
    for (const k of Object.keys(table(kb.moves))) if (typeof kb.moves[k] === "string" && kb.moves[k]) moves[k] = kb.moves[k]
    return {
        // the first version stored the overrides flat
        overrides: options(d.overrides ?? d),
        original: options(d.original),
        keybinds: {
            moves: moves,
            disabled: list(kb.disabled).filter(k => typeof k === "string" && k),
            custom: list(kb.custom).filter(c => c && typeof c.keys === "string" && typeof c.command === "string")
                .map(c => Object.assign({}, c, { label: typeof c.label === "string" ? c.label : c.command }))
        }
    }
}

function luaFile(data) {
    const kb = data.keybinds ?? {}
    const moves = kb.moves ?? {}, disabled = kb.disabled ?? [], custom = kb.custom ?? []
    let s = "-- Written by Shell Settings (quickshell/settings.qml). Changes here get overwritten;\n"
        + "-- edit the values in the Settings window, or delete this file to drop them all.\n\n"
        + 'hl.window_rule({ name = "shell-settings-window", match = { title = "^Shell Settings$" }, float = true, center = true, size = "1000 700" })\n'
    if (Object.keys(data.overrides).length) s += "\nhl.config(" + luaTable(nest(data.overrides), "") + ")\n"
    if (Object.keys(moves).length || disabled.length || custom.length) {
        // the helpers come from shell-settings-pre.lua, loaded at the top of hyprland.lua
        s += "\n-- Keybinds\nif shell_apply_moves then\n"
        // first: these are the config's own keys, and another shortcut may have moved onto them
        if (disabled.length) s += "\tshell_disable({ " + disabled.map(luaVal).join(", ") + " })\n"
        const from = Object.keys(moves)
        if (from.length) s += "\tshell_apply_moves({\n" + from.map(k => "\t\t{ " + luaVal(k) + ", " + luaVal(moves[k]) + " },").join("\n") + "\n\t})\n"
        for (const c of custom) s += "\tshell_add(" + luaVal(c.keys) + ", " + luaVal(c.command) + ", " + luaVal(c.label) + ")\n"
        s += "end\n"
    }
    return s
}
function confFile(data) {
    let s = "# Written by Shell Settings (quickshell/settings.qml). Changes here get overwritten.\n\n"
    for (const k of Object.keys(data.overrides).sort()) s += k.replace(/\./g, ":") + " = " + confVal(data.overrides[k]) + "\n"
    return s
}

// ---- shortcuts ----
// "super + shift + q" -> "SUPER + SHIFT + q", like shell_norm() in shell-settings-pre.lua
function normKeys(keys) {
    const order = ["SUPER", "CTRL", "ALT", "SHIFT"]
    const alias = { SUPER: "SUPER", WIN: "SUPER", LOGO: "SUPER", MOD4: "SUPER", META: "SUPER",
                    CTRL: "CTRL", CONTROL: "CTRL", ALT: "ALT", MOD1: "ALT", SHIFT: "SHIFT" }
    const mods = {}, held = []
    for (let part of String(keys).split("+")) {
        part = part.trim()
        const m = alias[part.toUpperCase()]
        if (m) mods[m] = true
        else if (part) held.push(part)
    }
    return order.filter(m => mods[m]).concat([held.join(" + ")]).join(" + ")
}
function prettyKeys(keys) {
    const names = { SUPER: "Super", CTRL: "Ctrl", ALT: "Alt", SHIFT: "Shift",
        "mouse:272": "Left click", "mouse:273": "Right click", "mouse:274": "Middle click",
        mouse_down: "Scroll down", mouse_up: "Scroll up", left: "\u2190", right: "\u2192", up: "\u2191", down: "\u2193",
        Page_Up: "Page Up", Page_Down: "Page Down", Print: "Print Screen", space: "Space", Return: "Enter",
        BackSpace: "Backspace", XF86AudioRaiseVolume: "Volume up", XF86AudioLowerVolume: "Volume down",
        XF86AudioMute: "Mute", XF86AudioMicMute: "Mic mute", XF86AudioPlay: "Play", XF86AudioPause: "Pause", XF86AudioNext: "Next track",
        XF86AudioPrev: "Previous track", XF86MonBrightnessUp: "Brightness up", XF86MonBrightnessDown: "Brightness down",
        comma: ",", period: ".", slash: "/", minus: "-", equal: "=", grave: "`", semicolon: ";",
        apostrophe: "'", backslash: "\\", bracketleft: "[", bracketright: "]" }
    return normKeys(keys).split(" + ").map(p => names[p] ?? names[p.toLowerCase()] ?? (p.length === 1 ? p.toUpperCase() : p))
}

// Qt key event -> xkb key name as Hyprland wants it
function keyName(e) {
    const k = e.key
    if (k >= Qt.Key_A && k <= Qt.Key_Z) return String.fromCharCode(k)
    const sc = e.nativeScanCode
    if (sc >= 10 && sc <= 19) return String((sc - 9) % 10)      // number row, whatever Shift does to it
    if (k >= Qt.Key_0 && k <= Qt.Key_9) return String.fromCharCode(k)
    if (k >= Qt.Key_F1 && k <= Qt.Key_F35) return "F" + (k - Qt.Key_F1 + 1)
    const map = {}
    map[Qt.Key_Return] = "Return"; map[Qt.Key_Enter] = "KP_Enter"; map[Qt.Key_Space] = "space"
    map[Qt.Key_Tab] = "Tab"; map[Qt.Key_Backtab] = "Tab"; map[Qt.Key_Backspace] = "BackSpace"
    map[Qt.Key_Escape] = "Escape"; map[Qt.Key_Delete] = "Delete"; map[Qt.Key_Insert] = "Insert"
    map[Qt.Key_Home] = "Home"; map[Qt.Key_End] = "End"; map[Qt.Key_PageUp] = "Page_Up"; map[Qt.Key_PageDown] = "Page_Down"
    map[Qt.Key_Left] = "left"; map[Qt.Key_Right] = "right"; map[Qt.Key_Up] = "up"; map[Qt.Key_Down] = "down"
    map[Qt.Key_Print] = "Print"; map[Qt.Key_Pause] = "Pause"; map[Qt.Key_ScrollLock] = "Scroll_Lock"; map[Qt.Key_Menu] = "Menu"
    map[Qt.Key_VolumeUp] = "XF86AudioRaiseVolume"; map[Qt.Key_VolumeDown] = "XF86AudioLowerVolume"; map[Qt.Key_VolumeMute] = "XF86AudioMute"
    map[Qt.Key_MediaPlay] = "XF86AudioPlay"; map[Qt.Key_MediaTogglePlayPause] = "XF86AudioPlay"; map[Qt.Key_MediaPause] = "XF86AudioPause"
    map[Qt.Key_MediaNext] = "XF86AudioNext"; map[Qt.Key_MediaPrevious] = "XF86AudioPrev"; map[Qt.Key_MediaStop] = "XF86AudioStop"
    map[Qt.Key_MonBrightnessUp] = "XF86MonBrightnessUp"; map[Qt.Key_MonBrightnessDown] = "XF86MonBrightnessDown"
    map[Qt.Key_Comma] = "comma"; map[Qt.Key_Period] = "period"; map[Qt.Key_Slash] = "slash"; map[Qt.Key_Minus] = "minus"
    map[Qt.Key_Equal] = "equal"; map[Qt.Key_Plus] = "plus"; map[Qt.Key_BracketLeft] = "bracketleft"; map[Qt.Key_BracketRight] = "bracketright"
    map[Qt.Key_Semicolon] = "semicolon"; map[Qt.Key_Apostrophe] = "apostrophe"; map[Qt.Key_Backslash] = "backslash"
    map[Qt.Key_QuoteLeft] = "grave"; map[Qt.Key_Less] = "less"
    if (map[k]) return map[k]
    return sc > 8 ? "code:" + sc : ""
}
function modsOf(m) {
    const out = []
    if (m & Qt.MetaModifier) out.push("SUPER")
    if (m & Qt.ControlModifier) out.push("CTRL")
    if (m & Qt.AltModifier) out.push("ALT")
    if (m & Qt.ShiftModifier) out.push("SHIFT")
    return out
}
