import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io

// Screenshot annotation inside the morphed bar. It opens as a small pop-out with
// the tools along the bottom; clicking the picture while no tool is picked grows
// it into the full editor (and back). Marks are kept in image pixels, so the
// export is always at the screenshot's own resolution.
Item {
    id: editor

    property real reveal: 1
    property string fontFamily: ""
    property real pixelRatio: 1          // the window's real (fractional) scale; 1 image px = 1 device px at 100%
    property real maxWidth: 1600         // room for the expanded editor
    property real maxHeight: 1000

    signal dismissed()
    signal exporting(string kind)        // the picture is grabbed; the file follows
    signal exported(bool ok, string path)

    readonly property string cacheDir: Quickshell.env("HOME") + "/.cache/quickshell-shot"
    // From the settings, else Screenshots in the pictures folder (which may be localised).
    readonly property string saveDir: ShellConfig.screenshotDir || pictures + "/Screenshots"
    property string pictures: Quickshell.env("XDG_PICTURES_DIR") || Quickshell.env("HOME") + "/Pictures"
    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/user-dirs.dirs"
        printErrors: false
        onLoaded: {
            const found = text().match(/^XDG_PICTURES_DIR="(.+)"/m)
            if (found && !Quickshell.env("XDG_PICTURES_DIR")) editor.pictures = found[1].replace(/^\$HOME/, Quickshell.env("HOME")).replace(/\/$/, "")
        }
    }

    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"
    readonly property color base: Theme.colors.barAccent ?? "#ffffff"
    readonly property color accent: Qt.hsla(base.hslHue, base.hslSaturation, Math.max(base.hslLightness, 0.55), 1)
    readonly property color red: Theme.colors.critRed ?? "#d60404"
    // Ink colours; red is the default, the second follows the theme.
    readonly property var inks: [Theme.colors.critRed ?? "#d60404", accent, Theme.colors.warnYellow ?? "#faff00",
                                 Theme.colors.goodGreen ?? "#00d916", Theme.colors.skyBlue ?? "#4fc3f7", "#ffffff", "#111111"]
    readonly property var sizes: [2, 4, 8]       // stroke width in logical px, scaled to image px
    readonly property var blurs: [24, 44, 64]

    // Editing state
    property string source: ""
    property bool expanded: false
    property string tool: ""             // "", select, crop, blur, arrow, circle, pen
    property int selected: -1            // select tool: the picked mark
    property int editing: -1             // the mark being moved; the draft stands in for it
    property string hover: ""            // select tool: the handle under the pointer, for the cursor
    property int inkIndex: 0
    property int sizeIndex: 1
    property bool filled: false
    property bool busy: false
    property var marks: []
    property var crop: Qt.rect(0, 0, 1, 1)
    property var past: []                // undo states: { marks, crop }
    property var future: []
    property var draft: null             // the mark being drawn

    readonly property bool ready: photo.status === Image.Ready
    readonly property real imageWidth: Math.max(1, photo.implicitWidth)
    readonly property real imageHeight: Math.max(1, photo.implicitHeight)
    readonly property color ink: inks[inkIndex]
    readonly property real strokeWidth: sizes[sizeIndex] * pixelRatio

    // Layout
    readonly property real pad: 18
    readonly property real topPad: 18
    readonly property real gap: 14
    readonly property real toolbarHeight: 36
    readonly property real chrome: topPad + gap + toolbarHeight + 16
    // Never narrower than the toolbar, which grows when expanded.
    readonly property real minWidth: Math.max(560, tools.implicitWidth + actions.implicitWidth + 2 * pad + 24)
    // While cropping the whole shot is shown; otherwise just the crop.
    readonly property var region: tool === "crop" ? Qt.rect(0, 0, imageWidth, imageHeight) : crop
    readonly property real capScale: (expanded ? 1 : 0.75) / pixelRatio
    readonly property real boxWidth: expanded ? maxWidth - 2 * pad : 560 - 2 * pad
    readonly property real boxHeight: expanded ? maxHeight - chrome : 300
    readonly property real fitScale: Math.min(boxWidth / region.width, boxHeight / region.height, capScale)

    implicitWidth: Math.max(minWidth, Math.round(region.width * fitScale) + 2 * pad)
    // Small crops sit centred in a picture area that keeps some height.
    implicitHeight: Math.max(160, Math.round(region.height * fitScale)) + chrome

    function load(path) {
        discard()
        spent = false
        selected = -1
        editing = -1
        source = ""
        source = "file://" + path
        if (!ready) return false
        marks = []
        past = []
        future = []
        draft = null
        tool = ""
        inkIndex = 0
        expanded = false
        busy = false
        crop = Qt.rect(0, 0, imageWidth, imageHeight)
        regionX.snap(); regionY.snap(); regionW.snap(); regionH.snap(); cap.snap()
        return true
    }
    // Deletes the shot's file once the editor is done with it; what is on screen stays
    // in memory while the panel fades. Only files in the cache are touched.
    function discard() {
        const path = source.toString().replace(/^file:\/\//, "")
        if (path.startsWith(cacheDir + "/")) Quickshell.execDetached(["rm", "-f", path])
        spent = true
        if (!visible) source = ""
    }
    // Done with the shot: the picture goes too, once it is out of sight.
    property bool spent: true
    onVisibleChanged: if (!visible && spent) source = ""
    function reset() {
        forceActiveFocus()
    }

    function remember() {
        past = past.concat([{ marks: marks, crop: crop }])
        future = []
    }
    // Ends a drag the pointer still holds as if it was let go here; switching tools or
    // exporting halfway would leave the mark hidden behind its draft.
    function settle() {
        if (dragMode !== "") release(viewScale)
    }
    function undo() {
        if (dragCrop) settle()
        if (!past.length || busy) return
        draft = null
        editing = -1
        dragMode = ""
        future = future.concat([{ marks: marks, crop: crop }])
        const s = past[past.length - 1]
        past = past.slice(0, -1)
        marks = s.marks
        crop = s.crop
        if (selected >= marks.length) selected = -1
    }
    function redo() {
        if (dragCrop) settle()
        if (!future.length || busy) return
        draft = null
        editing = -1
        dragMode = ""
        past = past.concat([{ marks: marks, crop: crop }])
        const s = future[future.length - 1]
        future = future.slice(0, -1)
        marks = s.marks
        crop = s.crop
        if (selected >= marks.length) selected = -1
    }
    function pickTool(name) {
        if (busy) return
        settle()
        tool = tool === name ? "" : name
        selected = -1
        hover = ""
    }

    // Select tool: picking, moving and resizing marks that are already placed.
    readonly property var selectedMark: selected >= 0 && selected < marks.length ? marks[selected] : null

    function replaceMark(i, m) {
        remember()
        const next = marks.slice()
        next[i] = m
        marks = next
    }
    function deleteSelected() {
        if (!selectedMark) return
        draft = null
        editing = -1
        dragMode = ""
        remember()
        marks = marks.filter((m, i) => i !== selected)
        selected = -1
    }
    // Picking a mark shows its colour and size in the toolbar; changing them
    // afterwards restyles it.
    property bool syncing: false
    function adoptStyle(m) {
        syncing = true
        if (m.kind === "blur") {
            const b = blurs.indexOf(m.strength)
            if (b !== -1) sizeIndex = b
        } else {
            const c = inks.findIndex(k => k.toString() === m.color)
            if (c !== -1) inkIndex = c
            const s = sizes.findIndex(z => Math.abs(z * pixelRatio - m.width) < 0.01)
            if (s !== -1) sizeIndex = s
            if (m.kind === "circle") filled = m.filled
        }
        syncing = false
    }
    function restyle(what) {
        const m = selectedMark
        if (syncing || tool !== "select" || !m || dragMode !== "") return
        const d = Object.assign({}, m)
        if (what === "size") {
            if (m.kind === "blur") d.strength = blurs[sizeIndex]
            else d.width = sizes[sizeIndex] * pixelRatio
        } else if (what === "ink" && m.kind !== "blur") d.color = inks[inkIndex].toString()   // `ink` may not have caught up yet
        else if (what === "fill" && m.kind === "circle") d.filled = filled
        else return
        if (d.strength === m.strength && d.width === m.width && d.color === m.color && d.filled === m.filled) return
        replaceMark(selected, d)
    }
    onInkIndexChanged: restyle("ink")
    onSizeIndexChanged: restyle("size")
    onFilledChanged: restyle("fill")

    function markBounds(m) {
        if (m.kind === "arrow")
            return Qt.rect(Math.min(m.x1, m.x2), Math.min(m.y1, m.y2), Math.abs(m.x2 - m.x1), Math.abs(m.y2 - m.y1))
        if (m.kind === "pen") {
            var l = Infinity, t = Infinity, r = -Infinity, b = -Infinity
            for (const q of m.points) {
                l = Math.min(l, q.x); r = Math.max(r, q.x)
                t = Math.min(t, q.y); b = Math.max(b, q.y)
            }
            return Qt.rect(l, t, r - l, b - t)
        }
        return Qt.rect(m.x, m.y, m.w, m.h)
    }
    function segmentDistance(p, x1, y1, x2, y2) {
        const dx = x2 - x1, dy = y2 - y1
        const len2 = dx * dx + dy * dy
        const u = len2 > 0 ? Math.max(0, Math.min(1, ((p.x - x1) * dx + (p.y - y1) * dy) / len2)) : 0
        return Math.hypot(p.x - x1 - u * dx, p.y - y1 - u * dy)
    }
    // `loose` also counts the inside of open circles, as a fallback when nothing
    // is hit on its stroke.
    function hitsMark(m, p, slack, loose) {
        if (m.kind === "arrow") return segmentDistance(p, m.x1, m.y1, m.x2, m.y2) < slack + m.width * 2
        if (m.kind === "pen") {
            for (var i = 1; i < m.points.length; i++) {
                const a = m.points[i - 1], b = m.points[i]
                if (segmentDistance(p, a.x, a.y, b.x, b.y) < slack + m.width / 2) return true
            }
            return false
        }
        if (m.kind === "blur")
            return p.x > m.x - slack && p.x < m.x + m.w + slack && p.y > m.y - slack && p.y < m.y + m.h + slack
        const rx = m.w / 2, ry = m.h / 2
        if (rx < 1 || ry < 1) return p.x > m.x - slack && p.x < m.x + m.w + slack && p.y > m.y - slack && p.y < m.y + m.h + slack
        const n = Math.hypot((p.x - m.x - rx) / rx, (p.y - m.y - ry) / ry)
        if (m.filled || loose) return n <= 1 + slack / Math.min(rx, ry)
        return Math.abs(n - 1) * Math.min(rx, ry) < slack + m.width / 2
    }
    // Arrows have a handle on each end; everything else resizes by its box,
    // edges and corners alike, like the crop frame.
    function handleAt(m, p, slack) {
        if (m.kind === "arrow") {
            if (Math.hypot(p.x - m.x2, p.y - m.y2) < slack * 1.3) return "p2"
            if (Math.hypot(p.x - m.x1, p.y - m.y1) < slack * 1.3) return "p1"
            return ""
        }
        const c = markBounds(m)
        const nearL = Math.abs(p.x - c.x) < slack, nearR = Math.abs(p.x - (c.x + c.width)) < slack
        const nearT = Math.abs(p.y - c.y) < slack, nearB = Math.abs(p.y - (c.y + c.height)) < slack
        const withinX = p.x > c.x - slack && p.x < c.x + c.width + slack
        const withinY = p.y > c.y - slack && p.y < c.y + c.height + slack
        var edges = ""
        if (withinY && nearL) edges += "l"
        else if (withinY && nearR) edges += "r"
        if (withinX && nearT) edges += "t"
        else if (withinX && nearB) edges += "b"
        return edges
    }
    // What a press at `p` would grab: { index, handle } with handle "move", an
    // arrow end or box edges; null for nothing. The topmost mark wins.
    function hitTest(p, scale) {
        const slack = 9 / scale
        const s = selectedMark
        if (s) {
            const h = handleAt(s, p, slack)
            if (h !== "") return { index: selected, handle: h }
        }
        for (var i = marks.length - 1; i >= 0; i--)
            if (hitsMark(marks[i], p, slack, false)) return { index: i, handle: "move" }
        if (s) {
            const b = markBounds(s)
            if (p.x > b.x && p.x < b.x + b.width && p.y > b.y && p.y < b.y + b.height) return { index: selected, handle: "move" }
        }
        for (i = marks.length - 1; i >= 0; i--)
            if (hitsMark(marks[i], p, slack, true)) return { index: i, handle: "move" }
        return null
    }
    // `m` moved or reshaped by a drag from `s` to `p`.
    function transformMark(m, mode, s, p, square) {
        const d = Object.assign({}, m)
        if (mode === "move") {
            var dx = p.x - s.x, dy = p.y - s.y
            if (m.kind === "blur") {
                dx = Math.max(-m.x, Math.min(imageWidth - m.x - m.w, dx))
                dy = Math.max(-m.y, Math.min(imageHeight - m.y - m.h, dy))
            }
            if (m.kind === "arrow") {
                d.x1 += dx; d.x2 += dx; d.y1 += dy; d.y2 += dy
            } else if (m.kind === "pen") {
                d.points = m.points.map(q => Qt.point(q.x + dx, q.y + dy))
            } else {
                d.x += dx; d.y += dy
            }
            return d
        }
        if (mode === "p1" || mode === "p2") {
            d["x" + mode[1]] = p.x
            d["y" + mode[1]] = p.y
            return d
        }
        const b = markBounds(m)
        const q = m.kind === "blur" ? clampPoint(p) : p
        var x0 = b.x, y0 = b.y, x1 = b.x + b.width, y1 = b.y + b.height
        if (mode.indexOf("l") !== -1) x0 = q.x
        if (mode.indexOf("r") !== -1) x1 = q.x
        if (mode.indexOf("t") !== -1) y0 = q.y
        if (mode.indexOf("b") !== -1) y1 = q.y
        if (square && m.kind === "circle") {
            const horiz = /[lr]/.test(mode), vert = /[tb]/.test(mode)
            var w = x1 - x0, h = y1 - y0
            const side = horiz && vert ? Math.max(Math.abs(w), Math.abs(h)) : horiz ? Math.abs(w) : Math.abs(h)
            w = (w < 0 ? -1 : 1) * side
            h = (h < 0 ? -1 : 1) * side
            if (mode.indexOf("l") !== -1) x0 = x1 - w; else x1 = x0 + w
            if (mode.indexOf("t") !== -1) y0 = y1 - h; else y1 = y0 + h
        }
        if (m.kind === "pen") {
            // Stretch the stroke into the new box (flipping if dragged past the other side).
            const sx = b.width > 0.5 ? (x1 - x0) / b.width : 1
            const sy = b.height > 0.5 ? (y1 - y0) / b.height : 1
            d.points = m.points.map(r => Qt.point(x0 + (r.x - b.x) * sx, y0 + (r.y - b.y) * sy))
            return d
        }
        d.x = Math.min(x0, x1)
        d.y = Math.min(y0, y1)
        d.w = Math.abs(x1 - x0)
        d.h = Math.abs(y1 - y0)
        return d
    }
    function selectCursor(handle, pressed) {
        switch (handle) {
        case "move": return pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        case "p1": case "p2": return Qt.CrossCursor
        case "l": case "r": return Qt.SizeHorCursor
        case "t": case "b": return Qt.SizeVerCursor
        case "lt": case "rb": return Qt.SizeFDiagCursor
        case "rt": case "lb": return Qt.SizeBDiagCursor
        }
        return Qt.ArrowCursor
    }
    function toggleExpanded() {
        if (!busy) expanded = !expanded
    }

    // Copy or save: grab the annotated picture at full size, then crop and write it.
    // `file` names the saved file (Save As); otherwise it is named by the time.
    function exportAs(kind, file) {
        if (busy || !ready) return
        settle()
        tool = ""
        draft = null
        naming = false
        busy = true
        const stamp = Qt.formatDateTime(new Date(), "yyyyMMdd-HHmmss")
        const out = file ? file
                  : kind === "save" ? saveDir + "/screenshot-" + stamp + ".png"
                  : cacheDir + "/copied-" + stamp + ".png"
        const c = crop
        const geometry = c.width + "x" + c.height + "+" + c.x + "+" + c.y
        const raw = cacheDir + "/export-" + stamp + ".ppm"
        const started = scene.grabToImage(result => {
            if (!result.saveToFile(raw)) {
                console.warn("screenshot: could not write", raw)
                editor.busy = false
                editor.exporting(kind)
                editor.exported(false, "")
                return
            }
            exportProc.output = out
            exportProc.command = ["sh", "-c", exportProc.script, "sh", raw, geometry, out, kind, editor.imageWidth + "x" + editor.imageHeight,
                                  out.substring(out.lastIndexOf(".") + 1).toLowerCase()]
            exportProc.running = true
            editor.exporting(kind)
        }, Qt.size(imageWidth / pixelRatio, imageHeight / pixelRatio))   // the grab multiplies by the window scale
        if (!started) {
            busy = false
            exporting(kind)
            exported(false, "")
        }
    }

    Process {
        id: exportProc
        property string output: ""
        // Written beside the grab and then moved: magick reads % in a name as a pattern, and a
        // full disk must not eat the file being replaced.
        readonly property string script: 'mkdir -p "$(dirname "$3")" && magick "$1" -resize "$5!" -crop "$2" +repage "$6:$1.out" && mv -fT "$1.out" "$3"; s=$?; '
                                       + 'rm -f "$1" "$1.out"; [ $s -eq 0 ] || exit $s; [ "$4" != copy ] || wl-copy --type image/png < "$3"'
        onExited: code => {
            editor.busy = false
            editor.exported(code === 0, output)
        }
    }

    // Save As: a name bubble above the toolbar
    property bool naming: false
    property bool nameTaken: false       // the file exists; saving again replaces it
    readonly property var imageTypes: ["png", "jpg", "jpeg", "webp"]

    function openSaveAs() {
        if (busy || !ready) return
        settle()
        tool = ""
        nameTaken = false
        nameInput.text = "screenshot-" + Qt.formatDateTime(new Date(), "yyyyMMdd-HHmmss")
        nameInput.selectAll()
        nameBubble.tailX = saveAsButton.mapToItem(editor, saveAsButton.width / 2, 0).x
        naming = true
        nameInput.forceActiveFocus()
    }
    function closeSaveAs() {
        naming = false
        forceActiveFocus()
    }
    // The typed name as a path in the screenshots folder, or "" if it isn't usable.
    function savePath(name) {
        var n = name.trim().replace(/\//g, "-").replace(/^\.+/, "")
        if (n === "") return ""
        const dot = n.lastIndexOf(".")
        if (dot < 1 || imageTypes.indexOf(n.substring(dot + 1).toLowerCase()) === -1) n += ".png"
        return saveDir + "/" + n
    }
    function confirmSaveAs() {
        const path = savePath(nameInput.text)
        if (path === "" || busy || existsProc.running) return
        if (nameTaken) {
            exportAs("save", path)
            return
        }
        existsProc.path = path
        existsProc.command = ["test", "-e", path]
        existsProc.running = true
    }
    Process {
        id: existsProc
        property string path: ""
        onExited: code => {
            if (code === 0) editor.nameTaken = true
            else editor.exportAs("save", path)
        }
    }

    // Pointer gestures, in image pixels
    property string dragMode: ""         // crop: new, move or edges like "lt"; draw: draw
    property point dragStart: Qt.point(0, 0)
    property var dragCrop: null
    property bool dragged: false

    function clampPoint(p) {
        return Qt.point(Math.max(0, Math.min(imageWidth, p.x)), Math.max(0, Math.min(imageHeight, p.y)))
    }
    function press(p, scale) {
        dragStart = p
        dragged = false
        if (tool === "select") {
            const hit = hitTest(p, scale)
            selected = hit ? hit.index : -1
            if (!hit) return
            adoptStyle(marks[hit.index])
            dragMode = hit.handle
            return
        }
        if (tool === "crop") {
            const c = crop
            const slack = 14 / scale
            const nearL = Math.abs(p.x - c.x) < slack, nearR = Math.abs(p.x - (c.x + c.width)) < slack
            const nearT = Math.abs(p.y - c.y) < slack, nearB = Math.abs(p.y - (c.y + c.height)) < slack
            const withinX = p.x > c.x - slack && p.x < c.x + c.width + slack
            const withinY = p.y > c.y - slack && p.y < c.y + c.height + slack
            var edges = ""
            if (withinY && nearL) edges += "l"
            else if (withinY && nearR) edges += "r"
            if (withinX && nearT) edges += "t"
            else if (withinX && nearB) edges += "b"
            // Dragging inside the frame moves it, unless it still covers the whole
            // shot (nothing to move): then, like outside it, a drag draws a new one.
            const whole = c.width >= imageWidth && c.height >= imageHeight
            const inside = p.x > c.x && p.x < c.x + c.width && p.y > c.y && p.y < c.y + c.height
            dragCrop = c
            dragMode = edges !== "" ? edges : inside && !whole ? "move" : "new"
            return
        }
        dragMode = "draw"
        const color = ink.toString()
        if (tool === "pen") draft = { kind: "pen", color: color, width: strokeWidth, points: [p, Qt.point(p.x + 0.01, p.y)] }
        else if (tool === "arrow") draft = { kind: "arrow", color: color, width: strokeWidth, x1: p.x, y1: p.y, x2: p.x, y2: p.y }
        else if (tool === "circle") draft = { kind: "circle", color: color, width: strokeWidth, filled: filled, x: p.x, y: p.y, w: 0, h: 0 }
        else if (tool === "blur") draft = { kind: "blur", strength: blurs[sizeIndex], x: p.x, y: p.y, w: 0, h: 0 }
    }
    function drag(p, scale, square) {
        if (Math.abs(p.x - dragStart.x) * scale > 2 || Math.abs(p.y - dragStart.y) * scale > 2) dragged = true
        if (dragMode === "") return
        if (tool === "select") {
            if (!dragged || !selectedMark) return
            editing = selected
            draft = transformMark(selectedMark, dragMode, dragStart, p, square)
            return
        }
        if (tool === "crop") {
            const q = clampPoint(p)
            const c = dragCrop
            var x0 = c.x, y0 = c.y, x1 = c.x + c.width, y1 = c.y + c.height
            if (dragMode === "new") {
                const s = clampPoint(dragStart)
                x0 = s.x; y0 = s.y; x1 = q.x; y1 = q.y
            } else if (dragMode === "move") {
                const dx = Math.max(-c.x, Math.min(imageWidth - x1, p.x - dragStart.x))
                const dy = Math.max(-c.y, Math.min(imageHeight - y1, p.y - dragStart.y))
                x0 += dx; x1 += dx; y0 += dy; y1 += dy
            } else {
                if (dragMode.indexOf("l") !== -1) x0 = q.x
                if (dragMode.indexOf("r") !== -1) x1 = q.x
                if (dragMode.indexOf("t") !== -1) y0 = q.y
                if (dragMode.indexOf("b") !== -1) y1 = q.y
            }
            const l = Math.min(imageWidth - 1, Math.round(Math.min(x0, x1))), t = Math.min(imageHeight - 1, Math.round(Math.min(y0, y1)))
            const w = Math.max(1, Math.round(Math.max(x0, x1)) - l), h = Math.max(1, Math.round(Math.max(y0, y1)) - t)
            if (dragMode === "new" && !dragged) return
            crop = Qt.rect(l, t, w, h)
            return
        }
        if (!draft) return
        const d = Object.assign({}, draft)
        if (d.kind === "pen") {
            const last = d.points[d.points.length - 1]
            if (Math.hypot(p.x - last.x, p.y - last.y) * scale < 1.2) return
            d.points = d.points.concat([p])
        } else if (d.kind === "arrow") {
            d.x2 = p.x
            d.y2 = p.y
        } else {
            const q = d.kind === "blur" ? clampPoint(p) : p
            const s = d.kind === "blur" ? clampPoint(dragStart) : dragStart
            var w = q.x - s.x, h = q.y - s.y
            if (square && d.kind === "circle") {
                const side = Math.max(Math.abs(w), Math.abs(h))
                w = w < 0 ? -side : side
                h = h < 0 ? -side : side
            }
            d.x = Math.min(s.x, s.x + w)
            d.y = Math.min(s.y, s.y + h)
            d.w = Math.abs(w)
            d.h = Math.abs(h)
        }
        draft = d
    }
    function release(scale) {
        const mode = dragMode
        dragMode = ""
        if (tool === "select") {
            const d = draft, i = editing
            draft = null
            editing = -1
            if (d && i >= 0 && i < marks.length) replaceMark(i, d)
            return
        }
        if (tool === "crop") {
            if (dragCrop && (crop.x !== dragCrop.x || crop.y !== dragCrop.y || crop.width !== dragCrop.width || crop.height !== dragCrop.height)) {
                const now = crop
                crop = dragCrop
                remember()
                crop = now
            }
            dragCrop = null
            return
        }
        if (mode !== "draw" || !draft) return
        const d = draft
        draft = null
        const big = d.kind === "pen" || (d.kind === "arrow" ? Math.hypot(d.x2 - d.x1, d.y2 - d.y1) * scale > 4
                                                            : d.w * scale > 2 && d.h * scale > 2)
        if (!big) return
        remember()
        marks = marks.concat([d])
    }

    // The view eases between crops and sizes instead of jumping.
    Spring { id: regionX; target: editor.region.x; omega: 18; zeta: 0.9 }
    Spring { id: regionY; target: editor.region.y; omega: 18; zeta: 0.9 }
    Spring { id: regionW; target: editor.region.width; omega: 18; zeta: 0.9 }
    Spring { id: regionH; target: editor.region.height; omega: 18; zeta: 0.9 }
    Spring { id: cap; target: editor.capScale; omega: 18; zeta: 1 }

    focus: true
    Keys.onPressed: event => {
        // Keys the name field leaves unused shouldn't turn into editor shortcuts.
        if (editor.naming) return
        event.accepted = true
        const ctrl = event.modifiers & Qt.ControlModifier
        const shift = event.modifiers & Qt.ShiftModifier
        if (ctrl) {
            switch (event.key) {
            case Qt.Key_Z: shift ? editor.redo() : editor.undo(); break
            case Qt.Key_Y: editor.redo(); break
            case Qt.Key_C: editor.exportAs("copy"); break
            case Qt.Key_S: shift ? editor.openSaveAs() : editor.exportAs("save"); break
            default: event.accepted = false
            }
            return
        }
        switch (event.key) {
        case Qt.Key_Escape:
            if (editor.selectedMark && editor.tool === "select") editor.selected = -1
            else if (editor.tool !== "") editor.pickTool("")
            else editor.dismissed()
            break
        case Qt.Key_Return: case Qt.Key_Enter:
            if (editor.tool === "crop") editor.pickTool("")
            else editor.exportAs("copy")
            break
        case Qt.Key_V: case Qt.Key_S: editor.pickTool("select"); break
        case Qt.Key_C: editor.pickTool("crop"); break
        case Qt.Key_B: editor.pickTool("blur"); break
        case Qt.Key_A: editor.pickTool("arrow"); break
        case Qt.Key_O: case Qt.Key_E: editor.pickTool("circle"); break
        case Qt.Key_P: case Qt.Key_D: editor.pickTool("pen"); break
        case Qt.Key_F: case Qt.Key_Space: editor.toggleExpanded(); break
        case Qt.Key_BracketLeft: case Qt.Key_Minus: editor.sizeIndex = Math.max(0, editor.sizeIndex - 1); break
        case Qt.Key_BracketRight: case Qt.Key_Equal: case Qt.Key_Plus: editor.sizeIndex = Math.min(editor.sizes.length - 1, editor.sizeIndex + 1); break
        case Qt.Key_Backspace: case Qt.Key_Delete:
            if (editor.selectedMark && editor.tool === "select") editor.deleteSelected()
            else editor.undo()
            break
        default:
            if (event.key >= Qt.Key_1 && event.key < Qt.Key_1 + editor.inks.length) editor.inkIndex = event.key - Qt.Key_1
            else event.accepted = false
        }
    }

    // One annotation, drawn in image pixels.
    component Mark: Item {
        id: m
        property var mark: null
        property Item picture: null
        readonly property string kind: mark ? mark.kind : ""
        width: picture ? picture.width : 0
        height: picture ? picture.height : 0

        Loader {
            active: m.kind === "blur"
            x: active ? m.mark.x : 0
            y: active ? m.mark.y : 0
            width: active ? m.mark.w : 0
            height: active ? m.mark.h : 0
            clip: true
            sourceComponent: Item {
                // Blur a slightly larger patch so the edges stay sharp-free.
                readonly property real reach: m.mark.strength
                readonly property real px: Math.max(0, m.mark.x - reach)
                readonly property real py: Math.max(0, m.mark.y - reach)
                readonly property real pw: Math.min(m.picture.width, m.mark.x + m.mark.w + reach) - px
                readonly property real ph: Math.min(m.picture.height, m.mark.y + m.mark.h + reach) - py
                ShaderEffectSource {
                    id: patch
                    sourceItem: m.picture
                    sourceRect: Qt.rect(parent.px, parent.py, Math.max(1, parent.pw), Math.max(1, parent.ph))
                    width: Math.max(1, parent.pw)
                    height: Math.max(1, parent.ph)
                    visible: false
                }
                MultiEffect {
                    source: patch
                    x: parent.px - m.mark.x
                    y: parent.py - m.mark.y
                    width: patch.width
                    height: patch.height
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blur: 1.0
                    blurMax: m.mark.strength
                    blurMultiplier: 0.6
                }
            }
        }

        Loader {
            active: m.kind === "arrow"
            anchors.fill: parent
            sourceComponent: Shape {
                readonly property real dx: m.mark.x2 - m.mark.x1
                readonly property real dy: m.mark.y2 - m.mark.y1
                readonly property real len: Math.max(0.001, Math.hypot(dx, dy))
                readonly property real ux: dx / len
                readonly property real uy: dy / len
                readonly property real head: Math.min(len, Math.max(m.mark.width * 4.2, 16))
                readonly property real half: head * 0.52
                readonly property real baseX: m.mark.x2 - ux * head
                readonly property real baseY: m.mark.y2 - uy * head
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: m.mark.color
                    strokeWidth: m.mark.width
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    startX: m.mark.x1
                    startY: m.mark.y1
                    PathLine { x: baseX + ux * head * 0.3; y: baseY + uy * head * 0.3 }
                }
                ShapePath {
                    strokeColor: m.mark.color
                    strokeWidth: Math.max(1, m.mark.width * 0.5)
                    joinStyle: ShapePath.RoundJoin
                    fillColor: m.mark.color
                    startX: m.mark.x2
                    startY: m.mark.y2
                    PathLine { x: baseX - uy * half; y: baseY + ux * half }
                    PathLine { x: baseX + uy * half; y: baseY - ux * half }
                    PathLine { x: m.mark.x2; y: m.mark.y2 }
                }
            }
        }

        Loader {
            active: m.kind === "circle"
            anchors.fill: parent
            sourceComponent: Shape {
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: m.mark.color
                    strokeWidth: m.mark.width
                    fillColor: m.mark.filled ? m.mark.color : "transparent"
                    PathAngleArc {
                        centerX: m.mark.x + m.mark.w / 2
                        centerY: m.mark.y + m.mark.h / 2
                        radiusX: m.mark.w / 2
                        radiusY: m.mark.h / 2
                        startAngle: 0
                        sweepAngle: 360
                    }
                }
            }
        }

        Loader {
            active: m.kind === "pen"
            anchors.fill: parent
            sourceComponent: Shape {
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: m.mark.color
                    strokeWidth: m.mark.width
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathPolyline { path: m.mark.points }
                }
            }
        }
    }

    // Round toolbar button, lit up while its tool is picked.
    component ToolButton: Item {
        id: button
        property string glyph: ""
        property bool active: false
        property bool dim: false
        property color tint: editor.accent
        signal clicked()
        signal rightClicked()
        signal scrolled(int steps)

        width: editor.toolbarHeight
        height: editor.toolbarHeight
        opacity: dim ? 0.35 : 1
        Behavior on opacity { NumberAnimation { duration: 180 } }

        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 10
            height: width
            radius: width / 2
            color: button.tint
            opacity: button.active ? 0.55 : 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1.0
                blurMax: 24
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: button.active ? Qt.alpha(button.tint, 0.45)
                 : area.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.2)
            border.width: 1
            border.color: button.active ? button.tint : Qt.rgba(1, 1, 1, 0.14)
            scale: area.pressed ? 0.88 : 1
            Behavior on color { ColorAnimation { duration: 160 } }
            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 3 } }

            Text {
                anchors.centerIn: parent
                text: button.glyph
                font.family: editor.fontFamily
                font.pixelSize: 16
                color: editor.textColor
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: button.dim ? Qt.ArrowCursor : Qt.PointingHandCursor
            onClicked: mouse => {
                if (button.dim) return
                if (mouse.button === Qt.RightButton) button.rightClicked()
                else button.clicked()
            }
            onWheel: wheel => button.scrolled(wheel.angleDelta.y > 0 ? 1 : -1)
        }
    }

    // Live view: the box the picture is fitted into follows the panel's real size.
    readonly property real liveBoxWidth: Math.max(1, width - 2 * pad)
    readonly property real liveBoxHeight: Math.max(1, height - chrome)
    readonly property real viewScale: Math.max(0.0001, Math.min(liveBoxWidth / regionW.value, liveBoxHeight / regionH.value, cap.value))

    Item {
        id: viewport
        x: editor.pad + (editor.liveBoxWidth - width) / 2
        y: editor.topPad + (editor.liveBoxHeight - height) / 2
        width: regionW.value * editor.viewScale
        height: regionH.value * editor.viewScale
        clip: true
        opacity: Math.max(0, Math.min(1, (editor.reveal - 0.3) / 0.5))

        // Everything that ends up in the file, in image pixels
        Item {
            id: scene
            x: -regionX.value * editor.viewScale
            y: -regionY.value * editor.viewScale
            width: editor.imageWidth
            height: editor.imageHeight
            scale: editor.viewScale
            transformOrigin: Item.TopLeft

            Image {
                id: photo
                source: editor.source
                cache: false
                smooth: true
                mipmap: true
            }
            Repeater {
                model: editor.marks
                delegate: Mark {
                    required property var modelData
                    required property int index
                    mark: modelData
                    picture: photo
                    visible: index !== editor.editing
                }
            }
            Mark {
                mark: editor.draft
                picture: photo
                visible: editor.draft !== null
            }
        }

        MouseArea {
            id: pointer
            anchors.fill: parent
            enabled: !editor.busy
            hoverEnabled: true
            preventStealing: true
            cursorShape: editor.tool === "" ? Qt.PointingHandCursor
                       : editor.tool === "select" ? editor.selectCursor(pressed ? editor.dragMode : editor.hover, pressed)
                       : editor.tool === "crop" ? (pressed && editor.dragMode === "move" ? Qt.ClosedHandCursor : Qt.CrossCursor)
                       : Qt.CrossCursor
            function at(mouse) { return mapToItem(scene, mouse.x, mouse.y) }
            onPressed: mouse => {
                if (editor.tool !== "") editor.press(at(mouse), editor.viewScale)
                else editor.dragged = false
            }
            onPositionChanged: mouse => {
                if (pressed && editor.tool !== "") editor.drag(at(mouse), editor.viewScale, mouse.modifiers & Qt.ShiftModifier)
                else if (editor.tool === "select") {
                    const hit = editor.hitTest(at(mouse), editor.viewScale)
                    editor.hover = hit ? hit.handle : ""
                }
            }
            onReleased: mouse => {
                if (editor.tool !== "") editor.release(editor.viewScale)
            }
            onCanceled: editor.settle()
            onClicked: {
                if (editor.tool === "") editor.toggleExpanded()
            }
        }

        // Grow / shrink hint while no tool is picked
        Rectangle {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            width: 30
            height: 30
            radius: 15
            color: Qt.rgba(0, 0, 0, 0.45)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.16)
            opacity: pointer.containsMouse && editor.tool === "" && !editor.busy ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            Text {
                anchors.centerIn: parent
                text: editor.expanded ? "\u{F0616}" : "\u{F0615}"
                font.family: editor.fontFamily
                font.pixelSize: 15
                color: editor.textColor
            }
        }
    }
    // Hairline around the picture
    Rectangle {
        x: viewport.x - 1
        y: viewport.y - 1
        width: viewport.width + 2
        height: viewport.height + 2
        color: "transparent"
        radius: 3
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.14)
        opacity: viewport.opacity
    }

    // Crop frame: shade outside, handles on the corners. It sits outside the
    // picture's clip so the handles on the edges aren't cut in half.
    Item {
        id: cropFrame
        x: viewport.x
        y: viewport.y
        width: viewport.width
        height: viewport.height
        opacity: editor.tool === "crop" ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        readonly property real fx: (editor.crop.x - regionX.value) * editor.viewScale
        readonly property real fy: (editor.crop.y - regionY.value) * editor.viewScale
        readonly property real fw: editor.crop.width * editor.viewScale
        readonly property real fh: editor.crop.height * editor.viewScale
        readonly property color shade: Qt.rgba(0, 0, 0, 0.55)

        Rectangle { x: 0; y: 0; width: parent.width; height: Math.max(0, cropFrame.fy); color: cropFrame.shade }
        Rectangle { x: 0; y: cropFrame.fy + cropFrame.fh; width: parent.width; height: Math.max(0, parent.height - y); color: cropFrame.shade }
        Rectangle { x: 0; y: cropFrame.fy; width: Math.max(0, cropFrame.fx); height: cropFrame.fh; color: cropFrame.shade }
        Rectangle { x: cropFrame.fx + cropFrame.fw; y: cropFrame.fy; width: Math.max(0, parent.width - x); height: cropFrame.fh; color: cropFrame.shade }

        Rectangle {
            x: cropFrame.fx
            y: cropFrame.fy
            width: cropFrame.fw
            height: cropFrame.fh
            color: "transparent"
            border.width: 1.5
            border.color: editor.accent

            // Rule of thirds
            Repeater {
                model: 2
                Rectangle { x: parent.width * (index + 1) / 3; width: 1; height: parent.height; color: Qt.rgba(1, 1, 1, 0.22) }
            }
            Repeater {
                model: 2
                Rectangle { y: parent.height * (index + 1) / 3; height: 1; width: parent.width; color: Qt.rgba(1, 1, 1, 0.22) }
            }
            Repeater {
                model: 4
                Rectangle {
                    width: 12
                    height: 12
                    radius: 6
                    x: (index % 2 ? parent.width : 0) - 6
                    y: (index > 1 ? parent.height : 0) - 6
                    color: editor.accent
                    border.width: 2
                    border.color: Qt.rgba(1, 1, 1, 0.85)
                }
            }
        }
    }

    // Select tool: a box with handles around the picked mark (the ends, for an
    // arrow). Outside the picture's clip, like the crop frame.
    Item {
        id: selection
        x: viewport.x
        y: viewport.y
        width: viewport.width
        height: viewport.height
        readonly property var live: editor.editing >= 0 && editor.draft ? editor.draft : editor.selectedMark
        property var mark: null          // keeps the last one while fading out
        onLiveChanged: if (live) mark = live
        opacity: editor.tool === "select" && live ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 160 } }

        readonly property bool isArrow: mark ? mark.kind === "arrow" : false
        readonly property rect box: mark ? editor.markBounds(mark) : Qt.rect(0, 0, 0, 0)
        function vx(ix) { return (ix - regionX.value) * editor.viewScale }
        function vy(iy) { return (iy - regionY.value) * editor.viewScale }

        component Handle: Rectangle {
            width: 12
            height: 12
            radius: 6
            color: editor.accent
            border.width: 2
            border.color: Qt.rgba(1, 1, 1, 0.85)
        }

        Rectangle {
            visible: !selection.isArrow
            x: selection.vx(selection.box.x) - 1
            y: selection.vy(selection.box.y) - 1
            width: selection.box.width * editor.viewScale + 2
            height: selection.box.height * editor.viewScale + 2
            color: "transparent"
            border.width: 1.5
            border.color: Qt.alpha(editor.accent, 0.9)

            Repeater {
                model: 4
                Handle {
                    x: (index % 2 ? parent.width : 0) - 6
                    y: (index > 1 ? parent.height : 0) - 6
                }
            }
        }
        Repeater {
            model: selection.isArrow ? 2 : 0
            Handle {
                x: selection.vx(index ? selection.mark.x2 : selection.mark.x1) - 6
                y: selection.vy(index ? selection.mark.y2 : selection.mark.y1) - 6
            }
        }
    }

    // Toolbar: drawing tools bottom left, actions bottom right
    Item {
        id: toolbar
        x: editor.pad
        y: editor.height - 16 - editor.toolbarHeight
        width: editor.width - 2 * editor.pad
        height: editor.toolbarHeight
        opacity: Math.max(0, Math.min(1, (editor.reveal - 0.45) / 0.4))

        Row {
            id: tools
            spacing: 6
            ToolButton { glyph: "\u{F01C0}"; active: editor.tool === "select"; onClicked: editor.pickTool("select") }
            ToolButton { glyph: "\u{F019E}"; active: editor.tool === "crop"; onClicked: editor.pickTool("crop") }
            ToolButton { glyph: "\u{F00B5}"; active: editor.tool === "blur"; onClicked: editor.pickTool("blur") }
            ToolButton { glyph: "\u{F005C}"; active: editor.tool === "arrow"; onClicked: editor.pickTool("arrow") }
            ToolButton { glyph: "\u{F0766}"; active: editor.tool === "circle"; onClicked: editor.pickTool("circle") }
            ToolButton { glyph: "\u{F0F49}"; active: editor.tool === "pen"; onClicked: editor.pickTool("pen") }
        }

        // Divider between the tools and the options, in the pop-out only
        Rectangle {
            visible: !editor.expanded
            x: tools.width + (actions.x - tools.width) / 2
            width: 1
            height: 20
            anchors.verticalCenter: parent.verticalCenter
            color: Qt.rgba(1, 1, 1, 0.2)
        }

        Row {
            id: actions
            anchors.right: parent.right
            spacing: 6

            ToolButton { glyph: "\u{F054C}"; dim: editor.past.length === 0; onClicked: editor.undo() }
            ToolButton { glyph: "\u{F044E}"; dim: editor.future.length === 0; onClicked: editor.redo() }

            // Pop-out: one swatch (click for the next colour, scroll for the size).
            // Expanded: every colour, the sizes and the fill toggle.
            ToolButton {
                id: swatch
                visible: !editor.expanded
                onClicked: editor.inkIndex = (editor.inkIndex + 1) % editor.inks.length
                onRightClicked: editor.inkIndex = (editor.inkIndex + editor.inks.length - 1) % editor.inks.length
                onScrolled: steps => editor.sizeIndex = Math.max(0, Math.min(editor.sizes.length - 1, editor.sizeIndex + steps))
                Rectangle {
                    anchors.centerIn: parent
                    width: 8 + 4 * editor.sizeIndex
                    height: width
                    radius: width / 2
                    color: editor.ink
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.5)
                    Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                }
            }
            Row {
                visible: editor.expanded
                spacing: 4
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 6
                rightPadding: 6
                Repeater {
                    model: editor.inks.length
                    Item {
                        required property int index
                        width: 24
                        height: editor.toolbarHeight
                        Rectangle {
                            anchors.centerIn: parent
                            width: editor.inkIndex === index ? 22 : 16
                            height: width
                            radius: width / 2
                            color: editor.inks[index]
                            border.width: editor.inkIndex === index ? 2 : 1
                            border.color: editor.inkIndex === index ? editor.textColor : Qt.rgba(1, 1, 1, 0.3)
                            Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: 2.5 } }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: editor.inkIndex = index
                        }
                    }
                }
            }
            Repeater {
                model: editor.expanded ? editor.sizes.length : 0
                ToolButton {
                    required property int index
                    active: editor.sizeIndex === index
                    onClicked: editor.sizeIndex = index
                    Rectangle {
                        anchors.centerIn: parent
                        width: 5 + 5 * index
                        height: width
                        radius: width / 2
                        color: editor.textColor
                    }
                }
            }
            ToolButton {
                visible: editor.expanded
                glyph: "\u{F0266}"
                active: editor.filled
                onClicked: editor.filled = !editor.filled
            }

            Rectangle { width: 1; height: 20; anchors.verticalCenter: parent.verticalCenter; color: Qt.rgba(1, 1, 1, 0.2) }

            ToolButton { glyph: "\u{F0193}"; dim: editor.busy; onClicked: editor.exportAs("save") }
            ToolButton {
                id: saveAsButton
                glyph: "\u{F0CFB}"
                dim: editor.busy
                active: editor.naming
                onClicked: editor.naming ? editor.closeSaveAs() : editor.openSaveAs()
            }
            ToolButton { glyph: "\u{F018F}"; dim: editor.busy; tint: editor.accent; onClicked: editor.exportAs("copy") }
        }
    }

    // Clicking anywhere else while naming closes the bubble.
    MouseArea {
        anchors.fill: parent
        visible: editor.naming
        onPressed: editor.closeSaveAs()
    }

    // Save As bubble: frosted glass over the picture, with a tail pointing at its button.
    Item {
        id: nameBubble
        property real tailX: 0           // the Save As button's centre, set on opening
        width: Math.min(380, editor.width - 2 * editor.pad)
        height: 64
        x: Math.max(editor.pad, Math.min(editor.width - editor.pad - width, tailX - width + 60))
        y: toolbar.y - height - 14
        z: 10
        opacity: editor.naming ? 1 : 0
        scale: editor.naming ? 1 : 0.86
        visible: opacity > 0.01
        enabled: editor.naming
        transform: Translate { y: editor.naming ? 0 : 10; Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } } }
        transformOrigin: Item.Bottom
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutBack; easing.overshoot: 2.2 } }

        // Swallow clicks so they don't reach the close-catcher underneath.
        MouseArea { anchors.fill: parent }

        // Glass: the picture behind, blurred and tinted with the bar colour
        Item {
            id: glass
            anchors.fill: parent
            visible: false
            layer.enabled: true
            ShaderEffectSource {
                anchors.fill: parent
                sourceItem: viewport
                sourceRect: Qt.rect(nameBubble.x - viewport.x, nameBubble.y - viewport.y, nameBubble.width, nameBubble.height)
                live: editor.naming
            }
        }
        Rectangle {
            id: glassMask
            anchors.fill: parent
            radius: 22
            visible: false
            layer.enabled: true
        }
        MultiEffect {
            anchors.fill: parent
            source: glass
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1.0
            blurMax: 48
            maskEnabled: true
            maskSource: glassMask
        }
        Rectangle {
            anchors.fill: parent
            radius: 22
            color: Qt.alpha(Theme.colors.barBackground ?? Theme.colors.barAccent ?? "#222222", 0.72)
            border.width: 1
            border.color: editor.nameTaken ? Qt.alpha(editor.red, 0.8) : Qt.rgba(1, 1, 1, 0.16)
            Behavior on border.color { ColorAnimation { duration: 180 } }
        }
        // Tail
        Rectangle {
            width: 14
            height: 14
            rotation: 45
            x: nameBubble.tailX - nameBubble.x - width / 2
            y: parent.height - height / 2 - 1
            color: Qt.alpha(Theme.colors.barBackground ?? Theme.colors.barAccent ?? "#222222", 0.72)
            z: -1
        }

        // Name field
        Rectangle {
            id: field
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 24 - confirm.width - 10
            height: 40
            radius: 20
            color: Qt.rgba(0, 0, 0, 0.22)
            border.width: 1
            border.color: nameInput.activeFocus ? Qt.alpha(editor.nameTaken ? editor.red : editor.accent, 0.7) : Qt.rgba(1, 1, 1, 0.14)
            Behavior on border.color { ColorAnimation { duration: 180 } }

            Text {
                id: folderGlyph
                x: 15
                anchors.verticalCenter: parent.verticalCenter
                text: "\u{F024B}"
                font.family: editor.fontFamily
                font.pixelSize: 14
                color: editor.textColor
                opacity: 0.55
            }
            TextInput {
                id: nameInput
                anchors.left: folderGlyph.right
                anchors.right: suffix.left
                anchors.leftMargin: 10
                anchors.rightMargin: 2
                anchors.verticalCenter: parent.verticalCenter
                clip: true
                color: editor.textColor
                font.pixelSize: 14
                selectByMouse: true
                selectionColor: editor.accent
                selectedTextColor: Theme.colors.darkText ?? "#111111"
                onTextChanged: editor.nameTaken = false

                cursorDelegate: Rectangle {
                    width: 2
                    radius: 1
                    color: editor.accent
                    visible: nameInput.activeFocus
                    SequentialAnimation on opacity {
                        running: nameInput.activeFocus
                        loops: Animation.Infinite
                        PauseAnimation { duration: 450 }
                        NumberAnimation { to: 0; duration: 180 }
                        PauseAnimation { duration: 250 }
                        NumberAnimation { to: 1; duration: 180 }
                    }
                }

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        editor.closeSaveAs()
                        event.accepted = true
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        editor.confirmSaveAs()
                        event.accepted = true
                    }
                }
            }
            // The extension that will be added, if the name has none
            Text {
                id: suffix
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 1
                readonly property string path: editor.savePath(nameInput.text)
                text: path !== "" && !nameInput.text.trim().toLowerCase().endsWith(path.substring(path.lastIndexOf(".")).toLowerCase()) ? ".png" : ""
                font.pixelSize: 14
                color: editor.textColor
                opacity: 0.4
            }
        }

        // Save, or replace once the name turns out to be taken
        ToolButton {
            id: confirm
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            width: 40
            height: 40
            glyph: editor.nameTaken ? "\u{F0450}" : "\u{F0193}"
            active: true
            tint: editor.nameTaken ? editor.red : editor.accent
            dim: editor.savePath(nameInput.text) === ""
            onClicked: editor.confirmSaveAs()
        }
    }
}
