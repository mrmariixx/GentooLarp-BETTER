// Nothing is ever encoded here: without this Qt starts the hardware encoders just to look
//@ pragma Env QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=,
//@ pragma Env QSG_RENDER_LOOP=threaded
//@ pragma Env QT_IM_MODULE=none
//@ pragma AppId gentoolarp-setup-demo

import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import QtMultimedia
import "SettingsFile.js" as Format

// The setup wizard. Opens by itself the first time the shell runs (setup.py prepare),
// and from Settings > Shell. It docks to the side, and the desktop next to it shows every
// choice at once: windows, bar, theme, keyboard and mouse are changed for real, but only
// in memory. The last page has setup.py save them all; leaving before that undoes them.
//
//   qs -p ~/.config/quickshell/setup.qml
ShellRoot {
    id: app
    Component.onCompleted: {
        Quickshell.watchFiles = false     // applying changes files next to this one
        startedOn = Hyprland.focusedMonitor?.name ?? ""
    }

    // ---- what setup.py found ------------------------------------------------------------
    property var info: null
    property var themes: []
    property string themeNow: ""
    property string wallpaperNow: "shell"
    property bool themesExternal: false  // a theme-switch of the user's own takes care of it
    property var themeDraft: null        // colours being changed on the theme page
    readonly property bool themeBusy: themer.running
    function listThemes() { themesProc.running = false; themesProc.running = true }
    readonly property bool ready: info !== null
    readonly property bool lua: ready && info.lua
    readonly property bool handmade: ready && info.handmade      // starts the bar itself; keep out of its way
    readonly property bool rerun: ready && Object.keys(info.setup).length > 0
    readonly property bool fresh: ready && info.stock && !rerun

    Process {
        running: true
        command: ["python3", Quickshell.shellPath("setup.py"), "info"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const found = JSON.parse(text)
                    app.c = app.firstChoices(found)
                    app.info = found
                    app.suggestFor(app.c.machine)
                    if (app.fresh) app.seen.keyboard = true     // the system's layout right away, for typing here
                } catch (e) {
                    app.fault = "setup.py didn't answer"
                    console.warn("setup info:", e, text.slice(0, 300))
                }
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text) console.warn("setup.py:", text) }
    }
    Process {
        id: themesProc
        property bool again: false       // later listings only bring new and changed ones
        running: true
        command: ["python3", Quickshell.shellPath("theme-picker/themes.py"), "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const got = JSON.parse(text)
                    app.themes = got.themes.sort((a, b) => a.title.localeCompare(b.title))
                    if (themesProc.again) return
                    themesProc.again = true
                    app.themesExternal = got.external
                    app.wallpaperNow = ShellConfig.value("wallpaper") || got.player || "off"
                    if (!app.touched.wallpaper) app.set({ wallpaper: app.wallpaperNow })
                    const same = app.themes.find(t => t.name === got.current) ?? app.themes.find(t => t.colors.barAccent === Theme.colors.barAccent)
                    app.themeNow = same?.name ?? ""
                    app.themeShown = app.themeNow
                    if (!app.touched.theme) app.set({ theme: app.themeNow })
                } catch (e) { console.warn("themes:", e) }
            }
        }
    }
    property string fault: ""

    // ---- the choices ----------------------------------------------------------------------
    property var c: ({ machine: "desktop", theme: "", mod: "SUPER", keys: {}, kb: [], screens: {} })
    property var touched: ({})          // chosen by hand, so suggestions leave them alone

    function set(some) { c = Object.assign({}, c, some) }
    function pick(key, value) {
        touched[key] = true
        const some = {}
        some[key] = value
        set(some)
    }

    function firstChoices(i) {
        const o = i.options, s = i.setup, old = Object.keys(s).length > 0
        const fresh = i.stock && !old
        const auto = s.autostart ?? {}, cv = s.canvas ?? {}
        // what is set up right now goes before what was chosen last time
        const now = i.own.canvas || cv.enabled ? i.canvasNow : null
        const shell = k => ShellConfig.value(k)
        const opts = String(o["input.kb_options"] ?? "").split(",").filter(x => x)
        const layouts = String(fresh && i.systemLayout[0] ? i.systemLayout[0] : o["input.kb_layout"] || "us").split(",")
        const variants = String(fresh && i.systemLayout[0] ? i.systemLayout[1] : o["input.kb_variant"] || "").split(",")
        const screens = {}
        for (const m of i.monitors) screens[m.name] = { scale: firstScale(m, i), rate: m.rate, hdr: hdrNow(m, o) }
        const has = (list, saved) => saved || (list[0]?.[0] ?? "")
        return {
            machine: s.machine ?? (i.machine.laptop ? "laptop" : "desktop"),
            theme: themeNow,
            wallpaper: wallpaperNow,
            // windows
            layout: o["general.layout"] ?? "dwindle",
            gapsOut: fresh ? 20 : o["general.gaps_out"] ?? 20,
            gapsIn: fresh ? 5 : o["general.gaps_in"] ?? 5,
            rounding: fresh ? 22 : o["decoration.rounding"] ?? 10,
            border: o["general.border_size"] ?? 2,
            blur: o["decoration.blur.enabled"] ?? true,
            blurSize: fresh ? 8 : o["decoration.blur.size"] ?? 8,
            blurPasses: fresh ? 4 : o["decoration.blur.passes"] ?? 1,
            shadow: o["decoration.shadow.enabled"] ?? true,
            shadowRange: fresh ? 20 : o["decoration.shadow.range"] ?? 4,
            motion: o["animations.enabled"] === false ? "off" : s.motion ?? (fresh ? "springy" : "keep"),
            borders: s.borders ?? true,
            borderColor: s.borderColor ?? String(Qt.color(Theme.colors.barAccent ?? "#69a9fe")).slice(1, 7),
            // canvas
            canvas: i.own.canvas || (cv.enabled ?? false),
            canvasMode: cv.mode ?? "toggle",
            canvasHold: now?.hold ?? cv.hold ?? "SUPER ALT",
            canvasDraw: now?.draw ?? cv.draw ?? true,
            canvasMagnet: now?.magnet ?? cv.magnet ?? true,
            canvasTouch: now?.touch ?? cv.touch ?? i.machine.touchpad,
            // bar
            language: Lang.known(ShellConfig.language) ? ShellConfig.language : Lang.system,
            monitor: shell("monitor"), workspaces: ShellConfig.workspaces, clock24h: shell("clock24h"), stats: shell("stats"),
            statMemory: shell("statMemory"), statCpu: shell("statCpu"), statTemp: shell("statTemp"),
            brightness: shell("brightness"), battery: shell("battery"), tooltips: shell("tooltips"),
            allowBrightness: false,
            // keyboard and pointer
            kb: layouts.slice(0, 4).map((l, n) => ({ layout: l, variant: variants[n] ?? "" })),
            caps: opts.find(x => /^caps:|^ctrl:nocaps/.test(x)) ?? "",
            kbSwitch: opts.find(x => x.startsWith("grp:")) ?? (layouts.length > 1 && !fresh ? "" : "grp:alt_shift_toggle"),
            kbOther: opts.filter(x => !/^caps:|^ctrl:nocaps|^grp:/.test(x)),
            sensitivity: o["input.sensitivity"] ?? 0,
            accel: o["input.accel_profile"] ?? "",
            follow: o["input.follow_mouse"] ?? 1,
            natural: o["input.natural_scroll"] ?? false,
            padNatural: o["input.touchpad.natural_scroll"] ?? false,
            padTap: o["input.touchpad.tap-to-click"] ?? true,
            padTyping: o["input.touchpad.disable_while_typing"] ?? true,
            swipe: s.swipe ?? false,
            // screens
            screens: screens,
            vrr: o["misc.vrr"] ?? 0,
            // shortcuts: windows = the shell's window shortcuts too; keys only holds what differs from the default
            windows: s.windows ?? (i.stock && !i.handmade),
            mod: s.mod ?? "SUPER",
            keys: savedKeys(i),
            // apps
            terminal: has(i.apps.terminal, shell("terminal")), browser: has(i.apps.browser, shell("browser")), files: has(i.apps.files, shell("files")),
            // lock
            lockAfter: ShellConfig.lockAfter, screenOffAfter: ShellConfig.screenOffAfter,
            lockLogin: i.own.lock || (auto.lock ?? false), autologin: i.autologin.on, polkit: i.own.polkit || !i.agent, clipboard: i.own.clipboard || !i.off.includes("clipboard") && (auto.clipboard ?? i.cliphist),
            // the user's own shortcuts: where they are now, by where hyprland.lua has them
            mine: i.ownBinds.reduce((all, b) => { all[b.id] = b.keys; return all }, {})
        }
    }
    function hdrNow(m, options) { return m.cm.startsWith("hdr") ? "always" : options["render.cm_auto_hdr"] > 0 ? "apps" : "off" }
    // Shortcuts moved or turned off in the Settings window since the last time count as chosen here.
    function savedKeys(i) {
        const keys = Object.assign({}, i.setup.keys ?? {})
        const kb = i.settings.keybinds ?? {}, mod = i.setup.mod ?? "SUPER"
        for (const a of i.actions) {
            const now = keys[a.id] ?? a.keys.replace(/^SUPER/, mod)
            if (now === false) continue
            const n = Format.normKeys(now).toLowerCase()
            const to = Object.keys(kb.moves ?? {}).find(k => k.toLowerCase() === n)
            if (to) keys[a.id] = kb.moves[to]
            else if ((kb.disabled ?? []).some(k => k.toLowerCase() === n)) keys[a.id] = false
        }
        return keys
    }
    // What usually suits a laptop or a desktop
    function suggestFor(kind) {
        if (rerun) return
        const lap = kind === "laptop"
        const wish = { lockAfter: lap ? 10 : 0, screenOffAfter: lap ? 15 : 0 }
        if (lap) wish.battery = true
        if (fresh) Object.assign(wish, { blurPasses: 4, padNatural: lap, swipe: false, vrr: lap ? 0 : info.monitors.some(m => m.vrr) ? 2 : 0 })
        if (lap && !info.swipe) wish.swipe = true
        for (const k of Object.keys(wish)) if (touched[k]) delete wish[k]
        set(wish)
    }

    readonly property bool laptop: c.machine === "laptop"
    readonly property bool pad: laptop || (ready && info.machine.touchpad)
    readonly property var themeEntry: themes.find(t => t.name === c.theme) ?? null

    // ---- shortcuts ---------------------------------------------------------------------------
    // A config that starts the bar itself has shortcuts for it too, so only those are listed.
    readonly property bool showMine: ready && (handmade || !c.windows)
    readonly property var mine: !ready ? [] : info.ownBinds.map(b => ({ id: b.id, label: b.label, group: "mine", keys: b.id }))
    readonly property var actions: !ready ? [] : info.actions.filter(a => a.group === "panel" && !handmade || a.group === "window" && c.windows && !handmade
        || a.group === "media" && (!handmade || laptop) || a.group === "canvas" && c.canvas && !info.own.canvas).concat(showMine ? mine : [])
    function sameKeys(a, b) { return Format.normKeys(a).toLowerCase() === Format.normKeys(b).toLowerCase() }
    // Whatever else uses these keys; one of the user's own that was moved away here doesn't
    function foreign(keys) {
        const b = keys ? info.binds.find(b => sameKeys(b.keys, keys)) : null
        if (!b) return null
        const own = info.ownBinds.find(o => o.keys && sameKeys(o.keys, b.keys))
        return !own ? b : c.mine[own.id] && sameKeys(c.mine[own.id], keys) ? { keys: b.keys, label: own.label, own: own.id } : null
    }
    function standardKeys(a) { return a.keys.replace(/^SUPER/, c.mod) }
    // Someone keeping their own window shortcuts keeps them all: ours step aside.
    function defaultKeys(a) {
        if (a.group === "mine") return a.keys
        const keys = standardKeys(a)
        if (a.group === "media" || c.windows || !foreign(keys)) return keys
        const aside = Format.normKeys(keys.includes(" + ") ? keys.replace(/ \+ (?=[^+]+$)/, " + SHIFT + ") : "SHIFT + " + keys)
        return foreign(aside) ? false : aside
    }
    function keysOf(a) { return a.group === "mine" ? c.mine[a.id] : c.keys[a.id] ?? defaultKeys(a) }
    function setKeys(a, keys) {
        if (a.group === "mine") {
            const all = Object.assign({}, c.mine)
            all[a.id] = keys
            pick("mine", all)
            return
        }
        const next = Object.assign({}, c.keys)
        if (keys === defaultKeys(a) || keys && defaultKeys(a) && sameKeys(keys, defaultKeys(a))) delete next[a.id]
        else next[a.id] = keys
        pick("keys", next)
    }
    // Rows of keys that come as a set, for telling what is taken
    function familyOf(keys) {
        const k = Format.normKeys(keys), rest = k.startsWith(c.mod + " + ") ? k.slice(c.mod.length + 3) : ""
        if (c.windows && /^(SHIFT \+ )?[0-9]$/.test(rest)) return Lang.t("Workspaces")
        if ((c.windows || c.canvas) && /^(SHIFT \+ )?(left|right|up|down)$/.test(rest)) return Lang.t("Arrow keys")
        if (c.canvas && /^CTRL \+ (left|right|up|down)$|^space$/i.test(rest)) return Lang.t("Canvas")
        return ""
    }
    function assign(a, keys) {
        const other = actions.find(o => o.id !== a.id && keysOf(o) && sameKeys(keysOf(o), keys))
        const taken = other?.label ?? familyOf(keys)
        if (taken) { say(Lang.keys(Format.prettyKeys(keys)).join(" + ") + Lang.t(" is ") + Lang.said(taken)); return }
        if (!/ \+ /.test(keys) && !/^(F\d+|Print|Pause|Scroll_Lock|Menu|Insert|XF86.*)$/.test(keys) || /^SHIFT \+ (.|space)$/.test(keys)) { say("Add " + (c.mod === "ALT" ? "Alt" : "Super") + Lang.t(", Ctrl or Alt")); return }
        setKeys(a, Format.normKeys(keys))
    }
    function setMod(mod) {
        const next = {}
        for (const id of Object.keys(c.keys)) next[id] = typeof c.keys[id] === "string" && c.keys[id].startsWith(c.mod + " + ") ? Format.normKeys(c.keys[id].replace(c.mod, mod)) : c.keys[id]
        touched.keys = true
        set({ mod: mod, keys: next, canvasHold: c.canvasHold === "SUPER ALT" ? "SUPER ALT" : mod === "ALT" ? "SUPER" : "ALT" })
    }

    property var capturing: null        // the action whose new keys are being pressed
    property var heldMods: []
    // Hyprland sits in an empty submap meanwhile, so its own shortcuts don't fire.
    // Super+Escape always leaves it, and so does the timer.
    function startCapture(a) {
        capturing = a
        heldMods = []
        captureTimeout.restart()
        run(["sh", "-c", `hyprctl eval 'hl.define_submap("shellcap", function() hl.bind("SUPER + Escape", hl.dsp.submap("reset")) end)' >/dev/null; hyprctl dispatch 'hl.dsp.submap("shellcap")' >/dev/null`])
        capturer.forceActiveFocus()
    }
    function endCapture() {
        if (capturing === null) return
        capturing = null
        captureTimeout.stop()
        run(["hyprctl", "dispatch", 'hl.dsp.submap("reset")'])
        app.calm()
    }
    Connections {
        target: Hyprland
        function onRawEvent(e) { if (e.name === "submap" && e.data === "") app.endCapture() }
    }
    Timer { id: captureTimeout; interval: 8000; onTriggered: app.endCapture() }

    // ---- keyboard layout, live ----------------------------------------------------------------
    function kbOptions() {
        const all = c.kbOther.concat(c.caps ? [c.caps] : [], c.kb.length > 1 && c.kbSwitch ? [c.kbSwitch] : [])
        const now = String(info.options["input.kb_options"] ?? "")      // in another order they are the same
        return now.split(",").filter(x => x).sort().join() === all.slice().sort().join() ? now : all.join(",")
    }
    function kbVariants() { return c.kb.some(k => k.variant) ? c.kb.map(k => k.variant).join(",") : "" }
    function toggleLayout(layout, variant) {
        const at = c.kb.findIndex(k => k.layout === layout && k.variant === variant)
        if (at >= 0 && c.kb.length === 1) return
        if (at < 0 && c.kb.length >= 4) { say(Lang.t("Four at most")); return }
        // the first pick on a new system replaces our guess, the next ones join it
        const kept = fresh && !touched.kb ? [] : c.kb
        pick("kb", at >= 0 ? c.kb.filter((k, n) => n !== at) : kept.concat([{ layout: layout, variant: variant }]))
    }
    function layoutName(k) { return info.xkb.find(e => e[0] === k.layout && e[1] === k.variant)?.[2] ?? k.layout + (k.variant ? " " + k.variant : "") }

    // ---- screens --------------------------------------------------------------------------------
    function logical(m, scale) { return Math.round((m.transform % 2 ? m.height : m.width) / scale) }
    // Hyprland's example config draws a small sharp screen larger. Up to 1440p (1600 on a 16:10 one)
    // that is too large, so there it starts at 100%; what was chosen here before stays
    function firstScale(m, i) {
        return i.stock && !i.setup.monitors?.length && Math.min(m.width, m.height) <= 1600 && m.scales.includes(1) ? 1 : m.scale
    }
    // Hyprland only takes sizes that leave whole pixels: the closest of those to a typed percentage
    function nearScale(m, percent) {
        const wanted = percent * 1.2
        let best = 120
        for (let s = 60; s <= 480; s++)
            if (m.width * 120 % s === 0 && m.height * 120 % s === 0 && (s <= 120 || m.width * 120 / s >= 960)
                && Math.abs(s - wanted) < Math.abs(best - wanted)) best = s
        return best / 120
    }
    // side by side without gaps: then they can be laid out again after a new scale
    readonly property bool inRow: {
        if (!ready) return false
        let x = null
        for (const m of info.monitors.slice().sort((a, b) => a.x - b.x)) {
            if (x !== null && Math.abs(m.x - x) > 2) return false
            x = m.x + logical(m, m.scale)
        }
        return true
    }
    function monitorPlan() {
        const list = info.monitors.slice().sort((a, b) => a.x - b.x)
        // what the first start chose has to be kept too: it only holds until there are settings
        const first = info.stock && !info.setup.monitors?.length && list.some(m => c.screens[m.name].scale === 1 && Math.min(m.width, m.height) <= 1600)
        const changed = first || list.some(m => c.screens[m.name].scale !== m.scale || c.screens[m.name].rate !== m.rate
            || m.hdr && (c.screens[m.name].hdr === "always" !== m.cm.startsWith("hdr") || c.screens[m.name].hdr === "apps" && !m.tenbit))
        if (!changed) return info.setup.monitors ?? null
        const scaled = list.some(m => c.screens[m.name].scale !== m.scale)
        let x = list[0].x
        return list.map(m => {
            const want = c.screens[m.name]
            const rate = m.rates.find(r => r[0] === want.rate)?.[1] ?? m.rate
            const out = { output: m.name, mode: m.width + "x" + m.height + "@" + rate, position: (scaled && inRow ? x : m.x) + "x" + m.y,
                          scale: Math.round(want.scale * 1e6) / 1e6 }
            if (m.transform) out.transform = m.transform
            if (m.tenbit || m.hdr && want.hdr !== "off") out.bitdepth = 10
            if (m.hdr && want.hdr === "always") out.cm = m.cm.startsWith("hdr") ? m.cm : "hdr"
            else if (m.cm.startsWith("hdr")) out.cm = "srgb"
            else if (m.cm !== "srgb") out.cm = m.cm
            x += logical(m, want.scale)
            return out
        }).concat((Array.isArray(info.setup.monitors) ? info.setup.monitors : []).filter(o => !list.some(m => m.name === o.output)))     // not plugged in now
    }

    // ---- showing it on the desktop ------------------------------------------------------------------
    // Hyprland's own settings are tried with `hyprctl eval`, which a reload of its config undoes.
    // A page's settings are shown from the moment it is opened, the rest stay as they are.
    readonly property var liveKeys: ({
        windows: ["general.layout", "general.gaps_in", "general.gaps_out", "decoration.rounding", "decoration.blur.enabled", "decoration.blur.size",
                  "decoration.blur.passes", "decoration.shadow.enabled", "decoration.shadow.range", "animations.enabled"],
        keyboard: ["input.kb_layout", "input.kb_variant", "input.kb_options"],
        pointer: ["input.sensitivity", "input.accel_profile", "input.follow_mouse", "input.natural_scroll", "input.touchpad.natural_scroll",
                  "input.touchpad.tap-to-click", "input.touchpad.disable_while_typing"]
    })
    property var seen: ({})             // pages opened so far
    property var tried: ({})            // options changed on the running Hyprland
    property string triedMotion: ""
    property string triedBorders: ""
    readonly property bool dirty: Object.keys(tried).length > 0 || triedMotion !== "" || triedBorders !== ""
    onCChanged: if (ready) liveSoon.restart()
    Timer { id: liveSoon; interval: 45; onTriggered: { app.live(); app.showBar(); app.showTheme() } }
    function live() {
        if (!lua || step === "apply" || leaving) return
        const want = wanted(), now = {}
        for (const page of Object.keys(liveKeys)) {
            if (!seen[page] || page === "keyboard" && !fresh && !touched.kb && !touched.caps && !touched.kbSwitch) continue
            for (const k of liveKeys[page]) if (!sameValue(want[k], tried[k] ?? info.options[k]) && info.options[k] !== undefined) now[k] = want[k]
        }
        // the panel is glass from its first page on
        for (const k of ["decoration.blur.enabled", "decoration.blur.size", "decoration.blur.passes"])
            if (info.options[k] !== undefined && !sameValue(want[k], tried[k] ?? info.options[k])) now[k] = want[k]
        const motion = seen.windows && (c.motion === "springy" || c.motion === "calm") ? c.motion : ""
        const col = c.borders ? (pal.from.hyprBorderActive ?? "rgba(ffffffcc)") + " " + (pal.from.hyprBorderInactive ?? "rgba(595959aa)") : "rgba(" + c.borderColor + "ff) rgba(595959aa)"
        const borders = seen.windows && !ownBorders() ? col : ""
        // back to what the config says: only a reload knows, and dress() does the rest again
        if (triedMotion && !motion && c.motion === "keep" || triedBorders && !borders) { undo(); return }
        let code = Object.keys(now).length ? "hl.config(" + Format.luaTable(Format.nest(now), "") + ") " : ""
        if (motion && motion !== triedMotion) code += "dofile(" + Format.luaVal(Quickshell.shellPath("hypr/motion.lua")) + ")(" + Format.luaVal(motion) + ") "
        if (borders && borders !== triedBorders) code += "hl.config({ general = { col = { active_border = " + Format.luaVal(col.split(" ")[0]) + ", inactive_border = " + Format.luaVal(col.split(" ")[1]) + " } } }) "
        if (!code) return
        tried = Object.assign({}, tried, now)
        triedMotion = motion || triedMotion
        triedBorders = borders
        run(["hyprctl", "eval", code])
    }
    // Someone's own config draws its borders until asked to do otherwise here
    function ownBorders() { return handmade && info.setup.borders === undefined && !touched.borders && !touched.borderColor }
    function undo() {
        tried = ({})
        triedMotion = ""
        triedBorders = ""
        run(["hyprctl", "reload"])
    }
    // The wizard's own looks, gone after every reload of the config
    function dress() {
        if (lua) run(["hyprctl", "eval", 'hl.layer_rule({ name = "gentoolarp-setup-side", match = { namespace = "^gentoolarp-setup-side$" }, blur = true, ignore_alpha = 0.3, no_anim = true }) hl.layer_rule({ name = "gentoolarp-setup", match = { namespace = "^gentoolarp-setup$" }, no_anim = true })'])
    }
    property bool settled: false        // the screen has its size, so a still can be taken of it
    Timer { id: settling; interval: 2500; onTriggered: app.settled = true }
    Connections { target: app.screen; enabled: settling.running; function onWidthChanged() { settling.interval = 700; settling.restart() } }
    // the wizard itself is as large as the rest too, so the first size counts from the start
    function sizeNow() {
        const m = info.monitors[0]
        // hypr/gentoolarp-shell.lua has done it already where it could tell
        if (lua && info.monitors.length === 1 && c.screens[m.name].scale === 1 && m.scale !== 1 && firstScale(m, info) === 1) {
            settling.start()
            run(["hyprctl", "eval", "hl.monitor({ output = " + Format.luaVal(m.name) + ', mode = "preferred", position = "auto", scale = 1 })'])
        } else settled = true
    }
    onReadyChanged: if (ready) { Qt.callLater(sizeNow); dress() }
    // Game mode and the like switch blur off behind our back; the glass needs it until it is switched off here
    Process {
        id: blurCheck
        command: ["hyprctl", "getoption", "decoration:blur:enabled", "-j"]
        stdout: StdioCollector {
            onStreamFinished: if (/"(bool|int)": *(false|0)\b/.test(text) && app.c.blur && app.docked && !app.leaving)
                app.run(["hyprctl", "eval", "hl.config({ decoration = { blur = { enabled = true } } })"])
        }
    }
    Timer { interval: 1500; repeat: true; running: app.lua && app.docked && app.c.blur === true; onTriggered: blurCheck.running = true }
    Connections {
        target: Hyprland
        function onRawEvent(e) {
            // tiled, also where every window floats: gaps and tiling show on nothing else
            if (e.name === "openwindow" && e.data.split(",")[2] === "gentoolarp-setup-demo")
                app.run(["hyprctl", "dispatch", 'hl.dsp.window.float({ action = "disable", window = "address:0x' + e.data.split(",")[0] + '" })'])
            if (e.name !== "configreloaded" || !app.ready || app.leaving) return
            // the config is back to what the file says: show the choices again
            if (!applier.running) app.dress()       // it would empty the list of errors setup.py looks at
            app.tried = ({})
            app.triedMotion = ""
            app.triedBorders = ""
            liveSoon.restart()
        }
    }

    readonly property var barKeys: ["language", "monitor", "workspaces", "clock24h", "stats", "statMemory", "statCpu", "statTemp", "brightness", "battery", "tooltips"]
    property string barShown: "{}"
    Binding { target: Lang; property: "trying"; value: app.c.language ?? "" }
    function showBar(plain) {
        const some = {}
        if (!plain) for (const k of barKeys) if (c[k] !== ShellConfig.value(k)) some[k] = c[k]
        // a laptop's battery, on a computer that has none
        if (!plain && laptop) some.batterySample = step === "bar" ? "drain" : "still"
        const text = JSON.stringify(some)
        if (text === barShown) return
        barShown = text
        run(["qs", "-p", Quickshell.shellPath("shell.qml"), "ipc", "call", "shell", "preview", text])
    }

    // A theme is put on for real, wallpaper and all; the old one comes back when leaving
    property string themeShown: ""
    function showTheme() {
        if (!themer.running && c.theme && c.theme !== themeShown) {
            if (!themeNow && !themer.kept) { themer.kept = true; Quickshell.execDetached(["cp", Quickshell.shellPath("colors.json"), Quickshell.shellPath("colors.json.before-setup")]) }
            themer.wearing = c.theme
            themer.running = true
        }
    }
    Process {
        id: themer
        property string wearing: ""
        property bool kept: false
        command: ["python3", Quickshell.shellPath("theme-picker/themes.py"), "apply", wearing]
        onExited: { app.themeShown = wearing; if (!app.leaving) app.showTheme(); else if (app.outcome !== "done") app.themeBack() }
    }
    function themeBack() {
        if (themeShown === themeNow || themer.running) return        // it comes back here when it is through
        const before = Quickshell.shellPath("colors.json.before-setup"), colors = Quickshell.shellPath("colors.json")
        run(themeNow ? ["python3", Quickshell.shellPath("theme-picker/themes.py"), "apply", themeNow] : ["sh", "-c", 'mv -f "$1" "$2"', "sh", before, colors])
    }
    // applied: what is on the screen is now what is saved
    function applied() {
        tried = ({})
        triedMotion = ""
        triedBorders = ""
        if (steps.theme?.state !== "fail") {
            themeNow = c.theme
            themeShown = c.theme
        }
        run(["rm", "-f", Quickshell.shellPath("colors.json.before-setup")])
        showBar(true)
    }

    // An empty workspace gets a few terminals to try the window settings on, or windows of our own
    // where there is no terminal yet. They end with the page.
    property int extras: 0
    readonly property var extraCommand: {
        const safe = (info?.apps.terminal ?? []).map(t => t[0]).filter(t => ["foot", "kitty", "alacritty", "wezterm", "xterm"].includes(t))
        const t = safe.includes(c.terminal) ? c.terminal : safe[0]
        const as = { foot: ["--app-id=gentoolarp-setup-demo"], kitty: ["--class", "gentoolarp-setup-demo"], alacritty: ["--class", "gentoolarp-setup-demo"],
                     wezterm: ["start", "--class", "gentoolarp-setup-demo"], xterm: ["-class", "gentoolarp-setup-demo"] }
        return t ? [t].concat(extraLook ?? [], as[t]) : []
    }
    // the shell's look for them, which their own settings only get at the end
    property var extraLook: null
    Process {
        id: sampler
        command: ["python3", Quickshell.shellPath("setup.py"), "sample", app.extraCommand[0] ?? ""]
        stdout: StdioCollector { id: sampled }
        onExited: { let look = []; try { look = JSON.parse(sampled.text) } catch (e) {} app.extraLook = look }
    }
    onStepChanged: {
        seen[step] = true
        liveSoon.restart()
        const here = Hyprland.focusedWorkspace?.toplevels?.values.length ?? 1
        if (step === "windows") { extraLook = null; sampler.running = true }
        extras = step === "windows" ? Math.max(0, here < 2 ? 3 - here : 0) : 0
    }
    // closing and opening one of them shows an animation
    function replay() { if (extras > 0) { blink.restart(); extras -= 1 } else { extras = 1; unblink.restart() } }
    Timer { id: blink; interval: 700; onTriggered: if (app.step === "windows") app.extras += 1 }
    Timer { id: unblink; interval: 1600; onTriggered: app.extras = 0 }
    Variants {
        model: Array.from({ length: app.extraCommand.length && app.extraLook ? app.extras : 0 }, (_, n) => n)
        Process { required property var modelData; command: app.extraCommand; running: true }
    }

    Variants {
        model: Array.from({ length: app.extraCommand.length ? 0 : app.extras }, (_, n) => n)
        SampleWindow { required property var modelData; kind: modelData; facts: app.facts }
    }
    property var facts: []
    Process {
        command: ["python3", Quickshell.shellPath("sysinfo.py")]
        running: app.extras > 0 && !app.extraCommand.length && !app.facts.length
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const got = JSON.parse(text), rows = [].concat(...got.sections.map(s => s.rows))
                    const find = (label, name) => { const r = rows.find(r => r[0].startsWith(name)); return r ? [[Lang.t(label), r[1]]] : [] }
                    app.facts = [[Lang.t("System"), got.name]].concat(find("Kernel", "Kernel"), find("Desktop", "Compositor"), find("Processor", "Processor"),
                        find("Memory", "Memory"), find("Graphics", "Graphics Processor"), find("Uptime", "Uptime"))
                } catch (e) { console.warn("sysinfo.py:", e) }
            }
        }
    }

    // ---- putting it together ----------------------------------------------------------------------
    function wanted() {
        return {
            "general.layout": c.layout, "general.gaps_in": c.gapsIn, "general.gaps_out": c.gapsOut,
            "decoration.rounding": c.rounding, "decoration.blur.enabled": c.blur, "decoration.blur.size": c.blurSize,
            "decoration.blur.passes": c.blurPasses, "decoration.shadow.enabled": c.shadow, "decoration.shadow.range": c.shadowRange,
            "animations.enabled": c.motion !== "off",
            "input.kb_layout": c.kb.map(k => k.layout).join(","), "input.kb_variant": kbVariants(), "input.kb_options": kbOptions(),
            "input.sensitivity": c.sensitivity, "input.accel_profile": c.accel, "input.follow_mouse": c.follow, "input.natural_scroll": c.natural,
            "input.touchpad.natural_scroll": c.padNatural, "input.touchpad.tap-to-click": c.padTap,
            "input.touchpad.disable_while_typing": c.padTyping, "misc.vrr": c.vrr,
            // on its own, HDR follows what a fullscreen app asks for
            "render.cm_auto_hdr": !info.monitors.some(m => m.hdr) ? info.options["render.cm_auto_hdr"]
                : !info.monitors.some(m => m.hdr && c.screens[m.name].hdr === "apps") ? 0 : info.options["render.cm_auto_hdr"] || 1
        }
    }
    function sameValue(a, b) { return a === b || typeof a === "number" && typeof b === "number" && Math.abs(a - b) < 1e-6 }
    function plan() {
        const o = info.options, old = info.settings
        const overrides = Object.assign({}, old.overrides ?? {}), original = Object.assign({}, old.original ?? {})
        const want = wanted()
        for (const k of Object.keys(want)) {
            if (o[k] === undefined || sameValue(o[k], want[k])) continue
            // same bookkeeping as the Settings window: remember what the config itself says
            const base = original[k] ?? o[k]
            if (base === want[k]) { delete overrides[k]; delete original[k] }
            else { overrides[k] = want[k]; original[k] = base }
        }

        const keys = {}
        for (const a of info.actions) {
            // group "media" and anything not shown keeps what it had
            const k = actions.some(x => x.id === a.id && x.group === a.group) ? keysOf(a) : c.keys[a.id] ?? standardKeys(a)
            if (k === false || !sameKeys(k, standardKeys(a))) keys[a.id] = k
        }
        // moves of our own shortcuts are in `keys` now
        const kb = Object.assign({ moves: {}, disabled: [], custom: [] }, old.keybinds ?? {})
        if (!handmade) {
            const mod = info.setup.mod ?? "SUPER"
            const was = info.actions.map(a => info.setup.keys?.[a.id] ?? a.keys.replace(/^SUPER/, mod)).filter(k => k)
            const moves = {}
            for (const from of Object.keys(kb.moves)) if (!was.some(k => sameKeys(k, from))) moves[from] = kb.moves[from]
            kb.moves = moves
            kb.disabled = kb.disabled.filter(d => !was.some(k => sameKeys(k, d)))
        }
        // the user's own, kept the way the Settings window does it
        kb.moves = Object.assign({}, kb.moves)
        kb.disabled = kb.disabled.slice()
        for (const b of info.ownBinds) {
            const now = c.mine[b.id]
            if (now === b.keys || now && b.keys && sameKeys(now, b.keys)) continue
            for (const k of Object.keys(kb.moves)) if (sameKeys(k, b.id)) delete kb.moves[k]
            kb.disabled = kb.disabled.filter(d => !sameKeys(d, b.id) && !(b.keys && sameKeys(d, b.keys)))
            if (!now) kb.disabled.push(b.id)
            else if (!sameKeys(now, b.id)) kb.moves[b.id] = now
        }

        const setup = {
            version: 1, machine: c.machine, mod: c.mod, windows: c.windows, keys: keys, borders: ownBorders() ? undefined : c.borders,
            autostart: { polkit: c.polkit, clipboard: c.clipboard, lock: c.lockLogin },
            canvas: { enabled: c.canvas, mode: c.canvasMode, hold: c.canvasHold, draw: c.canvasDraw, magnet: c.canvasMagnet, touch: c.canvasTouch && pad },
            swipe: c.swipe && !info.swipe
        }
        if (!c.borders) setup.borderColor = c.borderColor
        if (handmade && laptop) setup.media = true
        if (c.motion === "springy" || c.motion === "calm") setup.motion = c.motion
        const screens = monitorPlan()
        if (screens) setup.monitors = screens

        const shell = Object.assign({}, ShellConfig.saved)
        for (const k of barKeys.concat(["terminal", "browser", "files", "lockAfter", "screenOffAfter"])) {
            if (c[k] === ShellConfig.defaults[k]) delete shell[k]
            else shell[k] = c[k]
        }
        if (touched.wallpaper && !themesExternal && c.wallpaper !== wallpaperNow) shell.wallpaper = c.wallpaper

        const permissions = []
        if (c.allowBrightness && c.brightness) permissions.push("brightness")
        if (c.canvas && !info.canvas.input) permissions.push("input")
        if (c.autologin !== info.autologin.on) permissions.push(c.autologin ? "autologin" : "autologin-off")
        const settings = { overrides: overrides, original: original, keybinds: kb }
        return { lua: lua, theme: c.theme && c.theme !== themeShown ? c.theme : "", shell: shell, setup: setup, canvas: setup.canvas,
                 settings: settings, settingsLua: Format.luaFile(settings), permissions: permissions }
    }

    property var steps: ({})            // step id -> { state, note }
    property string outcome: ""         // "", "done" or "fail"
    property bool relogin: false
    readonly property var jobs: {
        const out = []
        if (c.allowBrightness && c.brightness || c.canvas && ready && !info.canvas.input || ready && c.autologin !== info.autologin.on) out.push(["permissions", Lang.t("Permission")])
        if (c.canvas && ready && !info.canvas.installed) out.push(["canvas", Lang.t("Infinite canvas")])
        out.push(["settings", Lang.t("Settings")])
        if (c.theme && c.theme !== themeShown) out.push(["theme", Lang.t("Theme")])
        return out
    }
    function apply() {
        steps = ({})
        outcome = ""
        go("apply")
        applier.payload = JSON.stringify(plan())
        applier.running = true
    }
    Process {
        id: applier
        property string payload: ""
        command: ["python3", Quickshell.shellPath("setup.py"), "apply"]
        stdinEnabled: true
        onStarted: { write(payload); stdinEnabled = false }
        stdout: SplitParser {
            onRead: line => {
                var m
                try { m = JSON.parse(line) } catch (e) { return }
                if (m.step === "end") { app.relogin = m.note === "relogin"; app.outcome = m.state; return }
                const next = Object.assign({}, app.steps)
                next[m.step === "install" ? "canvas" : m.step] = { state: m.state, note: m.note }       // only the canvas needs any here
                app.steps = next
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text) console.warn("setup.py:", text) }
        onExited: {
            stdinEnabled = true
            app.dress()
            if (app.outcome === "") app.outcome = "fail"
            if (app.outcome === "done") app.applied()
        }
    }

    // ---- fetching things -------------------------------------------------------------------------
    // Apps and the canvas are fetched when asked for, not at the end: their options come after.
    property var fetching: ({})          // "canvas", or an app's kind -> { busy, note }
    function fetched(what, state, note) {
        const next = Object.assign({}, fetching)
        next[what] = { busy: state === "busy", failed: state === "fail", note: note }
        fetching = next
    }
    function getApp(kind, offer) {
        if (getter.running) { say(Lang.t("One at a time")); return }
        getter.what = kind
        getter.offer = offer
        getter.command = ["python3", Quickshell.shellPath("setup.py"), "install"].concat(offer[4] ? ["--accept=" + offer[4][1]] : [], [offer[0]])
        fetched(kind, "busy", "")
        getter.running = true
    }
    function getYin() {
        if (getter.running) { say(Lang.t("One at a time")); return }
        getter.what = "yin"
        getter.command = ["python3", Quickshell.shellPath("setup.py"), "yin"]
        fetched("yin", "busy", "")
        getter.running = true
    }
    function getCanvas() {
        if (getter.running) { say(Lang.t("One at a time")); return }
        getter.what = "canvas"
        getter.command = ["python3", Quickshell.shellPath("setup.py"), "canvas"]
        fetched("canvas", "busy", "")
        getter.running = true
    }
    Process {
        id: getter
        property string what
        property var offer: []
        stdout: SplitParser {
            onRead: line => {
                var m
                try { m = JSON.parse(line) } catch (e) { return }
                if (m.step !== "end") {
                    app.fetched(getter.what, m.state === "done" && (getter.what === "canvas" || getter.what === "yin") && m.step === "install" ? "busy" : m.state, m.note)
                    return
                }
                const ok = !app.fetching[getter.what].failed
                const some = {}
                for (const k of ["apps", "canvas", "canvasNow", "yin"]) if (m[k]) some[k] = m[k]
                app.info = Object.assign({}, app.info, some)
                if (ok) app.pick(getter.what === "yin" ? "wallpaper" : getter.what, getter.what === "canvas" ? true : getter.what === "yin" ? "yin" : getter.offer[1])
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text) console.warn("setup.py:", text) }
        onExited: if (app.fetching[what]?.busy) app.fetched(what, "fail", Lang.t("Stopped"))
    }

    // ---- the way through -----------------------------------------------------------------------------
    readonly property var allSteps: [
        { id: "machine", label: Lang.t("Computer"), icon: app.laptop ? 0xF0322 : 0xF0379 },
        { id: "theme", label: Lang.t("Theme"), icon: 0xF03D8 },
        { id: "apps", label: Lang.t("Apps"), icon: 0xF003B },       // early: a terminal shows what the pages after it do
        { id: "bar", label: Lang.t("Bar"), icon: 0xF08C6 },
        { id: "windows", label: Lang.t("Windows"), icon: 0xF056E, hypr: true },
        { id: "canvas", label: Lang.t("Infinite canvas"), icon: 0xF06E4, hypr: true },
        { id: "keys", label: Lang.t("Shortcuts"), icon: 0xF0633, hypr: true },
        { id: "keyboard", label: Lang.t("Keyboard"), icon: 0xF030C, hypr: true },
        { id: "pointer", label: Lang.t("Mouse"), icon: 0xF037D, hypr: true },
        { id: "screens", label: Lang.t("Screens"), icon: 0xF037A, hypr: true },
        { id: "lock", label: Lang.t("Locking"), icon: 0xF033E },
        { id: "review", label: Lang.t("Review"), icon: 0xF012C }
    ]
    readonly property var flow: allSteps.filter(s => (!s.hypr || lua)
        && (s.id !== "screens" || ready && info.monitors.length > 0 && info.monitors.every(m => m.mirror === "none")))
    property string step: "welcome"
    readonly property int at: flow.findIndex(s => s.id === step)
    readonly property var here: flow[at] ?? null

    signal turned(int direction)

    // The "?" next to an option: its bubble opens when pointed at, and stays after a click
    property Item hint: null
    property bool hintKept: false
    property Item hintNext: null
    Timer { id: hintSoon; interval: 110; onTriggered: { app.hintKept = false; app.hint = app.hintNext } }
    Timer { id: hintLater; interval: 200; onTriggered: if (!app.hintKept) app.hint = null }
    function hintOver(item, over) {
        if (over) { hintLater.stop(); hintNext = item; if (hint && hint !== item) { hintKept = false; hint = item } else if (!hint) hintSoon.restart() }
        else if (hintNext === item) { hintSoon.stop(); hintLater.restart() }     // the next one may have been entered already
    }
    function hintClick(item) { hintSoon.stop(); hintLater.stop(); const again = hint === item && hintKept; hintKept = !again; hint = again ? null : item }
    function hintOff() { hintSoon.stop(); hintKept = false; hint = null }
    property string shop: ""            // the kind of app whose install menu is open
    function go(id) {
        if (id === step) return
        endCapture()
        const order = ["welcome"].concat(allSteps.map(s => s.id), ["apply"])
        const direction = order.indexOf(id) >= order.indexOf(step) ? 1 : -1
        step = id
        hintOff()
        shop = ""
        turned(direction)
        calm()
    }
    // the canvas isn't here and isn't on its way either
    readonly property bool skips: ready && step === "canvas" && !info.canvas.installed && !fetching.canvas?.busy
    function next() {
        if (!ready || step === "apply") return
        if (skips && c.canvas) pick("canvas", false)
        if (step === "review") apply()
        else if (step === "welcome") go(flow[0].id)
        else go(flow[Math.min(flow.length - 1, at + 1)].id)
    }
    function back() {
        if (step === "apply" || step === "welcome") return
        go(at > 0 ? flow[at - 1].id : "welcome")
    }
    // Closes for good: "skip" leaves everything as it was
    property bool leaving: false
    function close() {
        if (leaving || applier.running) return
        leaving = true
        endCapture()
        run(["python3", Quickshell.shellPath("setup.py"), "done"])
        extras = 0
        showBar(true)
        if (outcome !== "done") themeBack()
        if (dirty) run(["hyprctl", "reload"])
        quitter.start()
    }
    // Qt.quit() does nothing in Quickshell
    // out of sight, but not gone before what it is installing is
    Timer { id: quitter; interval: 900; repeat: true; onTriggered: if (!getter.running && !themer.running) goodbye.running = true }
    Process { id: goodbye; command: ["sh", "-c", "kill -TERM $PPID"] }

    function run(command) { Quickshell.execDetached({ command: command, environment: ShellConfig.appEnv }) }
    property string message: ""
    function say(text) { message = text; messageTimer.restart() }
    Timer { id: messageTimer; interval: 2600; onTriggered: app.message = "" }

    // For scripts and testing
    IpcHandler {
        target: "setup"
        function step(id: string): void { app.go(id) }
        function next(): void { app.next() }
        function back(): void { app.back() }
        function choose(json: string): void { const v = JSON.parse(json); for (const k of Object.keys(v)) app.pick(k, v[k]) }
        function state(): string { return JSON.stringify({ step: app.step, flow: app.flow.map(s => s.id), ready: app.ready, outcome: app.outcome, steps: app.steps, relogin: app.relogin, choices: app.c }) }
        function plan(): string { return JSON.stringify(app.plan()) }
        function close(): void { app.close() }
    }

    // ---- colours: the chosen theme's, gliding over when it changes ---------------------------------------
    QtObject {
        id: pal
        readonly property var from: app.themeDraft ?? app.themeEntry?.colors ?? Theme.colors
        property color base: Qt.color(from.barAccent ?? "#4e832c")
        property color tint: Qt.color(from.bgDark ?? "#101010")
        property color warm: Qt.color(from.hlTextBright ? "#" + from.hlTextBright : from.barAccent ?? "#a8d96f")
        property color text: Qt.color(from.textPrimary ?? "#ffffff")
        Behavior on base { ColorAnimation { duration: 450; easing.type: Easing.OutCubic } }
        Behavior on tint { ColorAnimation { duration: 450; easing.type: Easing.OutCubic } }
        Behavior on warm { ColorAnimation { duration: 450; easing.type: Easing.OutCubic } }
        Behavior on text { ColorAnimation { duration: 450; easing.type: Easing.OutCubic } }

        readonly property color accent: Qt.hsla(base.hslHue, Math.max(base.hslSaturation, 0.45), Math.max(base.hslLightness, 0.62), 1)
        readonly property color accentDeep: Qt.hsla(accent.hslHue, accent.hslSaturation, accent.hslLightness * 0.72, 1)
        readonly property color dim: a(text, 0.64)
        function lerp(a, b, t) { return a + (b - a) * t }
        readonly property color faint: a(text, 0.42)
        readonly property color room: Qt.hsla(tint.hslHue, Math.min(tint.hslSaturation, 0.45), 0.065, 1)
        readonly property color card: a(text, 0.055)
        readonly property color line: a(text, 0.09)
        readonly property color ink: Qt.darker(Qt.hsla(accent.hslHue, accent.hslSaturation, 0.2, 1), 1.8)     // on the accent
        readonly property color warn: Qt.hsla(0.11, 0.85, 0.66, 1)
        readonly property color bad: Qt.hsla(0.98, 0.85, 0.68, 1)
        readonly property color danger: "#ff2f3d"
        readonly property string font: "Inter"
        readonly property string icons: "JetBrainsMono Nerd Font"
        function a(col, v) { return Qt.rgba(col.r, col.g, col.b, v) }
        function mix(p, q, t) { return Qt.rgba(p.r + (q.r - p.r) * t, p.g + (q.g - p.g) * t, p.b + (q.b - p.b) * t, p.a + (q.a - p.a) * t) }
        function g(cp) { return String.fromCodePoint(cp) }
        function clamp(v) { return Math.max(0, Math.min(1, v)) }
    }

    // ---- the two surfaces ------------------------------------------------------------------------------------
    // The first and last page cover the screen, over a frosted still of it. The rest sit in a
    // panel at the side, which reserves its room so the real desktop stays in view next to it.
    readonly property var screen: {
        const name = ShellConfig.saved.monitor || startedOn
        return Quickshell.screens.find(s => s.name === name) ?? Quickshell.screens[0]
    }
    property string startedOn: ""
    Component.onDestruction: showBar(true)
    readonly property bool covering: step === "welcome" || step === "apply"
    readonly property bool docked: ready && !covering && !leaving
    readonly property bool asking: outcome === "" && (steps.permissions?.state === "busy" || steps.canvas?.note === "Waiting for your password") || Object.values(fetching).some(f => f.busy && f.note === "Waiting for your password")   // the password prompt needs the keyboard
    function calm() { hintOff(); if (covering) coverRest.forceActiveFocus(); else sideRest.forceActiveFocus() }
    function pressed(e, page) {
        e.accepted = true
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            if (step === "apply") { if (outcome === "done") close() }
            else next()
        }
        else if (e.key === Qt.Key_Escape || e.key === Qt.Key_Backspace) back()
        else if ((e.key === Qt.Key_Left || e.key === Qt.Key_Right) && page?.arrow) page.arrow(e.key === Qt.Key_Right ? 1 : -1)
        else e.accepted = false
    }

    component Light: ShaderEffect {
        id: lt
        property real time: 0
        property real ratio: width / Math.max(1, height)
        property real cover: 0.4
        property real gain: 1
        property bool alive: true
        property color base: pal.room
        property color light: pal.accent
        property color second: pal.mix(pal.accent, pal.warm, 0.7)
        fragmentShader: Qt.resolvedUrl("shaders/setupglow.frag.qsb")
        FrameAnimation { running: lt.alive && lt.visible; onTriggered: lt.time += Math.min(frameTime, 0.05) }
    }

    // The light behind the finish page's check mark, and what sets off the rest
    component Party: ShaderEffect {
        id: pt
        property Item source: null      // the check mark
        property var confetti: null
        property bool started: false
        readonly property bool on: started && app.step === "apply" && app.outcome === "done"
        property real age: 0
        property real hit: 0
        property point heart: Qt.point(0.5, 0.3)
        property size area: Qt.size(Math.max(1, width), Math.max(1, height))
        property color light: pal.accent
        property color second: pal.warm
        readonly property real surge: on ? 0.9 * Math.exp(-age * 1.8) + 0.3 * Math.min(1, age) : 0
        visible: on
        fragmentShader: Qt.resolvedUrl("shaders/reward.frag.qsb")
        function middle() { return source ? source.mapToItem(pt, source.width / 2, source.height / 2) : Qt.point(width / 2, height / 3) }
        function wave(count) {
            const m = middle()
            hit = 0
            confetti.fire(m.x, m.y, -90, 180, 0.75, count)
        }
        function start() { age = 0; started = true; wave(100) }
        FrameAnimation {
            running: pt.on
            onTriggered: {
                const dt = Math.min(frameTime, 0.05), was = pt.age
                pt.age += dt
                pt.hit += dt
                const m = pt.middle()
                pt.heart = Qt.point(m.x / pt.width, m.y / pt.height)
                for (const [when, side] of [[0.32, 0], [0.50, 1]])
                    if (was < when && pt.age >= when) pt.confetti.fire(side * pt.width, pt.height * 0.98, side ? -116 : -64, 19, 2.9, 80)
            }
        }
    }

    component Confetti: Item {
        id: cf
        readonly property real unit: height / 1080
        property var bits: []
        property int at: 0
        property int flying: 0
        enabled: false
        // from x, y towards an angle in degrees, give or take the spread
        function fire(x, y, angle, spread, power, count) {
            const tones = [pal.accent, pal.accent, pal.warm, Qt.lighter(pal.accent, 1.35), pal.text,
                Qt.hsla((pal.accent.hslHue + 0.12) % 1, 0.8, 0.68, 1), Qt.hsla((pal.accent.hslHue + 0.88) % 1, 0.8, 0.68, 1)]
            for (let i = 0; i < count && pool.count; i++) {
                const it = pool.itemAt(at)
                const a = (angle + (Math.random() * 2 - 1) * spread) * Math.PI / 180
                const v = (350 + 900 * Math.random()) * power * unit
                const kind = Math.random(), w = (10 + 8 * Math.random()) * unit
                it.width = w
                it.height = kind < 0.2 ? w : kind < 0.35 ? w * 2.6 : w * 1.5
                it.radius = kind < 0.2 ? w / 2 : 1.5 * unit
                it.color = tones[Math.floor(Math.random() * tones.length)]
                bits[at] = { x: x, y: y, vx: Math.cos(a) * v, vy: Math.sin(a) * v, turn: Math.random() * 360, spin: (Math.random() - 0.5) * 540,
                             flip: Math.random() * 6, roll: 5 + 9 * Math.random(), drag: 1.5 + 1.1 * Math.random(), left: 3 + 1.8 * Math.random() }
                at = (at + 1) % pool.count
            }
            flying = 1
        }
        Repeater {
            id: pool
            model: app.step === "apply" ? 260 : 0
            onCountChanged: { cf.bits = []; cf.at = 0; cf.flying = 0 }
            Rectangle { property real flip: 1; visible: false; antialiasing: true; transform: Scale { origin.y: height / 2; yScale: flip } }
        }
        FrameAnimation {
            running: cf.flying > 0
            onTriggered: {
                const dt = Math.min(frameTime, 0.05)
                let left = 0
                for (let i = 0; i < pool.count; i++) {
                    const b = cf.bits[i], it = b ? pool.itemAt(i) : null
                    if (!it) continue
                    b.left -= dt
                    if (b.left <= 0 || b.y > cf.height + 40) { it.visible = false; cf.bits[i] = null; continue }
                    const slow = Math.exp(-b.drag * dt)
                    b.vx *= slow
                    b.vy = b.vy * slow + 760 * cf.unit * dt
                    b.flip += b.roll * dt
                    b.turn += b.spin * dt * 0.6
                    b.x += (b.vx + Math.sin(b.flip * 0.55) * 55 * cf.unit) * dt
                    b.y += b.vy * dt
                    it.x = b.x - it.width / 2
                    it.y = b.y - it.height / 2
                    it.rotation = b.turn
                    it.flip = Math.cos(b.flip)
                    it.opacity = Math.min(1, b.left * 1.6)
                    it.visible = true
                    left++
                }
                cf.flying = left
            }
        }
    }

    // Pages take turns in two slots
    component Slot: Loader {
        id: slot
        property var host
        property int direction: 1
        property real enter: 0          // 0 -> 1, linear; each row takes its own part of it
        property real leave: 0
        width: slot.host?.width ?? 0
        height: slot.host?.height ?? 0
        opacity: 1 - leave
        visible: status === Loader.Ready && leave < 1
        enabled: !!slot.host && slot.host.front === slot && slot.host.filled
        transform: Translate { x: -46 * slot.direction * slot.leave * slot.leave }
        function show(page, dir) {
            leaveAnim.stop()
            direction = dir
            leave = 0
            enter = 0
            sourceComponent = null
            sourceComponent = page
            enterAnim.restart()
        }
        function hide(dir) { enterAnim.stop(); direction = dir; leaveAnim.restart() }
        // rows come in one after the other
        function part(order) {
            const t = pal.clamp((enter * 760 - Math.min(order, 8) * 42) / 400)
            return 1 - Math.pow(1 - t, 3)
        }
        NumberAnimation { id: enterAnim; target: slot; property: "enter"; from: 0; to: 1; duration: 760 }
        NumberAnimation { id: leaveAnim; target: slot; property: "leave"; to: 1; duration: 170; easing.type: Easing.OutQuad; onFinished: slot.sourceComponent = null }
    }
    component Pages: Item {
        id: slots
        property var known: ({})
        property bool second: false
        readonly property Loader front: second ? slotB : slotA
        property bool filled: false
        function turn(direction) {
            const mine = known[app.step] !== undefined
            if (filled) front.hide(direction)
            if (!mine) { filled = false; return }
            second = !second
            filled = true
            front.show(known[app.step], direction)
        }
        Connections { target: app; function onTurned(direction) { slots.turn(direction) } }
        Slot { id: slotA; host: slots }
        Slot { id: slotB; host: slots }
    }

    PanelWindow {
        id: cover
        screen: app.screen
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        visible: app.covering || frost.value > 0.004
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "gentoolarp-setup"
        WlrLayershell.keyboardFocus: app.covering && !app.leaving && !app.asking ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        // 0 = the desktop as it is, 1 = frosted over
        readonly property bool wanted: app.covering && !app.leaving && still.hasContent && (app.ready || app.fault !== "")
        Spring { id: frost; omega: cover.wanted ? 5.5 : 7; zeta: 1; target: cover.wanted ? 1 : 0 }

        ScreencopyView {
            id: still
            anchors.fill: parent
            captureSource: cover.visible && !side.visible && (app.settled || app.fault !== "") ? app.screen : null      // once the panel is out of the picture
            live: false
            opacity: pal.clamp(frost.value * 5)
            layer.enabled: true
            layer.smooth: true
            layer.textureSize: Qt.size(Math.round(width / 2), Math.round(height / 2))
            layer.effect: MultiEffect {
                autoPaddingEnabled: false
                blurEnabled: true
                blur: pal.clamp(frost.value)
                blurMax: 64
                blurMultiplier: 0.35
                saturation: 0.55 * pal.clamp(frost.value)
            }
        }
        Light { anchors.fill: parent; opacity: pal.clamp(frost.value); cover: 0.40; gain: 1.5 + party.surge }
        Party { id: party; anchors.fill: parent; opacity: pal.clamp(frost.value); confetti: confetti }

        FocusScope {
            id: big
            width: 1180
            height: 720
            anchors.centerIn: parent
            focus: true
            scale: Math.max(0.4, Math.min(1.5, cover.width / 1240, cover.height / 750)) * (0.96 + 0.04 * frost.value)
            opacity: pal.clamp(frost.value * 1.6 - 0.6)
            Item { id: coverRest; focus: true }
            Keys.onPressed: e => app.pressed(e, bigPages.front.item)
            MouseArea { anchors.centerIn: parent; width: cover.width / big.scale; height: cover.height / big.scale; onClicked: app.calm() }
            Pages {
                id: bigPages
                x: 56
                y: 84
                width: parent.width - 112
                height: 560
                known: ({ welcome: welcomePage, apply: applyPage })
                Component.onCompleted: turn(1)
            }
            Text {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                visible: app.fault !== ""
                text: app.fault
                font.family: pal.font
                font.pixelSize: 15
                color: pal.bad
            }
        }
        Confetti { id: confetti; anchors.fill: parent; opacity: pal.clamp(frost.value) }
    }

    PanelWindow {
        id: side
        readonly property real zoom: Math.max(0.5, Math.min(app.screen.height / 1120, app.screen.width * 0.46 / 560, 1.4))
        readonly property int panelWidth: Math.round(560 * zoom)
        property bool roaming: false        // the pointer went over to the desktop
        screen: app.screen
        anchors { top: true; bottom: true; left: true }
        // wider than the panel: help bubbles come out over the desktop
        readonly property real bubbleWidth: Math.min(320 * zoom, app.screen.width - panelWidth - 12 - 50 * zoom)
        implicitWidth: Math.min(app.screen.width, panelWidth + 12 + Math.round(60 * zoom + bubbleWidth))
        exclusiveZone: app.docked ? panelWidth + 12 : 0
        color: "transparent"
        visible: app.docked || dock.value > 0.004
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "gentoolarp-setup-side"
        WlrLayershell.keyboardFocus: !app.docked ? WlrKeyboardFocus.None : roaming && app.capturing === null ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive
        mask: Region { item: glass }
        // asked for by the window itself, so that no config or reload can lose it
        BackgroundEffect.blurRegion: app.c.blur === false ? null : frosted
        Region {
            id: frosted
            item: glass
            radius: glass.radius
            Region { x: bubble.soft.x; y: bubble.soft.y; width: bubble.soft.width; height: bubble.soft.height; radius: Math.round(bubble.corner) }
        }
        Spring { id: dock; omega: 9; zeta: 0.92; target: app.docked ? 1 : 0 }

        ClippingRectangle {
            id: glass
            x: 12 - (side.panelWidth + 40) * (1 - dock.value)
            y: 12
            width: side.panelWidth
            height: parent.height - 24
            radius: 26 * side.zoom
            // with little or no blur the desktop would show through the text
            readonly property real softness: app.c.blur === false ? 0 : (app.c.blurSize ?? 8) * Math.pow(2, app.c.blurPasses ?? 4)
            color: pal.a(pal.room, softness === 0 ? 0.93 : softness < 24 ? 0.78 : softness < 48 ? 0.68 : 0.60)
            Behavior on color { ColorAnimation { duration: 300 } }
            border.width: 1
            border.color: pal.a(pal.text, 0.16)
            HoverHandler { onHoveredChanged: side.roaming = !hovered }
            Light { anchors.fill: parent; cover: 0; gain: 0.62; alive: app.docked }

            FocusScope {
                id: stage
                width: 560
                height: glass.height / side.zoom
                scale: side.zoom
                transformOrigin: Item.TopLeft
                focus: true
                Item { id: sideRest; focus: true }
                Keys.onPressed: e => app.pressed(e, sidePages.front.item)
                MouseArea { anchors.fill: parent; onClicked: { app.endCapture(); app.calm() } }

                Item {
                    id: capturer
                    Keys.onPressed: e => {
                        e.accepted = true
                        if (app.capturing === null) return
                        const mods = Format.modsOf(e.modifiers)
                        const modKeys = [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R,
                                         Qt.Key_AltGr, Qt.Key_Hyper_L, Qt.Key_Hyper_R, Qt.Key_CapsLock, Qt.Key_NumLock]
                        if (modKeys.indexOf(e.key) >= 0) { app.heldMods = mods; return }
                        if (e.key === Qt.Key_Escape && mods.length === 0) { app.endCapture(); return }
                        const name = Format.keyName(e)
                        if (!name) return
                        const target = app.capturing
                        app.endCapture()
                        app.assign(target, mods.concat([name]).join(" + "))
                    }
                    Keys.onReleased: e => { e.accepted = true; app.heldMods = Format.modsOf(e.modifiers) }
                    onActiveFocusChanged: if (!activeFocus && app.capturing !== null) app.endCapture()
                }

                // ---- where you are ----
                Row {
                    id: lights
                    x: 28 - 3
                    y: 20
                    height: 24
                    spacing: 1
                    Repeater {
                        model: app.flow
                        Item {
                            id: light
                            required property var modelData
                            required property int index
                            readonly property bool now: index === app.at
                            width: 14 + 16 * Math.max(0, grow.value)
                            height: 24
                            Spring { id: grow; omega: 17; zeta: 0.72; target: light.now ? 1 : 0 }
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 6
                                height: 8
                                radius: 4
                                color: light.now || light.index < app.at ? pal.accent : pal.text
                                opacity: light.now ? 1 : light.index < app.at ? 0.55 : lm.containsMouse ? 0.6 : 0.24
                                scale: lm.containsMouse && !light.now ? 1.3 : 1
                                Behavior on scale { NumberAnimation { duration: 140 } }
                                Behavior on opacity { NumberAnimation { duration: 200 } }
                                layer.enabled: light.now
                                layer.effect: MultiEffect { shadowEnabled: true; shadowColor: pal.accent; shadowBlur: 1; shadowOpacity: 0.8; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
                            }
                            MouseArea { id: lm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: app.go(light.modelData.id) }
                        }
                    }
                }

                Pages {
                    id: sidePages
                    x: 28
                    y: 58
                    width: 504
                    height: stage.height - 58 - 88
                    known: ({ machine: machinePage, theme: themePage, windows: windowsPage, canvas: canvasPage, bar: barPage,
                        keyboard: keyboardPage, pointer: pointerPage, screens: screensPage, keys: keysPage, apps: appsPage, lock: lockPage, review: reviewPage })
                }

                // ---- bottom row ----
                Item {
                    x: 28
                    y: stage.height - 66
                    width: 504
                    height: 44
                    Btn { glyph: 0xF0141; text: Lang.t("Back"); anchors.verticalCenter: parent.verticalCenter; onClicked: app.back() }
                    Btn {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        primary: true
                        text: app.step === "review" ? Lang.t("Apply") : app.skips ? Lang.t("Skip") : Lang.t("Next")
                        onClicked: app.next()
                    }
                }

                // ---- messages ----
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: stage.height - 63 + 8 * (1 - opacity)
                    width: note.implicitWidth + 32
                    height: 38
                    radius: 19
                    color: pal.a(Qt.darker(pal.room, 1.3), 0.94)
                    border.width: 1
                    border.color: pal.a(pal.warn, 0.5)
                    opacity: app.message !== "" ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: 180 } }
                    Text {
                        id: note
                        property string kept: ""
                        Connections { target: app; function onMessageChanged() { if (app.message) note.kept = app.message } }
                        anchors.centerIn: parent
                        text: kept
                        font.family: pal.font
                        font.pixelSize: 13
                        color: pal.text
                    }
                }
            }
        }

        Item {
            id: bubble
            readonly property real z1: side.zoom
            readonly property bool on: app.hint !== null && app.docked
            property string title
            property var lines: []
            property Item owner: null       // the "?" it belongs to, also while it goes back in
            readonly property real ink: pal.clamp(well.value / 0.05)
            property real spotX: 0
            property real spotTo: 0
            property real time: 0
            readonly property real grown: well.value
            readonly property real g: Math.max(0, well.value)
            // the finished box
            readonly property real fullW: side.bubbleWidth
            readonly property real fullX: side.panelWidth + 12 + 26 * z1 + fullW / 2
            // and what there is of it so far: it starts as the "?" itself
            readonly property real halfW: pal.lerp(9 * z1, fullW / 2, g)
            readonly property real halfH: pal.lerp(9 * z1, tall.value / 2, Math.min(1.06, g * (0.75 + 0.25 * g)))
            readonly property real boxX: pal.lerp(spotX, fullX, g)
            readonly property real boxY: pal.lerp(spotY.value, midY.value, g)
            readonly property real corner: Math.min(halfW, halfH, 22 * z1)
            anchors.fill: parent
            visible: well.value > 0.004 || on
            Connections {
                target: app
                function onHintChanged() {
                    const h = app.hint
                    if (!h) return
                    const p = h.mapToItem(bubble, h.width / 2, h.height / 2)
                    bubble.owner = h
                    bubble.spotX = p.x
                    bubble.spotTo = p.y
                    bubble.title = h.title
                    bubble.lines = h.lines
                    if (well.value < 0.05) { spotY.snap(); tall.snap(); midY.snap() }
                    reading.restart()
                }
            }
            Spring { id: well; omega: bubble.on ? 15 : 18; zeta: bubble.on ? 0.66 : 1; target: bubble.on ? 1 : 0 }
            Spring { id: spotY; omega: 24; zeta: 0.8; target: bubble.spotTo }
            Spring { id: tall; omega: 18; zeta: 0.72; target: words.implicitHeight * bubble.z1 + 40 * bubble.z1 }
            Spring { id: midY; omega: 17; zeta: 0.68; target: Math.max(tall.target / 2 + 14, Math.min(bubble.height - tall.target / 2 - 14, bubble.spotTo + 6 * bubble.z1)) }
            // The blur behind it reaches the screen before the picture does: only blur where the
            // glass has been for a few frames, or it would stick out while moving
            property rect soft
            property var been: []
            function settle() {
                const inset = 1.5 + 2 * drop.stir * z1
                // going in, it is the picture that is early: keep well inside of it
                const early = on ? 0 : Math.abs(Math.min(0, well.velocity)) * 0.06
                been = been.concat([[boxX - halfW + inset, boxY - halfH + inset + early * tall.value / 2, boxX + halfW - inset - early * (fullX + fullW / 2 - spotX), boxY + halfH - inset - early * tall.value / 2]]).slice(-4)
                const x = Math.ceil(Math.max(...been.map(b => b[0]))), y = Math.ceil(Math.max(...been.map(b => b[1])))
                soft = Qt.rect(x, y, Math.max(0, Math.floor(Math.min(...been.map(b => b[2]))) - x), Math.max(0, Math.floor(Math.min(...been.map(b => b[3]))) - y))
            }
            onVisibleChanged: if (!visible) { been = []; soft = Qt.rect(0, 0, 0, 0) }
            FrameAnimation { running: bubble.visible; onTriggered: { bubble.time += Math.min(frameTime, 0.05); bubble.settle() } }

            ShaderEffect {
                id: drop
                opacity: bubble.ink
                x: side.panelWidth - 96 * bubble.z1
                width: parent.width - x
                height: parent.height
                property real time: bubble.time
                property real unit: bubble.z1
                property real corner: bubble.corner
                property real dotSize: 10 * bubble.z1
                property real stir: Math.min(1.5, Math.abs(well.velocity) * 0.16 + Math.abs(midY.velocity) * 0.001)
                // nearly solid while it moves, when the blur can't keep up
                property real solid: app.c.blur === false ? 0.95 : 0.74 + 0.22 * Math.min(1, Math.abs(well.velocity) * 0.6 + Math.abs(midY.velocity) * 0.006)
                property size area: Qt.size(width, height)
                property point spot: Qt.point(bubble.spotX - x, spotY.value)
                property vector4d box: Qt.vector4d(bubble.boxX - x, bubble.boxY, bubble.halfW, bubble.halfH)
                property color room: pal.room
                property color light: pal.accent
                property color second: pal.mix(pal.accent, pal.warm, 0.7)
                fragmentShader: Qt.resolvedUrl("shaders/bubble.frag.qsb")
            }
            Text {
                x: bubble.spotX - width / 2
                y: spotY.value - height / 2
                opacity: bubble.ink
                text: "?"
                font.family: pal.font
                font.pixelSize: 13 * bubble.z1
                font.weight: Font.Bold
                color: pal.ink
            }
            Item {
                // sits in the finished box; only the part that has grown shows
                x: bubble.boxX - bubble.halfW
                y: bubble.boxY - bubble.halfH
                width: bubble.halfW * 2
                height: bubble.halfH * 2
                clip: true
                opacity: bubble.on ? pal.clamp(bubble.g * 2.2 - 1.1) : pal.clamp(bubble.g * 3.4 - 2.4)     // gone before the box gets too small for it
                Column {
                    id: words
                    property real come: 1
                    function part(i) { const t = pal.clamp(come * 1.6 - i * 0.16); return 1 - Math.pow(1 - t, 3) }
                    x: (parent.width - bubble.fullW) / 2 + 22 * bubble.z1
                    y: 18 * bubble.z1
                    width: bubble.fullW / bubble.z1 - 44
                    scale: bubble.z1
                    transformOrigin: Item.TopLeft
                    spacing: 8
                    Text {
                        width: parent.width
                        text: bubble.title
                        wrapMode: Text.Wrap
                        opacity: words.part(0)
                        transform: Translate { x: 14 * (1 - words.part(0)) }
                        font.family: pal.font
                        font.pixelSize: 17
                        font.weight: Font.Bold
                        color: pal.text
                    }
                    Repeater {
                        model: bubble.lines
                        Text {
                            required property var modelData
                            required property int index
                            readonly property bool named: typeof modelData !== "string"
                            width: words.width
                            wrapMode: Text.Wrap
                            textFormat: Text.StyledText
                            text: named ? "<b><font color=\"" + pal.accent + "\">" + modelData[0] + "</font></b>&nbsp; " + modelData[1] : modelData
                            opacity: words.part(index + 1)
                            transform: Translate { x: 14 * (1 - words.part(index + 1)) }
                            lineHeight: 1.12
                            font.family: pal.font
                            font.pixelSize: 14
                            color: pal.a(pal.text, 0.82)
                        }
                    }
                }
                NumberAnimation { id: reading; target: words; property: "come"; from: 0; to: 1; duration: 620 }
            }
        }
    }

    // ==== pages ===================================================================================================

    // Rows of a page rise into place one after the other
    component Rise: Item {
        id: rise
        property int order: 0
        readonly property var slot: { let p = parent; while (p && p.part === undefined) p = p.parent; return p }
        readonly property real t: slot ? slot.part(order) : 1
        default property alias inside: riseBody.data
        width: parent.width
        implicitHeight: riseBody.childrenRect.height
        visible: true
        Item {
            id: riseBody
            width: parent.width
            height: parent.height
            opacity: rise.t
            transform: Translate { x: 54 * (rise.slot?.direction ?? 1) * (1 - rise.t) }
        }
    }
    component Title: Rise {
        id: title
        property string text
        property string sub
        property var help: []
        height: sub ? 74 : 54
        Hint { anchors.right: parent.right; y: -4; awake: true; title: title.text; lines: title.help }
        Text {
            text: title.text
            font.family: pal.font
            font.pixelSize: 32
            font.weight: Font.Bold
            font.letterSpacing: -0.6
            color: pal.text
        }
        Text {
            y: 44
            width: parent.width
            visible: title.sub !== ""
            text: title.sub
            elide: Text.ElideRight
            font.family: pal.font
            font.pixelSize: 14
            color: pal.dim
        }
    }
    component Head: Text {
        font.family: pal.font
        font.pixelSize: 11
        font.weight: Font.Bold
        font.letterSpacing: 1.2
        font.capitalization: Font.AllUppercase
        color: pal.a(pal.accent, 0.95)
    }

    Component {
        id: welcomePage
        Item {
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 40
                width: parent.width
                Rise {
                    order: 0
                    height: 200
                    Item {
                        id: mark
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 170
                        height: 170
                        property real bob: 0
                        SequentialAnimation on bob {
                            loops: Animation.Infinite
                            NumberAnimation { to: 1; duration: 2600; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 0; duration: 2600; easing.type: Easing.InOutSine }
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 130; height: 130; radius: 65
                            color: pal.accent
                            opacity: 0.34 + 0.14 * mark.bob
                            layer.enabled: true
                            layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 64; autoPaddingEnabled: true }
                        }
                        Image {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -6 * mark.bob
                            width: 136
                            height: 136
                            visible: Distro.picture !== ""
                            source: Distro.portrait
                            sourceSize.width: 320
                            fillMode: Image.PreserveAspectFit
                            mipmap: true
                        }
                        Text {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -6 * mark.bob
                            visible: Distro.picture === ""
                            text: Distro.glyph
                            font.family: pal.icons
                            font.pixelSize: 110
                            color: pal.text
                        }
                    }
                }
                Rise {
                    order: 2
                    height: 62
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Lang.t("Hi ") + (app.info?.name ?? "")
                        font.family: pal.font
                        font.pixelSize: 46
                        font.weight: Font.Bold
                        font.letterSpacing: -1.2
                        color: pal.text
                    }
                }
                Rise {
                    order: 4
                    height: 78
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 7
                        Text { text: Lang.t("welcome to the gentoolarp dotfiles brother"); font.family: pal.font; font.pixelSize: 17; color: pal.a(pal.text, 0.8) }
                        // a picture, so that it shows without an emoji font too
                        Image { y: -1; height: 24; width: 24; source: Qt.resolvedUrl("media/devil.png"); fillMode: Image.PreserveAspectFit; mipmap: true }
                    }
                }
                Rise {
                    order: 5
                    height: 66
                    visible: app.ready
                    Choice { anchors.horizontalCenter: parent.horizontalCenter; fit: 720; options: Lang.all; value: app.c.language; onPicked: v => app.pick("language", v) }
                }
                Rise {
                    order: 6
                    height: 60
                    Btn { anchors.horizontalCenter: parent.horizontalCenter; big: true; primary: true; text: Lang.t("Start setup"); onClicked: app.next() }
                }
                Rise {
                    order: 9
                    height: 60
                    Btn {
                        id: skip
                        property bool sure: false
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 14
                        quiet: true
                        text: sure ? Lang.t("Skip setup?") : Lang.t("Skip")
                        onClicked: { if (sure) app.close(); else { sure = true; unsure.restart() } }
                        Timer { id: unsure; interval: 3000; onTriggered: skip.sure = false }
                    }
                }
            }
        }
    }

    Component {
        id: machinePage
        Item {
            function arrow(d) { choose(d > 0 ? "desktop" : "laptop") }
            function choose(kind) { app.pick("machine", kind); app.suggestFor(kind) }
            Column {
                width: parent.width
                spacing: 18
                Title { text: Lang.t("Laptop or desktop?"); help: [[Lang.t("Laptop"), Lang.t("Adds a battery to the bar, the volume and brightness keys, and touchpad options.")], [Lang.t("Desktop"), Lang.t("Leaves those out.")]]; sub: app.info.machine.model ? Lang.t("Looks like a ") + app.info.machine.model : "" }
                Rise {
                    order: 2
                    height: 170
                    Row {
                        spacing: 14
                        Tile { width: 245; height: 170; glyph: 0xF0322; text: Lang.t("Laptop"); on: app.laptop; onClicked: choose("laptop") }
                        Tile { width: 245; height: 170; glyph: 0xF0379; text: Lang.t("Desktop"); on: !app.laptop; onClicked: choose("desktop") }
                    }
                }
            }
        }
    }

    Component {
        id: themePage
        Item {
            id: themePageItem
            readonly property var yin: app.info?.yin ?? ({})
            readonly property var get: app.fetching.yin ?? null
            readonly property bool wantsYin: app.c.wallpaper === "yin" && !yin.installed
            readonly property bool couldYin: app.c.wallpaper === "shell"
            readonly property bool small: studio.mode !== "grid"
            function arrow(d) {
                const n = app.themes.length, i = app.themes.findIndex(t => t.name === app.c.theme)
                if (n && studio.mode === "grid") app.pick("theme", app.themes[(i + d + n) % n].name)
            }
            Title { id: themeTitle; text: Lang.t("Pick a theme"); help: [Lang.t("The wallpaper, and the colours of the bar, menus and lock screen."), [Lang.t("Your own"), Lang.t("Takes any picture or video and matches the colours to it. You can fine-tune each one with the pencil.")]] }
            Rise {
                order: 2
                y: 72
                height: themePageItem.height - y - (foot.visible ? foot.height + 12 : 0)
                Flickable {
                    id: shelf
                    width: parent.width
                    height: parent.height
                    clip: true
                    contentHeight: studio.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    ThemeStudio {
                        id: studio
                        width: shelf.width - 8
                        x: 2
                        ui: pal
                        room: shelf.height
                        themes: app.themes
                        current: app.c.theme
                        busy: app.themeBusy
                        onPicked: name => app.pick("theme", name)
                        onChanged: name => app.listThemes()
                        onDraftChanged: app.themeDraft = draft
                        onModeChanged: shelf.contentY = 0
                        Component.onDestruction: app.themeDraft = null
                    }
                }
            }
            // who shows it; hidden while a theme is being made
            Column {
                id: foot
                visible: !themePageItem.small && !app.themesExternal
                anchors.bottom: parent.bottom
                width: parent.width
                spacing: 7
                Rise {
                    order: 4
                    height: 78
                    visible: themePageItem.wantsYin || themePageItem.couldYin
                    Rectangle {
                        width: parent.width
                        height: 78
                        radius: 20
                        color: pal.a(pal.text, 0.06)
                        border.width: 1
                        border.color: pal.line
                        Column {
                            x: 20
                            width: parent.width - 150
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Text { text: themePageItem.couldYin ? Lang.t("yin is much lighter") : Lang.t("yin, by ") + (themePageItem.yin.author ?? ""); font.family: pal.font; font.pixelSize: 15; font.weight: Font.DemiBold; color: pal.text }
                            Text {
                                textFormat: Text.PlainText
                                readonly property bool link: !themePageItem.couldYin && !themePageItem.get && !!themePageItem.yin.fixable && !themePageItem.yin.why
                                width: parent.width
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                text: themePageItem.get && !themePageItem.yin.installed ? Lang.said(themePageItem.get.note) || Lang.t("Starting") : themePageItem.couldYin ? Lang.t("About half the CPU and memory") : link ? "github.com" : themePageItem.yin.why ?? ""
                                font.family: pal.font
                                font.pixelSize: 13
                                font.underline: link && yinLink.containsMouse
                                color: themePageItem.get?.failed || themePageItem.wantsYin && !themePageItem.yin.fixable ? pal.warn : link ? pal.accent : pal.dim
                                MouseArea { id: yinLink; anchors.fill: parent; enabled: parent.link; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: app.run(["xdg-open", themePageItem.yin.url]) }
                            }
                        }
                        Btn {
                            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
                            primary: true
                            enabled: (themePageItem.couldYin || !!themePageItem.yin.fixable) && !themePageItem.get?.busy
                            opacity: enabled ? 1 : 0.5
                            text: themePageItem.get?.busy ? Lang.t("Fetching") : themePageItem.get?.failed ? Lang.t("Try again") : themePageItem.couldYin ? Lang.t("Use yin") : Lang.t("Fetch")
                            // nothing to ask when it takes no other packages
                            onClicked: {
                                const asked = !themePageItem.couldYin
                                app.pick("wallpaper", "yin")
                                if (themePageItem.yin.installed || !themePageItem.yin.fixable) return
                                if (asked || !themePageItem.yin.why) app.getYin()
                            }
                        }
                    }
                }
                Rise {
                    order: 5
                    height: 48
                    Opt {
                        label: Lang.t("Shown by")
                        help: [Lang.t("What puts the wallpaper on the screen."), [Lang.t("Built-in"), Lang.t("Part of the shell. Nothing to install, but it takes about twice the CPU and memory.")], ["yin", Lang.t("A small separate player, much lighter. It is fetched from its author, patched for this shell and built here.")], [Lang.t("Something else"), Lang.t("Your own wallpaper stays and only the colours change.")]]
                        Choice { fit: 330; options: [["shell", Lang.t("Built-in")], ["yin", "yin"], ["off", Lang.t("Something else")]]; value: app.c.wallpaper; onPicked: v => app.pick("wallpaper", v) }
                    }
                }
            }
        }
    }

    Component {
        id: windowsPage
        Item {
            readonly property var looks: [
                [Lang.t("Soft"), { gapsOut: 20, gapsIn: 5, rounding: 22, blur: true, shadow: true, blurSize: 8, blurPasses: app.laptop ? 2 : 4, shadowRange: 20 }],
                [Lang.t("Compact"), { gapsOut: 6, gapsIn: 3, rounding: 10, blur: true, shadow: true, blurSize: 6, blurPasses: 2, shadowRange: 10 }],
                [Lang.t("Plain"), { gapsOut: 0, gapsIn: 0, rounding: 0, blur: false, shadow: false }]
            ]
            readonly property string look: looks.find(l => ["gapsOut", "gapsIn", "rounding", "blur", "shadow"].every(k => app.c[k] === l[1][k]))?.[0] ?? ""
            function wear(name) { const l = looks.find(x => x[0] === name)[1]; for (const k of Object.keys(l)) app.touched[k] = true; app.set(l) }
            Column {
                width: parent.width
                spacing: 7
                Title { text: Lang.t("Windows") }
                Rise { order: 1; height: 48; Opt { label: Lang.t("Tiling"); help: [["Dwindle", Lang.t("Each new window splits the last one in half.")], ["Master", Lang.t("One big window, the others stacked beside it.")], [Lang.t("Scrolling"), Lang.t("Windows side by side in a long row you scroll along.")]]; Choice { options: [["dwindle", "Dwindle"], ["master", "Master"], ["scrolling", Lang.t("Scrolling")]]; value: app.c.layout; onPicked: v => app.pick("layout", v) } } }
                Rise { order: 2; height: 48; Opt { label: Lang.t("Look"); help: [Lang.t("Sets gaps, corners, blur and shadows in one go. You can still change each of them below.")]; Choice { options: looks.map(l => [l[0], l[0]]); value: look; onPicked: v => wear(v) } } }
                Rise { order: 3; height: 48; Opt { label: Lang.t("Gaps"); help: [Lang.t("The space around and between windows.")]; Slider { to: 40; value: app.c.gapsOut; onMoved: v => { app.pick("gapsOut", v); app.pick("gapsIn", Math.round(v * 0.25)) } } } }
                Rise { order: 4; height: 48; Opt { label: Lang.t("Corners"); help: [Lang.t("How round the corners of windows are.")]; Slider { to: 32; value: app.c.rounding; onMoved: v => app.pick("rounding", v) } } }
                Rise { order: 5; height: 48; Opt { label: Lang.t("Blur"); help: [Lang.t("Frosts what is behind see-through windows, the bar and menus. Costs a little graphics power.")]; Switch { on: app.c.blur; onToggled: app.pick("blur", !app.c.blur) } } }
                Rise { order: 6; height: 48; Opt { label: Lang.t("Shadows"); help: [Lang.t("A soft shadow around windows, so they stand out from what is behind.")]; Switch { on: app.c.shadow; onToggled: app.pick("shadow", !app.c.shadow) } } }
                Rise {
                    order: 7
                    height: 48
                    Opt {
                        label: Lang.t("Window animations")
                        help: [[Lang.t("Bouncy"), Lang.t("Windows spring into place.")], [Lang.t("Fast"), Lang.t("Short and straight, no bounce.")], [Lang.t("Off"), Lang.t("Windows just appear.")]]
                        Choice {
options: (app.fresh ? [] : [["keep", Lang.t("As they are")]]).concat([["springy", Lang.t("Bouncy")], ["calm", Lang.t("Fast")], ["off", Lang.t("Off")]])
                            value: app.c.motion
                            onPicked: v => { app.pick("motion", v); app.replay() }
                        }
                    }
                }
                Rise {
                    id: paint
                    order: 8
                    height: 48 + 176 * unroll.value
                    Spring { id: unroll; omega: 15; zeta: 0.9; target: app.c.borders ? 0 : 1; Component.onCompleted: snap() }
                    Rectangle {
                        width: parent.width
                        height: parent.height
                        radius: 15
                        clip: true
                        color: pal.a(pal.text, ph.hovered ? 0.075 : 0.05)
                        HoverHandler { id: ph }
                        Text { x: 18; height: 48; verticalAlignment: Text.AlignVCenter; text: Lang.t("Borders follow the theme"); font.family: pal.font; font.pixelSize: 14; color: pal.text }
                        Hint { anchors.right: parent.right; awake: ph.hovered; title: Lang.t("Borders follow the theme"); lines: [Lang.t("The line around the active window takes the theme's colour. Turn it off to pick your own.")] }
                        Switch { x: parent.width - width - 40; y: 10; on: app.c.borders; onToggled: app.pick("borders", !app.c.borders) }
                        ColorWheel {
                            ui: pal
                            y: 50
                            width: parent.width
                            opacity: pal.clamp(unroll.value * 1.5 - 0.5)
                            visible: opacity > 0.01
                            enabled: !app.c.borders
                            hex: app.c.borderColor
                            onPicked: v => app.pick("borderColor", v)
                        }
                    }
                }
            }
        }
    }

    Component {
        id: canvasPage
        Item {
            id: page
            readonly property var cv: app.info.canvas
            // the keys as they will be, in words
            readonly property string hold: words(app.c.canvasHold)
            readonly property string drag: words(app.info.own.canvas && app.info.canvasNow?.drag || app.c.mod)
            readonly property string touchHold: app.info.own.canvas && app.info.canvasNow?.touchHold ? words(app.info.canvasNow.touchHold) : hold
            readonly property string flip: { app.c; const a = app.actions.find(x => x.id === "canvas"), k = a && app.keysOf(a); return k ? Lang.keys(Format.prettyKeys(k)).join(" + ") : "" }
            function words(mods) { return mods.split(/[ +]+/).map(m => m[0] + m.slice(1).toLowerCase()).join(" + ") }
            readonly property var get: app.fetching.canvas ?? null
            readonly property bool can: cv.installed
            function arrow(d) { if (can) choose(d < 0) }
            function choose(on) { app.pick("canvas", on) }
            Column {
                width: parent.width
                spacing: 7
                Title { text: Lang.t("Infinite canvas?"); help: [Lang.t("Your desktop goes on past the edges of the screen. Windows lie on one big surface that you move around on and zoom in and out of.")] }
                Rise {
                    order: 2
                    height: 126
                    visible: can
                    Row {
                        spacing: 14
                        Tile { width: 245; height: 112; glyph: 0xF06E4; text: Lang.t("Yes"); on: app.c.canvas; onClicked: choose(true) }
                        Tile { width: 245; height: 112; glyph: 0xF056E; text: Lang.t("No"); on: !app.c.canvas; onClicked: choose(false) }
                    }
                }
                Rise {
                    order: 3
                    height: reel.height + 5
                    ClippingRectangle {
                        id: reel
                        // the options come first when the screen is small
                        readonly property real room: page.height - 82 - (can ? 133 : 130) - (can && app.c.canvas ? more.implicitHeight + 14 : 0)
                        width: parent.width
                        height: room < 90 ? 0 : Math.min(283, room)
                        visible: height > 0
                        Behavior on height { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                        radius: 18
                        color: pal.a(pal.text, 0.05)
                        // a recording of the real thing
                        VideoOutput { id: film; anchors.fill: parent; fillMode: VideoOutput.PreserveAspectCrop }
                        MediaPlayer { source: Qt.resolvedUrl("media/canvas.webm"); videoOutput: film; loops: MediaPlayer.Infinite; Component.onCompleted: play() }
                        Rectangle { anchors.fill: parent; radius: 18; color: "transparent"; border.width: 1; border.color: pal.a(pal.text, 0.14) }
                    }
                }
                // whose work it is
                Rise {
                    order: 4
                    height: 24
                    visible: can
                    Text {
                        x: 2
                        text: Lang.t("Made by ") + cv.author
                        font.family: pal.font
                        font.pixelSize: 13
                        font.underline: creditMouse.containsMouse
                        color: creditMouse.containsMouse ? pal.accent : pal.dim
                        MouseArea { id: creditMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: app.run(["xdg-open", cv.url]) }
                    }
                }
                // not here yet: fetched from its author first, the options come after
                Rise {
                    order: 4
                    height: 84
                    visible: !can
                    Rectangle {
                        width: parent.width
                        height: 84
                        radius: 20
                        color: pal.a(pal.text, 0.06)
                        border.width: 1
                        border.color: pal.line
                        Column {
                            x: 20
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Text { text: Lang.t("Made by ") + cv.author; font.family: pal.font; font.pixelSize: 16; font.weight: Font.DemiBold; color: pal.text }
                            Text {
                                text: cv.url.replace("https://", "").split("/")[0]
                                font.family: pal.font
                                font.pixelSize: 13
                                font.underline: linkMouse.containsMouse
                                color: pal.accent
                                MouseArea { id: linkMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: app.run(["xdg-open", cv.url]) }
                            }
                        }
                        Btn {
                            anchors.right: parent.right
                            anchors.rightMargin: 18
                            anchors.verticalCenter: parent.verticalCenter
                            primary: true
                            enabled: cv.fixable && !page.get?.busy
                            opacity: enabled ? 1 : 0.5
                            text: page.get?.busy ? Lang.t("Fetching") : page.get?.failed ? Lang.t("Try again") : Lang.t("Fetch")
                            onClicked: app.getCanvas()
                        }
                    }
                }
                Rise {
                    order: 5
                    height: 40
                    visible: !can && (!cv.fixable || !!page.get)
                    Item {
                        width: parent.width
                        height: 40
                        Note { anchors.verticalCenter: parent.verticalCenter; visible: !cv.fixable || !!page.get?.failed; text: page.get?.failed ? Lang.said(page.get.note) : Lang.t("Needs ") + cv.missing.join(", ") }
                        Text { textFormat: Text.PlainText; x: 2; anchors.verticalCenter: parent.verticalCenter; visible: !!page.get?.busy; text: Lang.said(page.get?.note) || Lang.t("Starting"); font.family: pal.font; font.pixelSize: 14; color: pal.dim }
                    }
                }
                Item {
                    width: parent.width
                    height: more.implicitHeight
                    opacity: open.value
                    enabled: can && app.c.canvas
                    visible: opacity > 0.01
                    Spring { id: open; omega: 14; zeta: 1; target: can && app.c.canvas ? 1 : 0; Component.onCompleted: snap() }
                    transform: Translate { y: 16 * (1 - open.value) }
                    Column {
                        id: more
                        width: parent.width
                        spacing: 6
                        Rise { order: 4; height: 48; visible: !app.info.own.canvas; Opt { label: Lang.t("Workspaces start as"); help: (flip ? [flip + Lang.t(" switches a workspace between the two.")] : []).concat([[Lang.t("Normal tiling"), Lang.t("Windows share the screen, as usual.")], [Lang.t("Canvas"), Lang.t("Windows float freely on every workspace from the start.")]]); Choice { options: [["toggle", Lang.t("Normal tiling")], ["always", Lang.t("Canvas")]]; value: app.c.canvasMode; onPicked: v => app.pick("canvasMode", v) } } }
                        Rise { order: 5; height: 48; Opt { label: Lang.t("Move around and zoom"); help: [Lang.t("Hold ") + hold + Lang.t(" and move the mouse to slide the whole desktop. Turn the wheel to zoom in and out."), ["Alt", Lang.t("Easy to reach, but some apps use Alt with the mouse themselves.")]]; Choice { options: [app.c.mod === "ALT" ? ["SUPER", "Super"] : ["ALT", "Alt"], ["SUPER ALT", "Super + Alt"]]; value: app.c.canvasHold; onPicked: v => app.pick("canvasHold", v) } } }
                        Rise { order: 6; height: 48; Opt { label: Lang.t("Magnetic windows"); help: [Lang.t("Drag a window near another and they line up edge to edge. Pull a bit harder to separate them.")]; Switch { on: app.c.canvasMagnet; onToggled: app.pick("canvasMagnet", !app.c.canvasMagnet) } } }
                        Rise { order: 7; height: 48; Opt { label: Lang.t("Draw a box to open a terminal"); help: [Lang.t("Hold ") + drag + Lang.t(" and drag a rectangle where there is no window. A terminal opens in exactly that spot and size.")]; Switch { on: app.c.canvasDraw; onToggled: app.pick("canvasDraw", !app.c.canvasDraw) } } }
                        Rise { order: 8; height: 48; visible: app.pad; Opt { label: Lang.t("Touchpad"); help: [Lang.t("Hold ") + touchHold + Lang.t(" and swipe on the touchpad to move around, or pinch to zoom.")]; Switch { on: app.c.canvasTouch; onToggled: app.pick("canvasTouch", !app.c.canvasTouch) } } }
                        Rise { order: 9; height: 40; visible: !cv.input; Note { text: Lang.t("Joins the input group: your programs can then read all key presses") } }
                    }
                }
            }
        }
    }

    Component {
        id: barPage
        Item {
            Column {
                width: parent.width
                spacing: 7
                Title { text: Lang.t("The bar") }
                Rise {
                    order: 1
                    height: 48
                    visible: app.ready && app.info.monitors.length > 1
                    Opt { label: Lang.t("Screen"); help: [Lang.t("Which screen the bar is on.")]; Choice { fit: 340; options: [["", Lang.t("Automatic")]].concat(app.info.monitors.slice(0, 4).map(m => [m.name, m.name])); value: app.c.monitor; onPicked: v => app.pick("monitor", v) } }
                }
                Rise { order: 2; height: 48; Opt { label: Lang.t("Clock"); help: [Lang.t("How the bar shows the time.")]; Choice { options: [[true, "18:24"], [false, "6:24 PM"]]; value: app.c.clock24h; onPicked: v => app.pick("clock24h", v) } } }
                Rise { order: 3; height: 48; Opt { label: Lang.t("Workspaces"); help: [Lang.t("How many workspaces the bar shows. Each is a desktop of its own, with its own windows.")]; Slider { from: 1; to: 10; value: app.c.workspaces; onMoved: v => app.pick("workspaces", v) } } }
                Rise {
                    id: readings
                    readonly property var parts: [["statMemory", Lang.t("Memory")], ["statCpu", "CPU"], ["statTemp", Lang.t("Temperature")]]
                    readonly property var on: app.c.stats ? parts.filter(p => app.c[p[0]]) : []
                    property bool open: false
                    order: 4
                    height: 48 + 126 * unfold.value
                    // the big switch is all or none, a small one can wake or end it
                    function all(yes) { for (const p of parts) app.touched[p[0]] = true; app.pick("stats", yes); app.set({ statMemory: true, statCpu: true, statTemp: true }) }
                    function one(key) {
                        const next = {}
                        for (const p of parts) next[p[0]] = app.c.stats ? app.c[p[0]] : false
                        next[key] = !next[key]
                        next.stats = parts.some(p => next[p[0]])
                        if (!next.stats) for (const p of parts) next[p[0]] = true
                        app.set(next)
                    }
                    Spring { id: unfold; omega: 16; zeta: 0.95; target: readings.open ? 1 : 0 }
                    Rectangle {
                        width: parent.width
                        height: parent.height
                        radius: 15
                        clip: true
                        color: pal.a(pal.text, rh.hovered ? 0.075 : 0.05)
                        HoverHandler { id: rh }
                        MouseArea { width: parent.width; height: 48; cursorShape: Qt.PointingHandCursor; onClicked: readings.open = !readings.open }
                        Row {
                            x: 18
                            height: 48
                            spacing: 8
                            Text { anchors.verticalCenter: parent.verticalCenter; text: Lang.t("System readings"); font.family: pal.font; font.pixelSize: 14; color: pal.text }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: pal.g(0xF0140); rotation: 180 * unfold.value; font.family: pal.icons; font.pixelSize: 18; color: pal.dim }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: readings.on.length > 0 && readings.on.length < 3
                                text: readings.on.map(p => p[1]).join(", ")
                                font.family: pal.font
                                font.pixelSize: 12
                                color: pal.faint
                            }
                        }
                        Hint { anchors.right: parent.right; awake: rh.hovered; title: Lang.t("System readings"); lines: [Lang.t("How busy your memory and processor are, and how warm it runs. Click the row to choose which ones.")] }
                        Switch { x: parent.width - width - 40; y: 10; on: app.c.stats; onToggled: readings.all(!app.c.stats) }
                        Column {
                            y: 48
                            width: parent.width
                            opacity: pal.clamp(unfold.value * 1.5 - 0.5)
                            enabled: readings.open
                            visible: unfold.value > 0.01
                            Repeater {
                                model: readings.parts
                                Item {
                                    id: rp
                                    required property var modelData
                                    width: parent.width
                                    height: 40
                                    Text { x: 36; anchors.verticalCenter: parent.verticalCenter; text: rp.modelData[1]; font.family: pal.font; font.pixelSize: 14; color: pal.dim }
                                    Switch { x: parent.width - width - 40; anchors.verticalCenter: parent.verticalCenter; scale: 0.86; on: app.c.stats && app.c[rp.modelData[0]]; onToggled: readings.one(rp.modelData[0]) }
                                }
                            }
                        }
                    }
                }
                Rise { order: 5; height: 48; visible: app.laptop; Opt { label: Lang.t("Battery"); help: [Lang.t("How full the battery is. It turns yellow and then red as it runs out.")]; Switch { on: app.c.battery; onToggled: app.pick("battery", !app.c.battery) } } }
                Rise { order: 6; height: 48; Opt { label: Lang.t("Brightness"); help: [Lang.t("A small sun on the bar. Scroll on it to change the screen's brightness.")]; Switch { on: app.c.brightness; onToggled: app.pick("brightness", !app.c.brightness) } } }
                Rise {
                    order: 7
                    height: 48
                    visible: app.info.externalBrightness && app.info.pkexec
                    Opt { label: Lang.t("Dim external monitors too"); dimmed: !app.c.brightness; help: [Lang.t("Lets the sun control monitors connected by cable. Asks for your password once, to allow it.")]; Switch { on: app.c.allowBrightness && app.c.brightness; onToggled: if (app.c.brightness) app.pick("allowBrightness", !app.c.allowBrightness) } }
                }
                Rise { order: 8; height: 48; Opt { label: Lang.t("Descriptions on hover"); help: [Lang.t("Point at something on the bar and a word about it appears below. Try it on the bar now.")]; Switch { on: app.c.tooltips; onToggled: app.pick("tooltips", !app.c.tooltips) } } }
            }
        }
    }

    Component {
        id: keyboardPage
        Item {
            id: keyboardItem
            Column {
                width: parent.width
                spacing: 10
                Title { text: Lang.t("Keyboard") }
                Rise {
                    order: 3
                    height: 64
                    Rectangle {
                        width: parent.width
                        height: 64
                        radius: 16
                        color: pal.a(pal.text, trial.activeFocus ? 0.1 : 0.055)
                        border.width: 1
                        border.color: trial.activeFocus ? pal.a(pal.accent, 0.6) : pal.line
                        Field { id: trial; anchors.fill: parent; anchors.leftMargin: 20; anchors.rightMargin: 20; hint: Lang.t("Try it here"); font.pixelSize: 19; Keys.onEscapePressed: app.calm() }
                    }
                }
                Rise {
                    order: 4
                    height: 40
                    Row {
                        spacing: 8
                        Repeater {
                            model: app.c.kb
                            Rectangle {
                                id: tag
                                required property var modelData
                                width: Math.min(240, tagT.implicitWidth + 28)
                                height: 34
                                radius: 17
                                color: pal.a(pal.accent, 0.2)
                                border.width: 1
                                border.color: pal.a(pal.accent, 0.5)
                                Text { id: tagT; anchors.centerIn: parent; width: Math.min(implicitWidth, 212); elide: Text.ElideRight; text: app.c.kb.length > 2 ? tag.modelData.layout : app.layoutName(tag.modelData); font.family: pal.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: pal.text }
                            }
                        }
                    }
                }
                Rise {
                    order: 5
                    height: visible ? 48 : 0
                    visible: app.c.kb.length > 1
                    Opt { label: Lang.t("Switch with"); help: [Lang.t("The keys that go to the next keyboard layout.")]; Choice { options: [["grp:alt_shift_toggle", "Alt+Shift"], ["grp:ctrl_shift_toggle", "Ctrl+Shift"], ["grp:win_space_toggle", "Super+Space"]]; value: app.c.kbSwitch; onPicked: v => app.pick("kbSwitch", v) } }
                }
                Rise {
                    order: 6
                    height: 48
                    Opt { label: Lang.t("Caps Lock"); help: [Lang.t("What the Caps Lock key does when you press it. Esc and Ctrl are popular with programmers.")]; Choice { options: [["", "Caps"], ["caps:escape", "Esc"], ["ctrl:nocaps", "Ctrl"], ["caps:super", "Super"], ["caps:none", Lang.t("Off")]]; value: app.c.caps; onPicked: v => app.pick("caps", v) } }
                }
                Rise {
                    order: 1
                    height: 40
                    Rectangle {
                        width: parent.width
                        height: 40
                        radius: 13
                        color: pal.a(pal.text, find.activeFocus ? 0.1 : 0.06)
                        border.width: 1
                        border.color: find.activeFocus ? pal.a(pal.accent, 0.6) : pal.line
                        Text { x: 13; anchors.verticalCenter: parent.verticalCenter; text: pal.g(0xF0349); font.family: pal.icons; font.pixelSize: 17; color: find.activeFocus ? pal.accent : pal.faint }
                        Field { id: find; anchors.fill: parent; anchors.leftMargin: 40; anchors.rightMargin: 12; hint: Lang.t("Search layouts"); Keys.onEscapePressed: { text = ""; app.calm() } }
                    }
                }
                Rise {
                    order: 2
                    height: Math.max(180, keyboardItem.height - y - 4)
                    ListView {
                        id: layouts
                        anchors.fill: parent
                        clip: true
                        spacing: 4
                        boundsBehavior: Flickable.StopAtBounds
                        // the chosen ones first, as they were when the page opened, so rows don't jump on a click
                        property var pinned: []
                        // "german" should find German before Turkish (Germany)
                        function rank(e, words) {
                            const name = e[2].toLowerCase(), typed = words.join(" ")
                            return name === typed ? 0 : e[0] === typed && !e[1] ? 1 : name.startsWith(typed) ? (e[1] ? 3 : 2) : e[1] ? 5 : 4
                        }
                        Component.onCompleted: pinned = app.c.kb
                        model: {
                            const words = find.text.trim().toLowerCase().split(/\s+/)
                            const isPinned = e => pinned.some(k => k.layout === e[0] && k.variant === e[1])
                            if (words[0]) return app.info.xkb.filter(e => words.every(w => e[2].toLowerCase().includes(w) || e[0] === w || e[1] === w))
                                .sort((a, b) => rank(a, words) - rank(b, words))
                            return app.info.xkb.filter(isPinned).concat(app.info.xkb.filter(e => !isPinned(e) && e[1] === ""))
                        }
                        delegate: Rectangle {
                            id: lay
                            required property var modelData
                            readonly property int nth: app.c.kb.findIndex(k => k.layout === modelData[0] && k.variant === modelData[1])
                            width: layouts.width
                            height: 42
                            radius: 12
                            color: nth >= 0 ? pal.a(pal.accent, 0.18) : pal.a(pal.text, laym.containsMouse ? 0.08 : 0.035)
                            border.width: 1
                            border.color: nth >= 0 ? pal.a(pal.accent, 0.5) : "transparent"
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Text {
                                x: 16
                                width: parent.width - 100
                                anchors.verticalCenter: parent.verticalCenter
                                text: lay.modelData[2]
                                elide: Text.ElideRight
                                font.family: pal.font
                                font.pixelSize: 14
                                color: pal.text
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                text: lay.nth >= 0 ? (app.c.kb.length > 1 ? lay.nth + 1 : pal.g(0xF012C)) : lay.modelData[0]
                                font.family: lay.nth >= 0 && app.c.kb.length === 1 ? pal.icons : pal.font
                                font.pixelSize: lay.nth >= 0 ? 15 : 12
                                font.weight: lay.nth >= 0 ? Font.Bold : Font.Normal
                                color: lay.nth >= 0 ? pal.accent : pal.faint
                            }
                            MouseArea { id: laym; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: app.toggleLayout(lay.modelData[0], lay.modelData[1]) }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: pointerPage
        Item {
            readonly property bool both: app.pad
            Column {
                width: parent.width
                spacing: 7
                Title { text: Lang.t("Mouse") }
                Rise { order: 1; height: 48; Opt { label: Lang.t("Speed"); help: [Lang.t("How far the pointer goes when you move the mouse.")]; Slider { from: -1; to: 1; step: 0.05; value: app.c.sensitivity; onMoved: v => app.pick("sensitivity", v) } } }
                Rise { order: 2; height: 48; Opt { label: Lang.t("Acceleration"); help: [[Lang.t("Off"), Lang.t("The pointer moves exactly as far as your hand. Best for games.")], [Lang.t("On"), Lang.t("Quick movements go further than slow ones.")], [Lang.t("Default"), Lang.t("Whatever suits your mouse.")]]; Choice { options: [["", Lang.t("Default")], ["flat", Lang.t("Off")], ["adaptive", Lang.t("On")]]; value: app.c.accel; onPicked: v => app.pick("accel", v) } } }
                Rise { order: 3; height: 48; Opt { label: Lang.t("Natural scrolling"); help: [Lang.t("The page follows your fingers, like on a phone, instead of moving the other way.")]; Switch { on: app.c.natural; onToggled: app.pick("natural", !app.c.natural) } } }
                Rise { order: 4; height: 48; Opt { label: Lang.t("Focus windows by"); help: [[Lang.t("Pointing"), Lang.t("The window under the pointer gets your typing.")], [Lang.t("Clicking"), Lang.t("A window gets your typing once you click it.")]]; Choice { options: [[1, Lang.t("Pointing")], [2, Lang.t("Clicking")]]; value: app.c.follow === 1 ? 1 : app.c.follow === 2 ? 2 : -1; onPicked: v => app.pick("follow", v) } } }
                Rise { order: 5; height: 40; visible: both; Head { y: 18; text: Lang.t("Touchpad") } }
                Rise { order: 3; height: 48; visible: both; Opt { label: Lang.t("Tap to click"); help: [Lang.t("A light tap counts as a click, without pressing the touchpad down.")]; Switch { on: app.c.padTap; onToggled: app.pick("padTap", !app.c.padTap) } } }
                Rise { order: 4; height: 48; visible: both; Opt { label: Lang.t("Natural scrolling"); help: [Lang.t("The page follows your fingers, like on a phone, instead of moving the other way.")]; Switch { on: app.c.padNatural; onToggled: app.pick("padNatural", !app.c.padNatural) } } }
                Rise { order: 5; height: 48; visible: both; Opt { label: Lang.t("Off while typing"); help: [Lang.t("Ignores the touchpad while you type, so your palm can't move the pointer.")]; Switch { on: app.c.padTyping; onToggled: app.pick("padTyping", !app.c.padTyping) } } }
                Rise { order: 6; height: 48; visible: both && !app.info.swipe; Opt { label: Lang.t("Swipe between workspaces"); help: [Lang.t("Slide three fingers sideways to go to the next workspace.")]; Switch { on: app.c.swipe; onToggled: app.pick("swipe", !app.c.swipe) } } }
            }
        }
    }

    Component {
        id: screensPage
        Item {
            function change(name, some) {
                const next = Object.assign({}, app.c.screens)
                next[name] = Object.assign({}, next[name], some)
                app.pick("screens", next)
            }
            // the fastest few are the interesting ones
            function rateChoices(m, now) {
                const top = m.rates.map(r => r[0]).slice(-4)
                if (!top.includes(now)) top.unshift(now)
                return top.map(hz => [hz, hz + " Hz"])
            }
            Column {
                width: parent.width
                spacing: 7
                Title { text: app.info.monitors.length > 1 ? Lang.t("Screens") : Lang.t("Screen") }
                Flickable {
                    width: parent.width
                    height: Math.min(560, screenList.implicitHeight)
                    contentHeight: screenList.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: contentHeight > height
                    Column {
                        id: screenList
                        width: parent.width
                        spacing: 7
                        Repeater {
                            model: app.info.monitors
                            Column {
                                id: mon
                                required property var modelData
                                required property int index
                                readonly property var now: app.c.screens[modelData.name]
                                // a typed one gets its own place on the slider
                                readonly property var sizes: modelData.scales.some(s => Math.abs(s - now.scale) < 0.005) ? modelData.scales : modelData.scales.concat([now.scale]).sort((a, b) => a - b)
                                readonly property int si: Math.max(0, sizes.findIndex(s => Math.abs(s - now.scale) < 0.005))
                                width: parent.width
                                spacing: 7
                                bottomPadding: 10
                                Rise { order: 1 + mon.index * 3; height: 24; Head { y: 4; text: mon.modelData.label + "  ·  " + mon.modelData.width + " × " + mon.modelData.height; font.capitalization: Font.MixedCase; font.letterSpacing: 0.2; font.pixelSize: 12 } }
                                Rise {
                                    order: 2 + mon.index * 3
                                    height: 48
                                    visible: mon.modelData.scales.length > 1 && (app.info.monitors.length === 1 || app.inRow)
                                    Opt {
                                        label: Lang.t("Size")
                                        help: [Lang.t("How big everything is drawn. Higher makes text and buttons larger.")]
                                        Slider {
                                            to: mon.sizes.length - 1
                                            value: mon.si
                                            shownAs: Math.round(mon.now.scale * 100) + "%"
                                            onMoved: v => change(mon.modelData.name, { scale: mon.sizes[v] })
                                            take: n => {
                                                const percent = n < 5 ? n * 100 : n, s = app.nearScale(mon.modelData, percent)
                                                if (Math.abs(s * 100 - percent) >= 1) app.say(Math.round(percent) + Lang.t("% doesn't fit this screen, ") + Math.round(s * 100) + Lang.t("% does"))
                                                change(mon.modelData.name, { scale: s })
                                            }
                                        }
                                    }
                                }
                                Rise {
                                    order: 3 + mon.index * 3
                                    height: 48
                                    visible: mon.modelData.rates.length > 1
                                    Opt { label: Lang.t("Refresh rate"); help: [Lang.t("How many pictures a second the screen shows. Higher looks smoother.")]; Choice { fit: 340; options: rateChoices(mon.modelData, mon.now.rate); value: mon.now.rate; onPicked: v => change(mon.modelData.name, { rate: v }) } }
                                }
                                Rise {
                                    order: 4 + mon.index * 3
                                    height: 48
                                    visible: mon.modelData.hdr
                                    Opt { label: "HDR"; help: [[Lang.t("In HDR apps"), Lang.t("Turns on for fullscreen games and films made for HDR.")], [Lang.t("Always"), Lang.t("Stays on. Normal colours can look a little different.")], [Lang.t("Off"), Lang.t("Never.")]]; Choice { options: [["off", Lang.t("Off")], ["apps", Lang.t("In HDR apps")], ["always", Lang.t("Always")]]; value: mon.now.hdr; onPicked: v => change(mon.modelData.name, { hdr: v }) } }
                                }
                            }
                        }
                    }
                }
                Rise {
                    order: 7
                    height: 48
                    Opt { label: Lang.t("Variable refresh rate"); help: [Lang.t("The screen waits for each frame, so games look smoother and don't tear. Also called G-Sync or FreeSync."), [Lang.t("Fullscreen"), Lang.t("Only then. Some screens flicker if it is always on.")]]; Choice { options: [[0, Lang.t("Off")], [2, Lang.t("Fullscreen")], [1, Lang.t("Always")]]; value: app.c.vrr; onPicked: v => app.pick("vrr", v) } }
                }
            }
        }
    }

    Component {
        id: keysPage
        Item {
            id: kp
            readonly property string m: app.c.mod === "ALT" ? "Alt" : "Super"
            readonly property var parts: [[Lang.t("Shell"), "panel"], [app.laptop ? Lang.t("Laptop keys") : Lang.t("Media keys"), "media"], [Lang.t("Infinite canvas"), "canvas"], [Lang.t("Windows"), "window"], [Lang.t("From your hyprland.lua"), "mine"]]
                .map(p => [p[0], app.actions.filter(a => a.group === p[1])]).filter(p => p[1].length)
            Column {
                id: keysTop
                width: parent.width
                spacing: 7
                Title { text: Lang.t("Shortcuts"); help: [Lang.t("Click a shortcut, then press the keys you want for it instead.")] }
                Rise { order: 1; height: 48; visible: !app.handmade; Opt { label: Lang.t("Window shortcuts"); help: [[Lang.t("Preset"), Lang.t("Ready-made keys to close, move, resize and switch windows.")], [Lang.t("Mine"), Lang.t("Keeps the ones in your hyprland.lua.")]]; Choice { options: [[true, Lang.t("Preset")], [false, Lang.t("Mine")]]; value: app.c.windows; onPicked: v => app.pick("windows", v) } } }
                Rise { order: 2; height: 48; visible: !app.handmade; Opt { label: Lang.t("Main key"); help: [Lang.t("The key you hold for nearly every shortcut. Super is the one with the Windows logo.")]; Choice { options: [["SUPER", "Super"], ["ALT", "Alt"]]; value: app.c.mod; onPicked: v => app.setMod(v) } } }
            }
            Flickable {
                y: keysTop.height + 10
                width: parent.width
                height: parent.height - y
                contentHeight: keyList.implicitHeight + 12
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                Column {
                    id: keyList
                    width: parent.width
                    spacing: 5
                    Repeater {
                        model: kp.parts
                        Column {
                            id: part
                            required property var modelData
                            required property int index
                            width: parent.width
                            spacing: 5
                            Rise { order: 3; height: visible ? 30 : 0; visible: part.modelData[0] !== ""; Head { y: 11; text: part.modelData[0] } }
                            Repeater {
                                model: part.modelData[1]
                                Rise { id: kr; required property var modelData; required property int index; order: 3 + Math.min(12, index); height: 42; KeyRow { act: kr.modelData } }
                            }
                        }
                    }
                    Rise {
                        order: 12
                        height: visible ? 30 : 0
                        visible: app.c.windows && !app.handmade
                        Text {
                            y: 10
                            text: kp.m + Lang.t(" + 1–0 workspaces  ·  ") + kp.m + Lang.t(" + arrows ") + (app.c.canvas ? Lang.t("next window") : Lang.t("focus")) + "  ·  " + kp.m + Lang.t(" + drag move, resize")
                            font.family: pal.font
                            font.pixelSize: 12
                            color: pal.faint
                        }
                    }
                }
            }
        }
    }

    Component {
        id: appsPage
        Item {
            Column {
                width: parent.width
                spacing: 12
                Title { text: Lang.t("Your apps") }
                Rise { order: 1; height: implicitHeight; AppPick { label: Lang.t("Terminal"); kind: "terminal"; noun: Lang.t("a terminal"); list: app.info.apps.terminal; value: app.c.terminal; onPicked: v => app.pick("terminal", v) } }
                Rise { order: 3; height: implicitHeight; AppPick { label: Lang.t("Browser"); kind: "browser"; noun: Lang.t("a browser"); list: app.info.apps.browser; value: app.c.browser; onPicked: v => app.pick("browser", v) } }
                Rise { order: 5; height: implicitHeight; AppPick { label: Lang.t("Files"); kind: "files"; noun: Lang.t("a file manager"); list: app.info.apps.files; value: app.c.files; onPicked: v => app.pick("files", v) } }
                Rise { order: 8; height: 48; visible: app.lua; Opt { label: Lang.t("Clipboard history"); help: [Lang.t("Keeps the texts and pictures you copied in a list, so you can paste older ones again.")]; Switch { on: app.c.clipboard; onToggled: app.pick("clipboard", !app.c.clipboard) } } }
            }
        }
    }

    Component {
        id: lockPage
        Item {
            Column {
                width: parent.width
                spacing: 7
                Title { text: Lang.t("Locking") }
                Rise { order: 1; height: 48; visible: app.lua && app.info.autologin.can; Opt { label: Lang.t("Autologin"); help: [Lang.t("Skips the text login and goes straight to the lock screen.")]; Switch { on: app.c.autologin; onToggled: app.pick("autologin", !app.c.autologin) } } }
                Rise { order: 1; height: 48; visible: app.lua && !app.c.autologin; Opt { label: Lang.t("Lock at boot"); help: [Lang.t("Shows the lock screen as soon as the desktop starts. Useful if something else logs you in.")]; Switch { on: app.c.lockLogin; onToggled: app.pick("lockLogin", !app.c.lockLogin) } } }
                Rise { order: 1; height: 48; Opt { label: Lang.t("Lock after"); help: [Lang.t("Asks for your password when nothing has been touched for this many minutes.")]; Choice { options: [[0, Lang.t("Never")], [5, "5"], [10, "10"], [15, "15"], [30, Lang.t("30 min")]]; value: app.c.lockAfter; onPicked: v => app.pick("lockAfter", v) } } }
                Rise { order: 2; height: 48; Opt { label: Lang.t("Screen off after"); help: [Lang.t("Turns the screens off when nothing has been touched for this many minutes.")]; Choice { options: [[0, Lang.t("Never")], [5, "5"], [10, "10"], [15, "15"], [30, Lang.t("30 min")]]; value: app.c.screenOffAfter; onPicked: v => app.pick("screenOffAfter", v) } } }
            }
        }
    }

    Component {
        id: reviewPage
        Item {
            readonly property var values: {
                const c = app.c, mins = n => n ? n + Lang.t(" min") : Lang.lower(Lang.t("Never"))
                const moved = app.info.ownBinds.filter(b => c.mine[b.id] !== b.keys).length
                const changed = app.handmade ? moved + Object.keys(c.keys).length : Object.keys(c.keys).length + (c.windows ? 0 : moved)
                const name = (kind, v) => app.info.apps[kind].find(a => a[0] === v)?.[1] ?? v
                const m = app.info.monitors[0]
                return {
                    machine: app.laptop ? Lang.t("Laptop") : Lang.t("Desktop"),
                    theme: app.themeEntry?.title ?? Lang.t("As it is"),
                    windows: ({ dwindle: "Dwindle", master: "Master", scrolling: Lang.t("Scrolling") })[c.layout] + ", " + ({ springy: Lang.lower(Lang.t("Bouncy")), calm: Lang.lower(Lang.t("Fast")), off: Lang.t("no animations"), keep: Lang.t("own animations") })[c.motion],
                    canvas: !c.canvas ? Lang.t("No") : app.info.own.canvas ? Lang.t("Yes") : c.canvasMode === "always" ? Lang.t("Always on") : Lang.t("On demand"),
                    bar: (c.clock24h ? "24 h" : "12 h") + ", " + c.workspaces + (c.workspaces === 1 ? Lang.t(" workspace") : Lang.t(" workspaces")),
                    keyboard: c.kb.map(k => app.layoutName(k)).join(", "),
                    pointer: c.sensitivity === 0 ? Lang.t("Normal speed") : Lang.t("Speed ") + (c.sensitivity > 0 ? "+" : "−") + Math.round(Math.abs(c.sensitivity) * 100) + "%",
                    screens: m ? Math.round(c.screens[m.name].scale * 100) + "%, " + c.screens[m.name].rate + " Hz" : "",
                    keys: (c.windows && !app.handmade ? Lang.t("Preset") : Lang.t("Mine")) + (changed ? ", " + changed + Lang.t(" changed") : ""),
                    apps: [name("terminal", c.terminal), name("browser", c.browser)].filter(x => x).join(", ") || Lang.t("None found"),
                    lock: [c.autologin ? Lang.lower(Lang.t("Autologin")) : c.lockLogin ? Lang.t("at boot") : "", c.lockAfter ? Lang.t("after ") + mins(c.lockAfter) : ""].filter(x => x).join(", ").replace(/^./, x => x.toUpperCase()) || Lang.t("By hand")
                }
            }
            readonly property var notes: {
                const out = []
                if (app.jobs.some(j => j[0] === "permissions")) out.push(Lang.t("Asks for your password once"))
                if (Object.values(app.fetching).some(f => f.busy)) out.push(Lang.t("Still installing: goes on after you close this"))
                if (app.info.rivals.length) out.push(Lang.t("Also running, turn off: ") + app.info.rivals.join(", "))
                if (app.info.missing.length) out.push(Lang.t("Not installed: ") + app.info.missing.join(", "))
                return out
            }
            Column {
                width: parent.width
                spacing: 16
                Title { text: Lang.t("All good?") }
                Grid {
                    columns: 2
                    spacing: 12
                    Repeater {
                        model: app.allSteps.filter(s => s.id !== "review" && (!s.hypr || app.lua) && values[s.id])
                        Rise {
                            id: rc
                            required property var modelData
                            required property int index
                            order: 1 + index * 0.7
                            width: 246
                            height: 78
                            Rectangle {
                                width: 246
                                height: 78
                                radius: 18
                                color: pal.a(pal.text, rm.containsMouse ? 0.09 : 0.05)
                                border.width: 1
                                border.color: rm.containsMouse ? pal.a(pal.accent, 0.5) : pal.line
                                scale: rm.pressed ? 0.97 : 1
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                                Behavior on color { ColorAnimation { duration: 140 } }
                                Text { x: 16; y: 14; text: pal.g(rc.modelData.icon); font.family: pal.icons; font.pixelSize: 19; color: pal.accent }
                                Text { x: 44; y: 15; text: Lang.t(rc.modelData.label); font.family: pal.font; font.pixelSize: 13; color: pal.dim }
                                Text { x: 16; y: 43; width: 216; elide: Text.ElideRight; text: values[rc.modelData.id]; font.family: pal.font; font.pixelSize: 16; font.weight: Font.DemiBold; color: pal.text }
                                MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: app.go(rc.modelData.id) }
                            }
                        }
                    }
                }
                Column {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: notes
                        Rise { id: nr; required property var modelData; required property int index; order: 9 + index; height: 26; Note { text: nr.modelData } }
                    }
                }
            }
        }
    }

    Component {
        id: applyPage
        Item {
            id: end
            readonly property bool done: app.outcome === "done"
            readonly property bool failed: app.outcome === "fail"
            readonly property string why: Object.values(app.steps).find(s => s.state === "fail")?.note ?? ""
            property bool won: false        // done, and the check mark is out
            readonly property real age: won ? party.age : 0
            onDoneChanged: if (!done) won = false
            Component.onCompleted: party.started = false
            Component.onDestruction: if (party.source === ring) party.source = null
            // a breath before it goes off
            Timer { interval: 420; running: end.done && !end.won; onTriggered: { party.source = ring; end.won = true; party.start() } }
            Spring { id: hush; omega: 13; zeta: 1; target: end.done ? 1 : 0 }
            Spring { id: settle; omega: 9; zeta: 0.75; target: end.won ? 1 : 0 }
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 40 + 36 * settle.value
                width: 620
                spacing: 0
                Rise {
                    order: 0
                    height: 150 + 14 * settle.value
                    Item {
                        id: ring
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 104
                        height: 104
                        scale: 1 + 0.25 * settle.value - 0.1 * hush.value * (end.won ? 0 : 1)
                        readonly property color tone: failed ? pal.bad : pal.accent
                        Spring { id: full; omega: end.won ? 15 : 12; zeta: end.won ? 0.42 : 0.6; target: end.failed || end.won ? 1 : 0 }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 104; height: 104; radius: 52
                            color: ring.tone
                            opacity: 0.25 + 0.3 * pal.clamp(full.value)
                            layer.enabled: true
                            layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 48; autoPaddingEnabled: true }
                        }
                        // how far it is, around three dots that chase each other
                        Shape {
                            anchors.fill: parent
                            opacity: 1 - pal.clamp(full.value * 2)
                            preferredRendererType: Shape.CurveRenderer
                            Spring { id: far; omega: 11; zeta: 1; target: end.done ? 1 : app.jobs.filter(j => ["done", "skip"].includes(app.steps[j[0]]?.state)).length / Math.max(1, app.jobs.length) }
                            ShapePath { fillColor: "transparent"; strokeColor: pal.a(pal.text, 0.12); strokeWidth: 5; PathAngleArc { centerX: 52; centerY: 52; radiusX: 48; radiusY: 48; startAngle: 0; sweepAngle: 360 } }
                            ShapePath { fillColor: "transparent"; strokeColor: far.value > 0.004 ? pal.accent : "transparent"; strokeWidth: 5; capStyle: ShapePath.RoundCap; PathAngleArc { centerX: 52; centerY: 52; radiusX: 48; radiusY: 48; startAngle: -90; sweepAngle: 360 * pal.clamp(far.value) } }
                        }
                        Item {
                            anchors.fill: parent
                            opacity: 1 - pal.clamp(full.value * 2)
                            scale: 0.8 - 0.72 * hush.value
                            RotationAnimation on rotation { running: !end.won && !end.failed; loops: Animation.Infinite; from: 0; to: 360; duration: 1500 }
                            Repeater {
                                model: 3
                                Item {
                                    required property int index
                                    anchors.fill: parent
                                    rotation: index * 34
                                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 14; width: 13 - 3 * index; height: width; radius: width / 2; color: pal.accent; opacity: 1 - 0.28 * (2 - index) }
                                }
                            }
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 88; height: 88; radius: 44
                            scale: Math.max(0, full.value)
                            color: ring.tone
                            // the check mark is drawn, the cross is just there
                            Item {
                                anchors.verticalCenter: parent.verticalCenter
                                x: (88 - mark.width) / 2
                                width: mark.width * (end.failed ? 1 : pal.clamp((end.age - 0.10) / 0.22))
                                height: mark.height
                                clip: !end.failed && end.age < 0.4
                                Text { id: mark; text: pal.g(failed ? 0xF0156 : 0xF012C); font.family: pal.icons; font.pixelSize: 50; color: failed ? "#2a0a10" : pal.ink }
                            }
                            // once more
                            MouseArea {
                                anchors.fill: parent
                                enabled: end.won
                                cursorShape: Qt.PointingHandCursor
                                onPressed: { full.velocity = -7; party.wave(60) }
                            }
                        }
                    }
                }
                Rise {
                    order: 2
                    height: 62 + 40 * settle.value
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: !end.won
                        opacity: 1 - hush.value
                        text: failed ? Lang.t("That didn't work") : Lang.t("Setting up…")
                        font.family: pal.font
                        font.pixelSize: 38
                        font.weight: Font.Bold
                        font.letterSpacing: -0.9
                        color: pal.text
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: end.won
                        Repeater {
                            model: Array.from(Lang.t("All yours"))
                            Text {
                                id: letter
                                required property string modelData
                                required property int index
                                Spring { id: hop; omega: 17; zeta: 0.42; target: end.age > 0.14 + letter.index * 0.045 ? 1 : 0 }
                                text: modelData
                                font.family: pal.font
                                font.pixelSize: 72
                                font.weight: Font.ExtraBold
                                font.letterSpacing: -2
                                color: pal.mix(pal.accent, pal.text, pal.clamp((end.age - 0.5 - index * 0.045) * 1.6))
                                opacity: pal.clamp(hop.value * 1.8)
                                scale: 0.3 + 0.7 * hop.value
                                transform: Translate { y: 46 * (1 - hop.value) }
                            }
                        }
                    }
                }
                // steps, making room for the shortcuts when all is done
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 420
                    spacing: 4
                    topPadding: 8
                    bottomPadding: 14
                    opacity: end.won ? pal.clamp(end.age * 2 - 1) : 1 - hush.value
                    Repeater {
                        model: app.jobs.filter(j => !end.won || ["skip", "fail"].includes(app.steps[j[0]]?.state))
                        Rise {
                            id: job
                            required property var modelData
                            required property int index
                            readonly property var st: app.steps[modelData[0]] ?? ({ state: "", note: "" })
                            order: 3 + index
                            height: 38
                            Text {
                                Spring { id: tick; omega: 20; zeta: 0.4; target: job.st.state === "done" ? 1 : 0; Component.onCompleted: snap() }
                                x: 6
                                anchors.verticalCenter: parent.verticalCenter
                                scale: job.st.state === "done" ? Math.max(0, 0.2 + 0.8 * tick.value) : 1
                                text: pal.g(job.st.state === "done" ? 0xF012C : job.st.state === "fail" ? 0xF0156 : job.st.state === "skip" ? 0xF0026 : 0xF09DE)
                                font.family: pal.icons
                                font.pixelSize: job.st.state === "" || job.st.state === "busy" ? 11 : 17
                                width: 20
                                horizontalAlignment: Text.AlignHCenter
                                color: job.st.state === "fail" ? pal.bad : job.st.state === "skip" ? pal.warn : job.st.state === "" ? pal.faint : pal.accent
                            }
                            Text { x: 38; anchors.verticalCenter: parent.verticalCenter; text: job.modelData[1]; font.family: pal.font; font.pixelSize: 15; color: job.st.state === "" ? pal.faint : pal.text }
                            Text { textFormat: Text.PlainText; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, 260); elide: Text.ElideRight; text: job.modelData[0] === "settings" && failed ? "" : Lang.said(job.st.note); font.family: pal.font; font.pixelSize: 13; color: pal.dim }
                        }
                    }
                }
                Text {
                    textFormat: Text.PlainText
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: failed
                    width: 560
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    bottomPadding: 18
                    text: (why ? Lang.said(why) + "\n" : "") + Lang.t("Your old settings are back.")
                    font.family: pal.font
                    font.pixelSize: 13
                    lineHeight: 1.35
                    color: pal.dim
                }
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: end.won
                    width: tips.implicitWidth
                    height: tips.implicitHeight ? 124 : 16
                    Row {
                        id: tips
                        spacing: 12
                        Repeater {
                            model: app.handmade || app.c.theme === undefined ? [] : ["launcher", "themes", "canvas", "notifications", "lock"].map(id => app.actions.find(a => a.id === id)).filter(a => a && app.keysOf(a) && !(a.id === "canvas" && app.steps.canvas?.state === "fail")).slice(0, 4)
                            Rectangle {
                                id: tipc
                                required property var modelData
                                required property int index
                                Spring { id: pop; omega: 15; zeta: 0.5; target: end.age > 0.62 + tipc.index * 0.085 ? 1 : 0 }
                                width: Math.max(132, tipIn.implicitWidth + 36)
                                height: 88
                                radius: 20
                                color: pal.a(pal.room, 0.5)
                                border.width: 1
                                border.color: pal.a(pal.text, 0.14)
                                opacity: pal.clamp(pop.value * 1.6)
                                scale: 0.6 + 0.4 * pop.value
                                transform: Translate { y: 34 * (1 - pop.value) }
                                Column {
                                    id: tipIn
                                    anchors.centerIn: parent
                                    spacing: 11
                                    Caps { anchors.horizontalCenter: parent.horizontalCenter; keys: app.keysOf(tipc.modelData) }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: Lang.said(tipc.modelData.label); font.family: pal.font; font.pixelSize: 13; color: pal.a(pal.text, 0.85) }
                                }
                            }
                        }
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: end.won && app.relogin
                    opacity: pal.clamp(end.age * 2.5 - 2)
                    text: Lang.t("Log out once to start the canvas gestures.")
                    bottomPadding: 18
                    font.family: pal.font
                    font.pixelSize: 13
                    color: pal.warn
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: end.failed || end.won
                    Spring { id: last; omega: 14; zeta: 0.6; target: end.age > 0.95 ? 1 : 0 }
                    opacity: pal.clamp(end.failed ? full.value : last.value)
                    transform: Translate { y: end.failed ? 0 : 26 * (1 - last.value) }
                    spacing: 12
                    Btn { visible: failed; big: true; text: Lang.t("Back"); onClicked: { app.outcome = ""; app.go("review") } }
                    Btn { visible: failed; big: true; text: Lang.t("Close"); onClicked: app.close() }
                    Btn { visible: done && app.relogin; big: true; text: Lang.t("Log out"); onClicked: { app.close(); app.run(Hypr.logoutCommand) } }
                    Btn { visible: done; big: true; primary: true; text: app.relogin ? Lang.t("Later") : Lang.t("Done"); onClicked: app.close() }
                }
            }
        }
    }

    // ==== parts =====================================================================================================

    component Ring: Rectangle {      // keyboard focus
        property bool shown: false
        anchors.fill: parent
        anchors.margins: -4
        radius: parent.radius !== undefined ? parent.radius + 4 : 14
        color: "transparent"
        border.width: 2
        border.color: pal.accent
        visible: shown
    }

    component Btn: Rectangle {
        id: b
        property string text
        property int glyph: 0
        property bool primary: false
        property bool big: false
        property bool quiet: false
        signal clicked()
        width: label.implicitWidth + (big ? 60 : 44)
        height: big ? 50 : 42
        radius: height / 2
        color: primary ? pal.accent : quiet ? pal.a(pal.text, bm.containsMouse ? 0.07 : 0) : pal.a(pal.text, bm.containsMouse ? 0.13 : 0.075)
        scale: bm.pressed ? 0.95 : bm.containsMouse && primary ? 1.04 : 1
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
        Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        layer.enabled: primary
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: pal.accent; shadowBlur: 1; shadowOpacity: 0.55; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        activeFocusOnTab: true
        Keys.onSpacePressed: clicked()
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        Ring { shown: b.activeFocus }
        Row {
            id: label
            anchors.centerIn: parent
            spacing: 4
            Text { visible: b.glyph > 0; anchors.verticalCenter: parent.verticalCenter; text: pal.g(b.glyph || 32); font.family: pal.icons; font.pixelSize: 18; color: pal.dim }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: b.text
                font.family: pal.font
                font.pixelSize: b.big ? 16 : 14
                font.weight: Font.DemiBold
                color: b.primary ? pal.ink : b.quiet ? pal.dim : pal.text
            }
        }
        MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.clicked() }
    }

    component Tile: Item {
        id: tile
        property int glyph
        property string text
        property bool on: false
        signal clicked()
        opacity: enabled ? 1 : 0.4
        activeFocusOnTab: true
        Keys.onSpacePressed: clicked()
        Spring { id: ts; omega: 15; zeta: 0.62; target: tile.on ? 1 : 0; Component.onCompleted: snap() }
        Rectangle {
            anchors.fill: parent
            radius: 24
            color: pal.accent
            opacity: 0.38 * pal.clamp(ts.value)
            visible: opacity > 0.01
            layer.enabled: visible
            layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 36; autoPaddingEnabled: true }
        }
        Rectangle {
            anchors.fill: parent
            radius: 24
            scale: tim.pressed ? 0.97 : 1
            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
            color: pal.mix(pal.mix(pal.room, pal.text, tim.containsMouse ? 0.13 : 0.085), pal.mix(pal.room, pal.accent, 0.34), pal.clamp(ts.value))
            border.width: 1 + pal.clamp(ts.value)
            border.color: pal.mix(pal.line, pal.accent, pal.clamp(ts.value))
            Column {
                anchors.centerIn: parent
                spacing: tile.height > 150 ? 14 : 6
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: pal.g(tile.glyph)
                    font.family: pal.icons
                    font.pixelSize: tile.height > 150 ? 62 : 38
                    color: pal.mix(pal.dim, pal.accent, pal.clamp(ts.value))
                    scale: 0.92 + 0.08 * ts.value
                }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: tile.text; font.family: pal.font; font.pixelSize: 16; font.weight: Font.DemiBold; color: tile.on ? pal.text : pal.dim }
            }
        }
        Ring { shown: tile.activeFocus; radius: 28 }
        MouseArea { id: tim; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tile.clicked() }
    }

    // one option: name left, control right
    // The "?" that ends a row: hardly there until the row is pointed at. lines: sentences, or
    // [choice, what it does]
    component Hint: Item {
        id: hi
        property string title
        property var lines: []
        property bool awake: false          // the row is pointed at
        readonly property bool open: app.hint === hi
        width: 40
        height: 48
        visible: lines.length > 0
        Component.onDestruction: if (app.hint === hi) app.hintOff()
        Rectangle {
            anchors.centerIn: parent
            width: 20
            height: 20
            radius: 10
            color: him.containsMouse ? pal.a(pal.accent, 0.3) : pal.a(pal.text, hi.awake ? 0.1 : 0)
            // the bubble starts as this and ends as it
            opacity: bubble.owner === hi ? 1 - bubble.ink : 1
            Behavior on color { ColorAnimation { duration: 160 } }
            Text { anchors.centerIn: parent; text: "?"; font.family: pal.font; font.pixelSize: 13; font.weight: Font.Bold; color: him.containsMouse ? pal.accent : hi.awake ? pal.dim : pal.faint; Behavior on color { ColorAnimation { duration: 160 } } }
        }
        MouseArea { id: him; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onContainsMouseChanged: app.hintOver(hi, containsMouse); onClicked: app.hintClick(hi) }
    }

    component Opt: Rectangle {
        id: opt
        property string label
        property var help: []
        property bool dimmed: false
        default property alias control: place.data
        width: parent?.width ?? 0
        height: parent?.height ?? 48
        radius: 15
        color: pal.a(pal.text, oh.hovered ? 0.075 : 0.05)
        Behavior on color { ColorAnimation { duration: 140 } }
        HoverHandler { id: oh }
        Hint { anchors.right: parent.right; height: opt.height; title: opt.label; lines: opt.help; awake: oh.hovered }
        Column {
            x: 18
            anchors.verticalCenter: parent.verticalCenter
            opacity: opt.dimmed ? 0.45 : 1
            Text { text: opt.label; font.family: pal.font; font.pixelSize: 14; color: pal.text }
        }
        Item {
            id: place
            opacity: opt.dimmed ? 0.45 : 1
            anchors.right: parent.right
            anchors.rightMargin: opt.help.length ? 40 : 12
            anchors.verticalCenter: parent.verticalCenter
            width: childrenRect.width
            height: childrenRect.height
        }
    }

    component Note: Row {
        id: nt
        property string text
        spacing: 9
        Text { anchors.verticalCenter: parent.verticalCenter; text: pal.g(0xF02FD); font.family: pal.icons; font.pixelSize: 16; color: pal.warn }
        Text { anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, nt.parent.width - 30); elide: Text.ElideRight; text: nt.text; font.family: pal.font; font.pixelSize: 13; color: pal.dim }
    }

    component Field: TextInput {
        id: field
        property string hint
        verticalAlignment: TextInput.AlignVCenter
        activeFocusOnTab: true
        font.family: pal.font
        font.pixelSize: 14
        color: pal.text
        selectionColor: pal.a(pal.accent, 0.5)
        selectByMouse: true
        clip: true
        Text { anchors.verticalCenter: parent.verticalCenter; visible: !field.text; text: field.hint; font: field.font; color: pal.faint }
    }

    component Switch: Item {
        id: sw
        property bool on: false
        signal toggled()
        property real radius: 14
        width: 48
        height: 28
        activeFocusOnTab: true
        Keys.onSpacePressed: toggled()
        Spring { id: k; omega: 20; zeta: 0.68; target: sw.on ? 1 : 0; Component.onCompleted: snap() }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -2
            radius: 16
            color: pal.accent
            opacity: 0.5 * pal.clamp(k.value)
            visible: opacity > 0.01
            layer.enabled: visible
            layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 16; autoPaddingEnabled: true }
        }
        Rectangle { anchors.fill: parent; radius: 14; color: pal.mix(pal.a(pal.text, 0.14), pal.accent, pal.clamp(k.value)) }
        Rectangle {
            x: 3 + 20 * k.value - (swm.pressed && sw.on ? 3 : 0)
            anchors.verticalCenter: parent.verticalCenter
            width: 22 + (swm.pressed ? 3 : 0)
            height: 22
            radius: 11
            color: sw.on ? Qt.lighter(pal.accent, 1.6) : pal.text
        }
        Ring { shown: sw.activeFocus }
        MouseArea { id: swm; anchors.fill: parent; anchors.margins: -8; cursorShape: Qt.PointingHandCursor; onClicked: sw.toggled() }
    }

    component Slider: Item {
        id: sl
        property real from: 0
        property real to: 100
        property real step: 1
        property real value: 0
        property string shownAs: ""
        property var take: null         // what to do with a typed number, where the value isn't what is shown
        signal moved(real v)
        property real radius: 10
        width: 270
        height: 32
        readonly property bool part: step < 1        // -1 to 1, shown in percent
        readonly property string label: shownAs || (part ? (value > 0 ? "+" : "") + Math.round(value * 100) + "%" : String(value))
        activeFocusOnTab: true
        Keys.onLeftPressed: nudge(-1)
        Keys.onRightPressed: nudge(1)
        function nudge(d) { const v = snapTo(value + d * step); if (v !== value) moved(v) }
        function snapTo(v) { return Number(Math.max(from, Math.min(to, Math.round((v - from) / step) * step + from)).toFixed(3)) }
        Spring { id: fs; omega: 26; zeta: 1; target: pal.clamp((sl.value - sl.from) / Math.max(1e-6, sl.to - sl.from)); Component.onCompleted: snap() }
        Item {
            id: track
            width: parent.width - 58
            height: parent.height
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 6; radius: 3; color: pal.a(pal.text, 0.14) }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(6, 9 + (parent.width - 18) * fs.value)
                height: 6
                radius: 3
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: pal.accentDeep }
                    GradientStop { position: 1; color: pal.accent }
                }
            }
            Rectangle {
                property real size: drag.pressed ? 23 : drag.containsMouse ? 21 : 18
                x: 9 + (parent.width - 18) * fs.value - width / 2
                anchors.verticalCenter: parent.verticalCenter
                width: size
                height: size
                radius: size / 2
                color: Qt.lighter(pal.accent, 1.55)
                border.width: 2
                border.color: pal.accent
                Behavior on size { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }
            }
            MouseArea {
                id: drag
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.PointingHandCursor
                function at(mx) {
                    const v = sl.snapTo(sl.from + pal.clamp((mx - 9) / (width - 18)) * (sl.to - sl.from))
                    if (v !== sl.value) sl.moved(v)
                }
                onPressed: m => at(m.x)
                onPositionChanged: m => { if (pressed) at(m.x) }
                onWheel: w => sl.nudge(w.angleDelta.y > 0 ? 1 : -1)
            }
        }
        // the number, to type another one over it
        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: -6
            anchors.verticalCenter: parent.verticalCenter
            width: 56
            height: 28
            radius: 9
            color: pal.a(pal.text, typed.activeFocus ? 0.12 : typedH.hovered ? 0.08 : 0)
            border.width: 1
            border.color: typed.activeFocus ? pal.a(pal.accent, 0.7) : "transparent"
            Behavior on color { ColorAnimation { duration: 140 } }
            HoverHandler { id: typedH; cursorShape: Qt.IBeamCursor }
            TextInput {
                id: typed
                anchors.fill: parent
                anchors.margins: 6
                horizontalAlignment: TextInput.AlignRight
                verticalAlignment: TextInput.AlignVCenter
                text: sl.label
                maximumLength: 7
                font.family: pal.font
                font.pixelSize: 13
                font.weight: Font.DemiBold
                font.features: ({ tnum: 1 })
                color: activeFocus ? pal.text : pal.dim
                selectionColor: pal.a(pal.accent, 0.5)
                selectByMouse: true
                clip: true
                onActiveFocusChanged: if (activeFocus) selectAll(); else take()
                function take() {
                    const n = parseFloat(text.replace(",", "."))
                    if (text !== sl.label && !isNaN(n) && sl.take) sl.take(n)
                    else if (text !== sl.label && !isNaN(n)) { const v = sl.snapTo(sl.part ? n / 100 : n); if (v !== sl.value) sl.moved(v) }
                    text = Qt.binding(() => sl.label)
                }
                Keys.onReturnPressed: { take(); sl.forceActiveFocus() }
                Keys.onEnterPressed: { take(); sl.forceActiveFocus() }
                Keys.onEscapePressed: { text = Qt.binding(() => sl.label); sl.forceActiveFocus() }
                Keys.onUpPressed: { take(); sl.nudge(1); selectAll() }
                Keys.onDownPressed: { take(); sl.nudge(-1); selectAll() }
            }
        }
        Ring { shown: sl.activeFocus }
    }

    // segments with a gliding pill
    component Choice: Item {
        id: ch
        property var options: []
        property var value
        property real fit: 340          // squeezed when wider than this
        signal picked(var v)
        readonly property int sel: options.findIndex(o => o[0] === value)
        readonly property real tight: Math.min(1, fit / Math.max(1, segs.implicitWidth + 8))
        property real radius: 17
        width: (segs.implicitWidth + 8) * tight
        height: 34
        activeFocusOnTab: true
        function step(d) { const n = Math.max(0, Math.min(options.length - 1, sel + d)); if (n !== sel) picked(options[n][0]) }
        Keys.onLeftPressed: step(-1)
        Keys.onRightPressed: step(1)
        Rectangle { anchors.fill: parent; radius: 17; color: pal.a(pal.text, 0.07) }
        Item {
            width: segs.implicitWidth + 8
            height: 34
            scale: ch.tight
            transformOrigin: Item.Left
            Spring { id: cx; omega: 18; zeta: 0.78; target: { segs.implicitWidth; return rep.itemAt(ch.sel)?.x ?? 0 } }
            Spring { id: cw; omega: 18; zeta: 0.78; target: { segs.implicitWidth; return rep.itemAt(ch.sel)?.width ?? 0 } }
            Component.onCompleted: Qt.callLater(() => { cx.snap(); cw.snap() })
            Rectangle {
                visible: ch.sel >= 0
                x: 4 + cx.value
                y: 3
                width: Math.max(0, cw.value)
                height: 28
                radius: 14
                color: pal.mix(pal.room, pal.accent, 0.42)
                border.width: 1
                border.color: pal.a(pal.accent, 0.75)
            }
            Row {
                id: segs
                x: 4
                height: parent.height
                Repeater {
                    id: rep
                    model: ch.options
                    Item {
                        id: seg
                        required property var modelData
                        required property int index
                        width: segT.implicitWidth + 26
                        height: 34
                        Text {
                            id: segT
                            anchors.centerIn: parent
                            text: seg.modelData[1]
                            font.family: pal.font
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: ch.sel === seg.index || segM.containsMouse ? pal.text : pal.dim
                        }
                        MouseArea { id: segM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ch.picked(seg.modelData[0]) }
                    }
                }
            }
        }
        Ring { shown: ch.activeFocus }
    }

    component AppPick: Column {
        id: ap
        property string label
        property string kind
        property string noun
        property var list: []
        readonly property var get: app.fetching[kind] ?? null
        // apps to install
        readonly property var offers: (app.info?.offers[kind] ?? []).filter(o => !list.some(e => e[0] === o[1]))
        property string value
        property var asking: null        // a proprietary app, before it is installed
        property var held: null          // the same, still there while its warning folds away
        onAskingChanged: if (asking) { held = asking; turn.from = shop.height }
        signal picked(string v)
        width: parent.width
        spacing: 9
        Head { text: ap.label }
        Flow {
            width: parent.width
            spacing: 8
            Repeater {
                // one set by hand stays in the list
                model: ap.list.concat(ap.value && !ap.list.some(e => e[0] === ap.value) ? [[ap.value, ap.value]] : [])
                Rectangle {
                    id: chip
                    required property var modelData
                    readonly property bool on: ap.value === modelData[0]
                    width: chipT.implicitWidth + 40
                    height: 42
                    radius: 21
                    color: on ? pal.mix(pal.room, pal.accent, 0.36) : pal.a(pal.text, chipM.containsMouse ? 0.12 : 0.065)
                    border.width: on ? 1.5 : 1
                    border.color: on ? pal.accent : "transparent"
                    scale: chipM.pressed ? 0.95 : 1
                    Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                    Behavior on color { ColorAnimation { duration: 160 } }
                    activeFocusOnTab: true
                    Keys.onSpacePressed: ap.picked(modelData[0])
                    Ring { shown: chip.activeFocus }
                    Text { id: chipT; anchors.centerIn: parent; text: chip.modelData[1]; font.family: pal.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: chip.on ? pal.text : pal.dim }
                    MouseArea { id: chipM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ap.picked(chip.modelData[0]) }
                }
            }
            Text { textFormat: Text.PlainText; visible: !!ap.get && (ap.get.busy || ap.get.failed); width: Math.min(implicitWidth, ap.width); wrapMode: Text.Wrap; height: Math.max(42, implicitHeight); verticalAlignment: Text.AlignVCenter; text: Lang.said(ap.get?.note) || Lang.t("Starting"); font.family: pal.font; font.pixelSize: 14; color: ap.get?.failed ? pal.warn : pal.dim }
            Text { visible: ap.list.length === 0 && !ap.value && ap.offers.length === 0; height: 42; verticalAlignment: Text.AlignVCenter; text: Lang.t("None installed"); font.family: pal.font; font.pixelSize: 14; color: pal.faint }
        }
        // the menu and the warning share this place, and turn into each other
        Item {
            id: turn
            width: ap.width
            property real from: 0            // the menu rolls up behind the warning, the place it takes doesn't
            visible: shop.here || ask.visible
            height: (ap.asking ? from : shop.here ? shop.height : 0) * (1 - pal.clamp(ask.t)) + ask.full * Math.max(0, ask.t)
            Rectangle {
                id: ask
                readonly property real t: come.value
                readonly property real full: askCol.y + askCol.implicitHeight + 18
                readonly property var why: ap.held?.[4] ?? ["", "", ""]
                property real beat: 0
                visible: t > 0.005
                enabled: !!ap.asking
                width: ap.width
                height: turn.height
                radius: 20
                opacity: pal.clamp(t * 1.7)
                color: pal.mix(pal.room, pal.danger, 0.13 + 0.05 * beat)
                Spring { id: come; omega: 13; zeta: ap.asking ? 0.82 : 1; target: ap.asking ? 1 : 0 }
                onEnabledChanged: if (enabled) { terms.open = false; slam.restart(); no.forceActiveFocus() }
                // it lands with a jolt
                transform: Translate { id: jolt }
                SequentialAnimation {
                    id: slam
                    PauseAnimation { duration: 150 }
                    NumberAnimation { target: jolt; property: "x"; to: 7; duration: 45 }
                    NumberAnimation { target: jolt; property: "x"; to: -6; duration: 60 }
                    NumberAnimation { target: jolt; property: "x"; to: 3; duration: 60 }
                    NumberAnimation { target: jolt; property: "x"; to: 0; duration: 90; easing.type: Easing.OutQuad }
                }
                SequentialAnimation on beat {
                    running: ask.visible
                    loops: Animation.Infinite
                    NumberAnimation { to: 1; duration: 850; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0; duration: 1150; easing.type: Easing.InOutSine }
                }
                ClippingRectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: "transparent"
                    Item {
                        id: tape
                        width: parent.width
                        height: 16
                        clip: true
                        Rectangle { anchors.fill: parent; color: "#0b0607" }
                        Row {
                            x: -40
                            spacing: 14
                            NumberAnimation on x { running: ask.visible; from: -40; to: -12; duration: 1500; loops: Animation.Infinite }
                            Repeater {
                                model: Math.ceil(tape.width / 28) + 3
                                Rectangle { y: -8; width: 14; height: 32; color: pal.danger; antialiasing: true; transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.8, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) } }
                            }
                        }
                    }
                    Rectangle {
                        y: tape.height
                        width: parent.width
                        height: 120
                        gradient: Gradient {
                            GradientStop { position: 0; color: pal.a(pal.danger, 0.20 + 0.14 * ask.beat) }
                            GradientStop { position: 1; color: pal.a(pal.danger, 0) }
                        }
                    }
                    Column {
                        id: askCol
                        x: 22
                        y: tape.height + 18
                        width: parent.width - 44
                        spacing: 12
                        Row {
                            spacing: 14
                            Text { anchors.verticalCenter: parent.verticalCenter; text: pal.g(0xF068C); font.family: pal.icons; font.pixelSize: 42; color: pal.danger; scale: 1 + 0.07 * ask.beat }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text { text: Lang.t("Proprietary software"); font.family: pal.font; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 2; font.capitalization: Font.AllUppercase; color: pal.danger }
                                Text { text: ap.held?.[2] ?? ""; font.family: pal.font; font.pixelSize: 24; font.weight: Font.Bold; color: pal.text }
                            }
                        }
                        Text { width: parent.width; wrapMode: Text.Wrap; text: Lang.t(ask.why[0]) + Lang.t(" Installing it binds you to its terms."); font.family: pal.font; font.pixelSize: 14; lineHeight: 1.2; color: pal.a(pal.text, 0.82) }
                        // its terms, right here: there may be no browser yet
                        Rectangle {
                            id: terms
                            property bool open: false
                            property string text: ""
                            property string about: ""
                            onOpenChanged: load()
                            function load() { if (open && !reader.running && (!text || about !== ap.held[0])) { text = ""; about = ap.held[0]; reader.running = true } }
                            width: parent.width
                            visible: height > 0.5
                            height: 250 * Math.max(0, unfold.value)
                            opacity: pal.clamp(unfold.value)
                            radius: 13
                            color: Qt.rgba(0, 0, 0, 0.36)
                            clip: true
                            Spring { id: unfold; omega: 15; zeta: 1; target: terms.open ? 1 : 0 }
                            Process {
                                id: reader
                                command: ["python3", Quickshell.shellPath("setup.py"), "terms", terms.about]
                                stdout: StdioCollector { onStreamFinished: if (text && terms.about === ap.held[0]) { termsRoll.contentY = 0; terms.text = text.trim() } }
                                onExited: code => { if (terms.about !== ap.held[0]) { terms.text = ""; terms.load() } else if (code !== 0) { terms.text = Lang.t("Couldn't load it. It is at ") + ask.why[2]; terms.about = "" } }
                            }
                            Flickable {
                                id: termsRoll
                                anchors.fill: parent
                                contentHeight: termsT.implicitHeight + 28
                                boundsBehavior: Flickable.StopAtBounds
                                Text { id: termsT; x: 16; y: 14; width: parent.width - 36; wrapMode: Text.Wrap; textFormat: Text.PlainText; text: terms.text || Lang.t("Loading"); font.family: pal.font; font.pixelSize: 12; lineHeight: 1.25; color: pal.dim }
                            }
                            Rectangle {
                                anchors.right: parent.right
                                anchors.rightMargin: 5
                                visible: termsRoll.contentHeight > termsRoll.height
                                y: 8 + (parent.height - 16 - height) * pal.clamp(termsRoll.contentY / Math.max(1, termsRoll.contentHeight - termsRoll.height))
                                width: 3
                                height: 34
                                radius: 1.5
                                color: pal.a(pal.danger, 0.7)
                            }
                        }
                        Item {
                            width: parent.width
                            height: 44
                            Btn { quiet: true; x: -14; text: terms.open ? Lang.t("Hide the terms") : Lang.t("Read the terms"); onClicked: terms.open = !terms.open }
                            Row {
                                anchors.right: parent.right
                                spacing: 8
                                Btn { id: no; text: Lang.t("Cancel"); onClicked: ap.asking = null }
                                // held down, not clicked: nobody accepts this by accident
                                Rectangle {
                                    id: yes
                                    property bool down: yesM.pressed
                                    property bool key: false
                                    readonly property bool holding: (down || key) && !!ap.asking
                                    property real fill: 0
                                    width: yesT.implicitWidth + 44
                                    height: 42
                                    radius: 21
                                    color: pal.a(pal.danger, yesM.containsMouse ? 0.26 : 0.18)
                                    border.width: 1
                                    border.color: pal.a(pal.danger, 0.8)
                                    scale: 1 - 0.04 * fill
                                    activeFocusOnTab: true
                                    onActiveFocusChanged: if (!activeFocus) key = false
                                    onHoldingChanged: { drain.stop(); soak.stop(); if (holding) soak.start(); else drain.start() }
                                    Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { e.accepted = true; if (!e.isAutoRepeat) key = true } }
                                    Keys.onReleased: e => { if (!e.isAutoRepeat && (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) { e.accepted = true; key = false } }
                                    NumberAnimation { id: soak; target: yes; property: "fill"; to: 1; duration: 1500 * (1 - yes.fill); onFinished: { const offer = ap.asking; yes.key = false; ap.asking = null; if (offer) app.getApp(ap.kind, offer) } }
                                    NumberAnimation { id: drain; target: yes; property: "fill"; to: 0; duration: 260; easing.type: Easing.OutCubic }
                                    ClippingRectangle {
                                        anchors.fill: parent
                                        radius: parent.radius
                                        color: "transparent"
                                        Rectangle { width: parent.width * yes.fill; height: parent.height; color: pal.a(pal.danger, 0.75) }
                                    }
                                    Text { id: yesT; anchors.centerIn: parent; text: Lang.t("Hold to accept"); font.family: pal.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: pal.text }
                                    MouseArea { id: yesM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor }
                                    Ring { shown: yes.activeFocus }
                                }
                            }
                        }
                    }
                }
                Rectangle { anchors.fill: parent; radius: parent.radius; color: "transparent"; border.width: 1.5; border.color: pal.a(pal.danger, 0.5 + 0.5 * ask.beat) }
            }
            // a button that unrolls into a menu of what can be installed
            Rectangle {
                id: shop
                readonly property bool open: app.shop === ap.kind
                readonly property real t: Math.max(0, unroll.value)
                visible: here && ask.t < 0.995
                readonly property bool here: ap.offers.length > 0 && !ap.get?.busy
                enabled: !ap.asking
                opacity: pal.clamp(1 - ask.t * 2)
                width: pal.lerp(shopName.implicitWidth + 78, ap.width, Math.min(1, t))
                height: 42 + (ap.offers.length * 54 + 12) * t
                radius: 21
                clip: true
                color: pal.a(pal.text, open ? 0.06 : shopM.containsMouse ? 0.13 : 0.075)
                border.width: 1
                border.color: pal.a(pal.accent, 0.45 * pal.clamp(t))
                Behavior on color { ColorAnimation { duration: 160 } }
                activeFocusOnTab: true
                Keys.onSpacePressed: app.shop = open ? "" : ap.kind
                Ring { shown: shop.activeFocus }
                Spring { id: unroll; omega: 17; zeta: shop.open ? 0.76 : 1; target: shop.open ? 1 : 0 }
                Text { x: 17; height: 42; verticalAlignment: Text.AlignVCenter; text: pal.g(0xF01DA); font.family: pal.icons; font.pixelSize: 18; color: pal.accent }
                Text { id: shopName; x: 41; height: 42; verticalAlignment: Text.AlignVCenter; text: ap.list.length ? Lang.t("Install another") : Lang.t("Install ") + ap.noun; font.family: pal.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: pal.text }
                Text { x: parent.width - 32; height: 42; verticalAlignment: Text.AlignVCenter; text: pal.g(0xF0140); rotation: 180 * shop.t; font.family: pal.icons; font.pixelSize: 18; color: pal.dim }
                MouseArea { id: shopM; width: parent.width; height: 42; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: app.shop = shop.open ? "" : ap.kind }
                Repeater {
                    model: ap.offers
                    Rectangle {
                        id: ware
                        required property var modelData
                        required property int index
                        readonly property real t: pal.clamp(shop.t * 1.9 - 0.5 - index * 0.13)
                        readonly property var closed: modelData[4] ?? null
                        x: 8
                        y: 46 + index * 54 - 12 * (1 - t)
                        width: parent.width - 16
                        height: 50
                        radius: 15
                        opacity: t
                        visible: t > 0.01
                        enabled: shop.open
                        color: pal.a(pal.accent, wareM.containsMouse || activeFocus ? 0.18 : 0)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        activeFocusOnTab: shop.open
                        function take() { app.shop = ""; if (closed) ap.asking = modelData; else app.getApp(ap.kind, modelData) }
                        Keys.onSpacePressed: take()
                        Column {
                            x: 14
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1
                            Row {
                                spacing: 8
                                Text { text: ware.modelData[2]; font.family: pal.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: pal.text }
                                Rectangle {
                                    visible: !!ware.closed
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: closedT.implicitWidth + 14
                                    height: 17
                                    radius: 8.5
                                    color: pal.a(pal.danger, 0.16)
                                    border.width: 1
                                    border.color: pal.a(pal.danger, 0.5)
                                    Text { id: closedT; anchors.centerIn: parent; text: Lang.t("Proprietary"); font.family: pal.font; font.pixelSize: 10; font.weight: Font.DemiBold; color: pal.danger }
                                }
                            }
                            Text { text: Lang.t(ware.modelData[3]); font.family: pal.font; font.pixelSize: 12; color: pal.dim }
                        }
                        Text { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; text: pal.g(0xF01DA); font.family: pal.icons; font.pixelSize: 19; color: wareM.containsMouse ? pal.accent : pal.faint }
                        MouseArea { id: wareM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ware.take() }
                    }
                }
            }
        }
    }

    component Caps: Row {
        id: caps
        property var keys: ""
        property var parts: keys ? Lang.keys(Format.prettyKeys(keys)) : []
        spacing: 4
        Repeater {
            model: caps.parts
            Rectangle {
                id: cap
                required property var modelData
                width: Math.max(26, capT.implicitWidth + 16)
                height: 26
                radius: 7
                color: pal.a(pal.text, 0.11)
                border.width: 1
                border.color: pal.a(pal.text, 0.13)
                Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
                    height: 2
                    radius: 1
                    color: Qt.rgba(0, 0, 0, 0.25)
                }
                Text { id: capT; anchors.centerIn: parent; anchors.verticalCenterOffset: -1; text: cap.modelData; font.family: pal.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: pal.text }
            }
        }
    }

    component Mini: Rectangle {
        id: mini
        property int glyph
        property bool shown: false
        signal clicked()
        width: 24
        height: 24
        radius: 12
        color: pal.a(pal.text, mim.containsMouse ? 0.16 : 0)
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 120 } }
        Text { anchors.centerIn: parent; text: pal.g(mini.glyph); font.family: pal.icons; font.pixelSize: 14; color: pal.dim }
        MouseArea { id: mim; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mini.clicked() }
    }

    component KeyRow: Rectangle {
        id: row
        property var act
        readonly property var keys: { app.c; return app.keysOf(act) }
        readonly property bool changed: { app.c; return act.group === "mine" ? !keys || !app.sameKeys(keys, act.keys) : app.c.keys[act.id] !== undefined }
        readonly property bool listening: app.capturing?.id === act.id
        readonly property var replaces: { app.c; const b = app.foreign(keys); return b && act.group !== "media" && b.own !== act.id && b.label !== act.label ? b : null }
        width: parent?.width ?? 0
        height: 42
        radius: 13
        color: listening ? pal.a(pal.accent, 0.16) : pal.a(pal.text, rowH.hovered ? 0.08 : 0.045)
        border.width: 1
        border.color: listening ? pal.a(pal.accent, 0.7) : "transparent"
        Behavior on color { ColorAnimation { duration: 140 } }
        HoverHandler { id: rowH }
        activeFocusOnTab: true
        Keys.onSpacePressed: app.startCapture(act)
        Ring { shown: row.activeFocus }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: row.listening ? app.endCapture() : app.startCapture(row.act) }
        Row {
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            Text { id: actT; text: Lang.said(row.act.label); font.family: pal.font; font.pixelSize: 14; color: row.keys ? pal.text : pal.faint }
            Text {
                anchors.baseline: actT.baseline
                visible: !!row.replaces && !row.listening
                width: Math.min(implicitWidth, 170)
                elide: Text.ElideRight
                text: Lang.t("replaces ") + Lang.lower(Lang.said(row.replaces?.label ?? ""))
                font.family: pal.font
                font.pixelSize: 12
                color: pal.a(pal.warn, 0.85)
            }
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 9
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            // back to the default, and off
            Loader { active: row.changed; anchors.verticalCenter: parent.verticalCenter; sourceComponent: Mini { shown: rowH.hovered && !row.listening; glyph: 0xF0450; onClicked: { app.endCapture(); app.setKeys(row.act, app.defaultKeys(row.act)) } } }
            Loader { active: !!row.keys; anchors.verticalCenter: parent.verticalCenter; sourceComponent: Mini { shown: rowH.hovered && !row.listening; glyph: 0xF0156; onClicked: { app.endCapture(); app.setKeys(row.act, false) } } }
            Caps { visible: !row.listening && !!row.keys; anchors.verticalCenter: parent.verticalCenter; parts: !row.keys ? [] : Lang.keys(Format.prettyKeys(row.keys)).map(p => /^XF86[^+]*$/.test(row.keys) ? p + Lang.t(" key") : p) }
            Caps { visible: row.listening && app.heldMods.length > 0; anchors.verticalCenter: parent.verticalCenter; parts: app.heldMods.map(m => Lang.keys(Format.prettyKeys(m))[0]) }
            Text {
                visible: row.listening || !row.keys
                anchors.verticalCenter: parent.verticalCenter
                rightPadding: 6
                text: row.listening ? Lang.t("Press keys…") : Lang.t("Off")
                font.family: pal.font
                font.pixelSize: 13
                color: row.listening ? pal.accent : pal.faint
            }
        }
    }
}
