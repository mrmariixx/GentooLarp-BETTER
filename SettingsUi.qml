pragma Singleton
import QtQuick


// Palette for the settings window, derived from the live theme (Theme.colors
// follows colors.json, so a theme switch recolours it). Same recipe as qbt.
QtObject {
    readonly property string font: "Inter"
    readonly property string iconFont: "JetBrainsMono Nerd Font"

    readonly property color base: Qt.color(Theme.colors.barAccent ?? "#4e832c")
    readonly property color accent: Qt.hsla(base.hslHue, Math.max(base.hslSaturation, 0.45), Math.max(base.hslLightness, 0.62), 1)
    readonly property color accentDeep: Qt.hsla(accent.hslHue, accent.hslSaturation, accent.hslLightness * 0.72, 1)
    readonly property color text: Qt.color(Theme.colors.textPrimary ?? "#ffffff")
    readonly property color textDim: alpha(text, 0.62)
    readonly property color textFaint: alpha(text, 0.38)
    readonly property color bgTint: Qt.color(Theme.colors.bgDark ?? "#101010")
    readonly property color glass: alpha(Qt.darker(bgTint, 2.2), 0.46)
    readonly property color glassThin: alpha(Qt.darker(bgTint, 2.2), 0.30)
    readonly property color panel: alpha(Qt.darker(bgTint, 2.5), 0.30)
    readonly property color hover: alpha(text, 0.06)
    readonly property color line: alpha(text, 0.08)
    readonly property color danger: {
        const c = Qt.color(Theme.colors.critRed ?? "#d60404")
        return Qt.hsla(c.hslHue, Math.max(c.hslSaturation, 0.6), Math.max(c.hslLightness, 0.6), 1)
    }
    readonly property color warn: Qt.hsla(0.11, 0.85, 0.62, 1)


    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
    function mix(a, b, t) { return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t) }
    function clamp01(x) { return Math.max(0, Math.min(1, x)) }
    function glyph(cp) { return String.fromCodePoint(cp) }
}
