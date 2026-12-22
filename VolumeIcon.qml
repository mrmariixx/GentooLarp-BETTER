import QtQuick

// Draw explicit wave counts rather than relying on font-specific speaker glyphs.
Canvas {
    id: icon
    property int volume: 0
    property bool muted: false
    property color color: "white"
    readonly property int waves: muted || volume <= 0 ? 0 : volume <= 33 ? 1 : volume <= 66 ? 2 : 3

    implicitWidth: 18
    implicitHeight: 18
    onVolumeChanged: requestPaint()
    onMutedChanged: requestPaint()
    onColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        ctx.scale(width / 24, height / 24)
        ctx.fillStyle = color
        ctx.strokeStyle = color
        ctx.lineWidth = 1.5
        ctx.lineCap = "round"
        ctx.lineJoin = "round"

        ctx.beginPath()
        ctx.moveTo(2, 9)
        ctx.lineTo(5, 9)
        ctx.lineTo(10, 5)
        ctx.lineTo(10, 19)
        ctx.lineTo(5, 15)
        ctx.lineTo(2, 15)
        ctx.closePath()
        ctx.fill()

        for (let i = 0; i < waves; i++) {
            ctx.beginPath()
            ctx.arc(10, 12, 5 + i * 4, -Math.PI / 4, Math.PI / 4)
            ctx.stroke()
        }
        if (muted) {
            ctx.beginPath()
            ctx.moveTo(14, 9)
            ctx.lineTo(20, 15)
            ctx.moveTo(20, 9)
            ctx.lineTo(14, 15)
            ctx.stroke()
        }
    }
}
