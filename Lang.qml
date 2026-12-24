pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// What the shell speaks: the language picked in the setup wizard or the Settings window, or the
// system's. English is what the code says; the others are i18n/CODE.json, English to translation, and
// only the one in use is read. A text without a translation stays English. tools/lang checks them.
QtObject {
    id: lang

    // "code", its own name for itself. A new one also needs its file in i18n.
    readonly property var all: [["en", "English"], ["it", "Italiano"], ["es", "Español"], ["fr", "Français"], ["de", "Deutsch"], ["pt", "Português"]]
    readonly property string system: known(Qt.locale().name.slice(0, 2)) ? Qt.locale().name.slice(0, 2) : "en"
    property string trying: ""      // the setup wizard speaks what is picked in it at once
    readonly property string code: known(trying) ? trying : known(ShellConfig.language) ? ShellConfig.language : system
    // for the names of days and months; the country's own habits where the system has the same language
    readonly property var locale: Qt.locale().name.startsWith(code) ? Qt.locale() : Qt.locale(code)

    property var texts: ({})
    property var patterns: []       // [regular expression, translation] of the ones with %1 in them

    function known(c) { return all.some(l => l[0] === c) }
    // Spaces around the text don't count
    function t(text) {
        if (code === "en" || !text) return text
        const bare = text.trim(), found = texts[bare]
        return !found ? text : bare === text ? found : text.replace(bare, () => found)
    }
    // The same for what comes from a script, which may have names and numbers in it
    function said(text) {
        if (code === "en" || !text) return text ?? ""
        const whole = t(text)
        if (whole !== text) return whole
        for (const [match, other] of patterns) {
            const m = match.exec(text)
            if (m) return other.replace(/%(\d)/g, (_, n) => t(m[n]))
        }
        return text
    }
    function keys(names) { return names.map(n => t(n)) }        // Format.prettyKeys()
    // Inside a sentence. German keeps its capitals.
    function lower(text) { return code === "de" ? text : text.toLowerCase() }
    function date(day, format) { return day.toLocaleString(locale, format) }

    property FileView file: FileView {
        path: lang.code === "en" ? "" : Quickshell.shellPath("i18n/" + lang.code + ".json")
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const read = JSON.parse(text())
                lang.patterns = Object.keys(read).filter(k => k.includes("%1")).map(k =>
                    [new RegExp("^" + k.replace(/[.*+?^${}()|[\]\\]/g, "\\$&").replace(/%\d/g, "(.+?)") + "$"), read[k]])
                lang.texts = read
            } catch (e) { console.warn("i18n/" + lang.code + ".json:", e.message) }
        }
    }
}
