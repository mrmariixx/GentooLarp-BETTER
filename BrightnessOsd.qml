import QtQuick

// Brightness readout the bar morphs into: the volume's ball of light, in the
// colours of the sun, from a small ember to bright gold.
GlowDial {
    id: osd

    readonly property color ember: "#f0561c"
    readonly property color gold: "#ff9a1f"
    readonly property color noon: "#ffc02e"
    function blend(a, b, t) { return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1) }

    tint: value < 50 ? blend(ember, gold, value / 50) : blend(gold, noon, (value - 50) / 50)
    loudness: 0.2       // no sound to follow, so it glows steadily
    shader: Qt.resolvedUrl("shaders/lightball.frag.qsb")
}
