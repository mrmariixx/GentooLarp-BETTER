import QtQuick

// Volume readout the bar morphs into while the volume is being changed: a ball
// of plasma that grows with the level and dances to whatever is playing.
GlowDial {
    id: osd

    property alias volume: osd.value
    property alias muted: osd.off

    // The theme's colour, lifted so it glows; red while muted, like the mic.
    readonly property color base: Theme.colors.barAccent ?? "#ffffff"
    tint: muted ? (Theme.colors.critRed ?? "#d60404")
                : Qt.hsla(base.hslHue, Math.min(1, base.hslSaturation * 1.25), Math.max(base.hslLightness, 0.62), 1)
    label: muted ? "muted" : ""
    shader: Qt.resolvedUrl("shaders/lightball.frag.qsb")
}
