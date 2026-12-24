import QtQuick
import Quickshell
import Quickshell.Io

// Marked days for the calendar, shared by the calendar panel (which edits them)
// and the notification center (which lists them). Kept as user state, next to
// the other Quickshell data, as { marks: { "YYYY-MM-DD": note }, notified: { ... } }.
Scope {
    id: store

    signal eventDue(string key, string label)

    property var marks: ({})        // "YYYY-MM-DD" -> note ("" for a plain mark)
    property var notified: ({})     // "YYYY-MM-DD" -> true once its notice has shown
    property var sortedEvents: []   // [{ key, date }] ascending, rebuilt when the set changes
    property bool ready: false

    readonly property string stateDir: Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state"
    readonly property string filePath: stateDir + "/quickshell-calendar.json"

    function keyFor(date) {
        return Qt.formatDate(date, "yyyy-MM-dd")
    }
    function dateFor(key) {
        const p = key.split("-")
        return new Date(parseInt(p[0]), parseInt(p[1]) - 1, parseInt(p[2]))
    }
    function has(key) {
        return marks[key] !== undefined
    }
    function note(key) {
        const n = marks[key]
        return n === undefined ? "" : n
    }
    function valid(key) {
        return /^\d{4}-\d{2}-\d{2}$/.test(key) && keyFor(dateFor(key)) === key
    }
    function add(key) {
        if (has(key) || !valid(key)) return
        const m = Object.assign({}, marks)
        m[key] = ""
        marks = m
        rebuild()
        save()
    }
    function remove(key) {
        if (!has(key)) return
        const m = Object.assign({}, marks)
        delete m[key]
        marks = m
        const n = Object.assign({}, notified)
        delete n[key]
        notified = n
        rebuild()
        save()
    }
    function toggle(key) {
        if (has(key)) remove(key)
        else add(key)
    }
    function setNote(key, text) {
        if (!has(key) || marks[key] === text) return
        const m = Object.assign({}, marks)
        m[key] = text
        marks = m
        save()
    }
    function clear() {
        if (!Object.keys(marks).length) return
        marks = ({})
        notified = ({})
        rebuild()
        save()
    }
    function rebuild() {
        const out = []
        const m = marks
        for (const k in m) out.push({ key: k, date: dateFor(k) })
        out.sort((a, b) => a.key < b.key ? -1 : a.key > b.key ? 1 : 0)
        sortedEvents = out
    }
    // Drop notices for past days so the file does not grow forever.
    function pruneNotified(todayKey) {
        let n = null
        for (const k in notified) {
            if (k < todayKey) {
                if (!n) n = Object.assign({}, notified)
                delete n[k]
            }
        }
        if (n) {
            notified = n
            save()
        }
    }
    // Fire once on the morning of a marked day (and on the first start that day).
    function checkDue(now) {
        const k = keyFor(now)
        pruneNotified(k)
        if (!has(k) || notified[k]) return
        const n = Object.assign({}, notified)
        n[k] = true
        notified = n
        save()
        eventDue(k, note(k))
    }

    Timer {
        id: saveTimer
        interval: 120
        onTriggered: store.write()
    }
    function save() {
        saveTimer.restart()
    }
    function write() {
        if (!ready) {
            pendingWrite = true
            return
        }
        file.setText(JSON.stringify({ marks: store.marks, notified: store.notified }))
    }
    property bool pendingWrite: false

    FileView {
        id: file
        path: store.filePath
        blockLoading: true
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                const data = JSON.parse(text() || "{}")
                const marks = {}
                for (const k in data.marks) if (store.valid(k)) marks[k] = String(data.marks[k] ?? "")
                store.marks = marks
                store.notified = data.notified && typeof data.notified === "object" ? data.notified : ({})
            } catch (e) {
                // The next mark overwrites the file, so keep what was in it.
                console.warn("calendar store:", e.message)
                Quickshell.execDetached(["cp", "--", store.filePath, store.filePath + ".broken"])
            }
            store.ready = true
            store.rebuild()
            if (store.pendingWrite) {
                store.pendingWrite = false
                store.write()
            }
            // Loaded after the bar's first clock tick: re-check today's marks now
            // (deferred so the bar's eventDue handler is connected).
            Qt.callLater(() => store.checkDue(new Date()))
        }
        onLoadFailed: {
            store.marks = ({})
            store.notified = ({})
            store.ready = true
            store.rebuild()
            if (store.pendingWrite) {
                store.pendingWrite = false
                store.write()
            }
            Qt.callLater(() => store.checkDue(new Date()))
        }
    }
}
